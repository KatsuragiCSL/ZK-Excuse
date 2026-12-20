global MAX_DIFF_LEN: u32 = 4096;
global HASH_CHUNK_LEN: u32 = 1024;
global HASH_COUNT: u32 = 4;

global LINE_START: u8 = 0;
global SEEN_PLUS: u8 = 1;
global PLUS_WS: u8 = 2;
global SEEN_MINUS: u8 = 3;
global MINUS_WS: u8 = 4;
global DONE_LINE: u8 = 5;

fn pad_bytes<let N: u32, let M: u32>(src: [u8; M]) -> [u8; N] {
    let mut out: [u8; N] = [0; N];
    for i in 0..M {
        out[i] = src[i];
    }
    out
}

fn hash_diff_chunks(diff: [u8; MAX_DIFF_LEN]) -> [u8; 32] {
    let mut chunk_hashes: [u8; 128] = [0; 128];
    for chunk_index in 0..HASH_COUNT {
        let mut chunk: [u8; HASH_CHUNK_LEN] = [0; HASH_CHUNK_LEN];
        for byte_index in 0..HASH_CHUNK_LEN {
            chunk[byte_index] = diff[chunk_index * HASH_CHUNK_LEN + byte_index];
        }

        let chunk_hash = std::hash::blake3(chunk);
        for hash_index in 0..32 {
            chunk_hashes[chunk_index * 32 + hash_index] = chunk_hash[hash_index];
        }
    }

    std::hash::blake3(chunk_hashes)
}

fn is_ws(ch: u8) -> bool {
    (ch == 9) | (ch == 32)
}

fn is_comment_start(ch: u8) -> bool {
    (ch == 35) | (ch == 47) // '#' or '/'
}

fn is_line_end(ch: u8) -> bool {
    (ch == 10) | (ch == 0) // '\n' or padding 0
}

/// Shared transition for both `+` and `-` lines (eliminates duplicate branches).
/// Returns `(next_state, line_counted_0_or_1)`.
fn step_after_sign(ch: u8, check_header: bool, sign_byte: u8, ws_state: u8) -> (u8, u32) {
    if is_ws(ch) {
        (ws_state, 0)
    } else if is_line_end(ch) {
        (LINE_START, 0)
    } else if is_comment_start(ch) | (check_header & (ch == sign_byte)) {
        (DONE_LINE, 0)
    } else {
        (DONE_LINE, 1)
    }
}

/// Single-byte FSM transition: returns `(next_state, add_inc, del_inc)`.
fn step_fsm(state: u8, ch: u8) -> (u8, u32, u32) {
    if state == LINE_START {
        let next = if ch == 43 {
            SEEN_PLUS
        } else if ch == 45 {
            SEEN_MINUS
        } else if is_line_end(ch) {
            LINE_START
        } else {
            DONE_LINE
        };
        (next, 0, 0)
    } else if (state == SEEN_PLUS) | (state == PLUS_WS) {
        let (next, inc) = step_after_sign(ch, state == SEEN_PLUS, 43, PLUS_WS);
        (next, inc, 0)
    } else if (state == SEEN_MINUS) | (state == MINUS_WS) {
        let (next, inc) = step_after_sign(ch, state == SEEN_MINUS, 45, MINUS_WS);
        (next, 0, inc)
    } else {
        // DONE_LINE
        let next = if ch == 10 { LINE_START } else { DONE_LINE };
        (next, 0, 0)
    }
}

fn main(diff: [u8; MAX_DIFF_LEN], min_net_lines: pub u32, diff_hash: pub [u8; 32]) {
    let mut added: u32 = 0;
    let mut deleted: u32 = 0;
    let mut state: u8 = LINE_START;

    for i in 0..MAX_DIFF_LEN {
        let (next_state, add_inc, del_inc) = step_fsm(state, diff[i]);
        state = next_state;
        added += add_inc;
        deleted += del_inc;
    }

    assert(added >= min_net_lines + deleted);
    assert(hash_diff_chunks(diff) == diff_hash);
}

#[test]
fn test_valid_diff() {
    let diff: [u8; MAX_DIFF_LEN] = pad_bytes("+a\n+b\n-c\n+d\n".as_bytes());
    let h = hash_diff_chunks(diff);
    println(h);
    main(diff, 2, h);
}

#[test]
fn test_real_diff_with_headers() {
    let diff: [u8; MAX_DIFF_LEN] = pad_bytes("--- a/f.py\n+++ b/f.py\n+  x=1\n+  y=2\n".as_bytes());
    let h = hash_diff_chunks(diff);
    main(diff, 2, h);
}

#[test(should_fail)]
fn test_cheater_blocked() {
    let diff: [u8; MAX_DIFF_LEN] = pad_bytes("+++ b/f.py\n+\n+   \n+  # fake\n".as_bytes());
    let h = hash_diff_chunks(diff);
    main(diff, 1, h);
}
