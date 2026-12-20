import { blake3 } from '@noble/hashes/blake3.js';
import { execFileSync } from "node:child_process";
import { writeFileSync, statSync } from "node:fs";

const MAX_DIFF_LEN = 4096;
const HASH_CHUNK_LEN = 1024;
const DEFAULT_BASE = "HEAD~1";

function buildProverToml(rawDiff: Uint8Array, minNetLines: number): { toml: string; hashHex: string } {
  if (rawDiff.length > MAX_DIFF_LEN) {
    throw new Error(`Diff too large: ${rawDiff.length} bytes (max ${MAX_DIFF_LEN})`);
  }
  const paddedDiff = new Uint8Array(MAX_DIFF_LEN);
  paddedDiff.set(rawDiff);
  const chunkHashes = new Uint8Array((MAX_DIFF_LEN / HASH_CHUNK_LEN) * 32);
  for (let offset = 0; offset < paddedDiff.length; offset += HASH_CHUNK_LEN) {
    const chunkHash = blake3(paddedDiff.subarray(offset, offset + HASH_CHUNK_LEN));
    chunkHashes.set(chunkHash, (offset / HASH_CHUNK_LEN) * chunkHash.length);
  }
  const hash = blake3(chunkHashes);
  return {
    toml: `diff = [${paddedDiff.join(", ")}]\nmin_net_lines = ${minNetLines}\ndiff_hash = [${hash.join(", ")}]`,
    hashHex: hash.reduce((acc, byte) => acc + byte.toString(16).padStart(2, "0"), "")
  };
}

function runProve(args: string[]): void {
  let minNetLines: number | undefined;
  let base = DEFAULT_BASE;
  let baseProvided = false;
  let staged = false;

  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === "--min") {
      const value = args[++i];
      if (value === undefined || !/^\d+$/.test(value)) {
        throw new Error("--min requires a non-negative integer");
      }
      minNetLines = Number(value);
      if (!Number.isSafeInteger(minNetLines) || minNetLines > 0xffffffff) {
        throw new Error("--min must be a 32-bit unsigned integer");
      }
    } else if (arg === "--base") {
      const value = args[++i];
      if (!value) {
        throw new Error("--base requires a git revision");
      }
      base = value;
      baseProvided = true;
    } else if (arg === "--staged") {
      staged = true;
    } else {
      throw new Error(`Unknown prove option: ${arg}`);
    }
  }

  if (minNetLines === undefined) {
    throw new Error("Usage: prove --min <lines> [--base <revision> | --staged]");
  }
  if (staged && baseProvided) {
    throw new Error("--staged cannot be combined with --base");
  }

  const rawDiff = execFileSync("git", staged ? ["diff", "--cached"] : ["diff", base]);
  const { toml, hashHex } = buildProverToml(rawDiff, minNetLines);
  writeFileSync("Prover.toml", toml);

  execFileSync("nargo", ["execute"], { stdio: "inherit" });
  execFileSync("bb", ["write_vk", "-b", "./target/zk_excuse.json", "-o", "./target"], { stdio: "inherit" });
  execFileSync("bb", [
    "prove",
    "-b", "./target/zk_excuse.json",
    "-w", "./target/zk_excuse.gz",
    "-k", "./target/vk",
    "-o", "./target"
  ], { stdio: "inherit" });

  console.log("\n=== ZK-Excuse ===");
  console.log(`diff_hash: ${hashHex}`);
  console.log(`min_net_lines: ${minNetLines}`);
  console.log(`proof size: ${statSync("./target/proof").size} bytes`);
  console.log("Verify with: npx tsx cli/index.ts verify");
}

function runVerify(args: string[]): void {
  if (args.length > 0) {
    throw new Error("Usage: verify");
  }

  execFileSync("bb", [
    "verify",
    "-k", "./target/vk",
    "-p", "./target/proof",
    "-i", "./target/public_inputs"
  ], { stdio: "inherit" });

  console.log("✅ CRYPTOGRAPHICALLY VERIFIED: Employee genuinely added the required number of real lines of code (zero source code disclosed).");
}

const [command, ...args] = process.argv.slice(2);
if (command === "prove") {
  runProve(args);
} else if (command === "verify") {
  runVerify(args);
} else {
  throw new Error("Usage: npx tsx cli/index.ts <prove|verify>");
}