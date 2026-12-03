"""Compile the two real park allocation gates for a frozen base and the working tree."""
from pathlib import Path
import subprocess
import sys
import tempfile


POOL = "crates/darner-gpu/src/pool.rs"
CASES = [
    "parked_block_reservations_share_the_nonlocal_ceiling_between_samples",
    "parked_blocks_respect_shared_gpu_budget_and_host_ram_floors",
]


def item(source, name, indent=""):
    start = source.index(f"fn {name}(")
    end = source.index("\n" + indent + "}", start)
    return source[start:end + len(indent) + 2]


def harness(source, tests):
    lines = ["use std::sync::atomic::{AtomicU64,Ordering};"]
    for name in ("BLOCK", "PARK_SPARE", "PARK_SHARED_KEEP_MIN", "PARK_SHARED_KEEP_MAX"):
        lines.append(next(line for line in source.splitlines() if line.startswith(f"const {name}:")))
    for name in ("take_headroom", "default_park_shared_keep_free", "park_spares", "pc_shared_limit",
                 "park_shared_headroom", "pc_shared_has_room"):
        if f"fn {name}(" in source:
            lines.append(item(source, name))
    for case in CASES:
        lines.extend(["#[test]", item(tests, case, "    ")])
    return "\n".join(lines) + "\n" + TRACE


TRACE = """
#[test]
fn oscillating_nonlocal_budgets() {
    const GIB: u64 = 1 << 30;
    for local in [4, 6, 8, 16].map(|n| n * GIB) {
        for (normal, keep) in [(7 * GIB, Some(0)), (32 * GIB, None), (7 * GIB, None)] {
            let used = normal / 100 * 85 - 2 * BLOCK;
            let mut normal_grants = 0;
            let mut low_grants = 0;
            let mut late_refusals = 0;
            for sample in 0..120 {
                let budget = if sample % 2 == 0 { normal } else { normal - GIB };
                let left = park_shared_headroom(Some([local, 0, budget, used]), 0, None, keep,
                    Some(8 * GIB), GIB, Some(8 * GIB), 2 * GIB, false);
                let grants = AtomicU64::new(left);
                while take_headroom(&grants) {
                    if !pc_shared_has_room(budget, used, false) {
                        late_refusals += 1;
                        break;
                    }
                    if sample % 2 == 0 { normal_grants += 1 } else { low_grants += 1 }
                }
            }
            println!("grants local={} nonlocal={} reserve={keep:?} normal={} low={} late_refusals={}",
                local / GIB, normal / GIB, normal_grants, low_grants, late_refusals);
        }
    }
}
"""


def main():
    base = sys.argv[1] if len(sys.argv) > 1 else "f1505c0"
    root = Path(__file__).resolve().parents[3]
    changed = (root / POOL).read_text(encoding="utf-8")
    before = subprocess.check_output(["git", "-C", root, "show", f"{base}:{POOL}"], text=True)
    with tempfile.TemporaryDirectory() as tmp:
        src, exe = Path(tmp, "probe.rs"), Path(tmp, "probe.exe")
        for name, source, fixed in ((base, before, False), ("working tree", changed, True)):
            src.write_text(harness(source, changed), encoding="utf-8")
            subprocess.run(["rustc", "--edition", "2024", "--test", src, "-o", exe], check=True)
            for case in CASES:
                result = subprocess.run([exe, "--exact", case], capture_output=True, text=True)
                wanted = fixed or case != CASES[0]
                if (result.returncode == 0) != wanted or (not wanted and "left: 8" not in result.stdout):
                    raise RuntimeError(result.stdout + result.stderr)
                print(name, case, "passed" if wanted else "failed as expected (8 grants, expected 2)")
            replay = subprocess.check_output([exe, "--exact", "oscillating_nonlocal_budgets", "--nocapture"],
                                             text=True)
            rows = [line for line in replay.splitlines() if line.startswith("grants ")]
            if len(rows) != 12:
                raise RuntimeError(replay)
            for row in rows:
                if "nonlocal=7 reserve=None" in row:
                    n = 0
                elif fixed:
                    n = 120
                elif "nonlocal=7 " in row:
                    n = 1080
                else:
                    n = 1800
                late = 60 if not fixed and n else 0
                if not row.endswith(f"normal={n} low=0 late_refusals={late}"):
                    raise RuntimeError(row)
            print(name, *rows, sep="\n")


if __name__ == "__main__":
    main()
