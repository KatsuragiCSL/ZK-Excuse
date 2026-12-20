# ZK-Excuse

Zero-knowledge proofs for petty workplace accountability.

> *"Did you actually write code today?"*
> Hand your manager a 14 KB UltraHonk proof that your `git diff` added at least `N` net non-blank, non-comment lines—without disclosing a single line of source code.

## How It Works

The project pairs a **Noir** circuit (`src/main.nr`) with a **TypeScript** CLI (`cli/index.ts`) using **Barretenberg (`bb`)** UltraHonk proofs:

1. **Fixed-size input:** Reads `git diff <base>` (or `git diff --cached` with `--staged`) and zero-pads it to `4096` bytes.
2. **2-level chunked `blake3` commitment:** Barretenberg 6.0.0 caps single `blake3` calls at `1024` bytes, so both Noir and TypeScript split the diff into four `1024`-byte chunks, hash each chunk with `blake3`, and hash the concatenated `128` bytes into `diff_hash`.
3. **Anti-slacking FSM:** A 6-state finite state machine scans each byte in the circuit and ignores:
   - Diff headers (`+++`, `---`)
   - Empty or whitespace-only `+` / `-` lines
   - Comment lines starting with `#` or `/`
4. **Overflow-safe net line check:** Asserts `added >= min_net_lines + deleted` in `u32` arithmetic (preventing underflow when `deleted > added`) and binds `diff` to the public `diff_hash`.

## Measured Numbers (Docker, 8 threads)

| Metric | Value |
| :--- | :--- |
| Max diff size | `4,096` bytes (`4 × 1,024`-byte `blake3` chunks) |
| ACIR opcodes (`nargo info`) | `348,143` |
| `bb write_vk` | `1,615 ms` (`647.20 MiB` peak RAM) |
| `bb prove` | `1,611 ms` (`730.96 MiB` peak RAM) |
| Proof size (`target/proof`) | `14,656` bytes |
| `bb verify` | `12.69 MiB` peak RAM |

Tool versions tested: `nargo 1.0.0`, `bb 6.0.0`, Node.js `v22.24.0`.

## Quick Start (Docker)

```bash
# 1. Build the environment image (Ubuntu 24.04 + Node 22 + Noir + Barretenberg)
docker build -t noir-dev .

# 2. Start a shell inside the container
docker run --rm -it -v "$(pwd):/work" noir-dev bash

# 3. Install JS dependencies and run Noir unit tests
npm install
nargo test
```

## CLI Usage

```bash
# Prove a staged diff added at least 5 net real lines
npx tsx cli/index.ts prove --min 5 --staged

# Or prove against a git revision (defaults to HEAD~1)
npx tsx cli/index.ts prove --min 10 --base HEAD~1

# Verify the generated proof (uses only target/vk, target/proof, target/public_inputs)
npx tsx cli/index.ts verify
```

Sample output:

```text
=== ZK-Excuse ===
diff_hash: 7590e7e2fcc94f357d153ad75ad6a3f01dcf4753ac310ddbf2ab524c5ef3ab4e
min_net_lines: 5
proof size: 14656 bytes
Verify with: npx tsx cli/index.ts verify
Proof verified successfully (mem: 12.69 MiB)
✅ CRYPTOGRAPHICALLY VERIFIED: Employee genuinely added the required number of real lines of code (zero source code disclosed).
```

## Known Limitations

- **No salt in commitment:** `diff_hash` commits directly to the padded diff, so a very short, low-entropy diff can be guessed via brute-force dictionary hashing. Adding a private random salt fixes hiding.
- **Not bound to a real Git commit object:** `diff_hash` commits to `git diff` bytes rather than Git's commit/tree SHA-1 hash.
- **Key generation per run:** `runProve` currently invokes `bb write_vk` on every run even though `vk` only depends on the circuit (`src/main.nr`). Caching `target/vk` cuts prove time roughly in half.
- **4 KB cap & single-character comment check:** Diffs over `4,096` bytes are rejected, and comment detection checks leading `#` or `/` only (not block comments or language-specific tokens).
