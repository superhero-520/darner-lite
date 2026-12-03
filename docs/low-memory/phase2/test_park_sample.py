"""Replay a render/park-worker interleaving with the actual Rust decisions.
Usage from the working tree: python3 docs/low-memory/phase2/test_park_sample.py 43eaf14
"""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def function(source, signature):
    first = source.index(signature)
    return source[first:source.index("\n}", first) + 2]


def line(source, prefix):
    return next(row.strip() for row in source.splitlines() if row.strip().startswith(prefix))


def harness(pool, worker):
    # Extract the worker call and the pool sweep expression from this revision.
    tick = function(worker, "fn tick() {")
    arg = re.search(r"let Some\([^\n]+\) = host\.video_memory\(\) else \{\s*return;?\s*\};", tick)[0]
    read = arg.replace("host.video_memory()", "Some(reading)").replace("return", "unreachable!()")
    trim = re.search(r"let park_trim\s*=\s*[^;]+;", pool)[0]
    call = line(tick, "let (mut park_need, promote_room) = ")
    definitions = [function(pool, s) for s in ("pub(crate) fn park_target_with(", "pub(crate) fn park_card_target(",
                                               "pub(crate) fn park_target_less_kept(", "pub(crate) fn card_over(")]
    globals_ = [line(pool, "static " + name + ":") for name in ("PARK_LESS", "PARK_LESS_SETTLED")]
    previous = ""
    if "static CARD_BUDGET:" in pool:
        globals_.append(line(pool, "static CARD_BUDGET:"))
        previous = line(pool, "CARD_BUDGET.store(")
    layers = ["#![allow(dead_code, unused_variables, unused_mut)]", "mod pool {",
              "use std::sync::atomic::{AtomicU64, Ordering};", *globals_, *definitions,
              "fn park_on() -> bool { true }",
              "pub fn previous_draw(budget: u64) {", previous, "}",
              "pub fn trims(memory: Option<[u64; 4]>) -> bool {", trim, "park_trim }", "}",
              line(worker, "const MOVE_MOST:"), line(worker, "const BAND:"), function(worker, "fn plan(")]
    if "fn plan_from_sample(" in worker:
        layers.append(function(worker, "fn plan_from_sample("))
    layers.extend(["fn moves(reading: [u64;4], pending: u64) -> (u64,u64) {", read, call, "(park_need,promote_room) }"])
    return "\n".join(layers)


TRACE = """
fn main() {
    const MIB: u64 = 1 << 20;
    for (old, current, used) in [(8192, 4096, 4000), (8192, 6144, 5900), (4096, 8192, 5900), (16384,16384,14000)] {
        pool::previous_draw(old * MIB);
        let sample = [current * MIB, used * MIB, 7 << 30, 2 << 30];
        let (park, promote) = moves(sample, 0);
        println!("previous={} current={} used={} trim={} park_MiB={} promote_MiB={}", old, current, used,
                 pool::trims(Some(sample)), park/MIB, promote/MIB);
    }
}
"""


def main(base):
    root = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())
    files = ["crates/darner-gpu/src/pool.rs", "crates/darner-gpu/src/resource/park.rs"]
    env = {k: v for k, v in os.environ.items() if not k.startswith("DARNER_")}
    with tempfile.TemporaryDirectory() as tmp:
        rs, exe = Path(tmp, "park.rs"), Path(tmp, "park.exe")
        for ref in [base, None]:
            sources = [(root / f).read_text(encoding="utf-8") if ref is None else
                       subprocess.check_output(["git", "-C", root, "show", f"{ref}:{f}"], text=True) for f in files]
            rs.write_text(harness(*sources) + TRACE, encoding="utf-8")
            subprocess.run(["rustc", "--edition", "2024", rs, "-o", exe], check=True)
            result = subprocess.check_output([exe], text=True, env=env)
            print(ref or "working tree", result, sep="\n")
            expected = (0, 256) if ref else (256, 0)
            for row in result.splitlines()[:2]:
                if f"trim={str(ref is None).lower()} park_MiB={expected[0]} promote_MiB={expected[1]}" not in row:
                    raise RuntimeError("unexpected result for a falling budget")
            rising, steady = result.splitlines()[2:]
            if not (f"trim={str(ref is not None).lower()} park_MiB={expected[1]} promote_MiB={expected[0]}" in rising
                    and "trim=false park_MiB=0 promote_MiB=256" in steady):
                raise RuntimeError("unexpected result for a rising or steady budget")
            if ref is None:
                worker = sources[1]
                start = worker.index("    fn each_move_uses_the_budget_from_its_own_sample")
                test = worker[start:worker.index("\n    }", start) + 6]
                rs.write_text(harness(*sources) + "\nconst MIB: u64 = 1 << 20;\n#[test]\n" + test, encoding="utf-8")
                subprocess.run(["rustc", "--edition", "2024", "--test", rs, "-o", exe], check=True)
                for extra in [{}, {"DARNER_TEX_PARK_CARD_MB": "5500"}, {"DARNER_VRAM_BUDGET_MB": "6144"}]:
                    subprocess.run([exe], env=env | extra, check=True)


if __name__ == "__main__":
    main(sys.argv[1])
