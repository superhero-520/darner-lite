"""Replay ahead::fill's decision code from the base and working tree with counted DXGI reads."""
from pathlib import Path
import re
import subprocess
import sys
import tempfile


FILE = "crates/darner-gpu/src/ahead.rs"
TRACE = """
const SIZE: u64 = 65536;
struct Host(usize, Option<[u64; 4]>);
impl Host {
    fn video_memory(&mut self) -> Option<[u64; 4]> { self.0 += 1; self.1 }
}
fn card_pct() -> u64 { 70 }
fn check(goal: usize, shared: usize, card: usize, card_want: usize, said: bool, card_wanted: bool,
         ram_high: bool, card_high: bool, host: &mut Host) -> (bool, bool, bool) {
    let want = goal;
    DECISIONS
    (more_shared, more_card, !more_shared && !more_card && (FIRST_LOT))
}
fn main() {
    for local in [4u64, 6, 8, 16] {
        for usage in [None, Some([local<<30, 1<<30, 0, 0]), Some([local<<30, local<<30, 0, 0])] {
            let mut host = Host(0, usage);
            let flags = [false, true];
            for said in flags { for wanted in flags { for ram in flags { for gpu in flags {
                for shared in [511, 512] { for target in [0, 256, 512, 1024] { for card in [0, 256, 511, 512, 1024] {
                    if !said && target != 512 {continue}
                    println!("{:?}", check(512, shared, card, target, said, wanted, ram, gpu, &mut host));
                }}}
            }}}}
        }
    }
    let mut host = Host(0, Some([6<<30, 2<<30, 7<<30, 0]));
    for _ in 0..50 { assert_eq!(check(512, 512, 512, 512, true, true, false, false, &mut host), (false,false,false)); }
    println!("idle_reads {}", host.0);
    host.0 = 0;
    for used in [2<<30, 6<<30, 2<<30] {
        host.1.as_mut().unwrap()[1] = used;
        assert_eq!(check(512, 512, 511, 512, true, true, false, false, &mut host).1, used == 2<<30);
    }
    println!("refill_reads {}", host.0);
}
"""


def run(source, tmp):
    decision = re.search(r"        let (?:card_room|refill_card) = .*?let \(more_shared, more_card\) = \(.*?\n        \);", source, re.S)[0]
    full = re.search(r"            if (!said && shared >= want .*?) \{", source)[1]
    helper = re.search(r"fn wants_card_buffer\(.*?\n\}", source, re.S)
    path, exe = Path(tmp, "replay.rs"), Path(tmp, "replay.exe")
    program = TRACE.replace("DECISIONS", decision).replace("FIRST_LOT", full)
    path.write_text((helper[0] if helper else "") + "\n" + program, encoding="utf-8")
    subprocess.run(["rustc", "--edition", "2024", path, "-o", exe], check=True)
    return subprocess.check_output([exe], text=True).splitlines()


def main():
    root = Path(__file__).resolve().parents[3]
    base = sys.argv[1] if len(sys.argv) > 1 else "f1505c0"
    with tempfile.TemporaryDirectory() as tmp:
        old = run(subprocess.check_output(["git", "-C", root, "show", f"{base}:{FILE}"], text=True), tmp)
        new = run((root / FILE).read_text(encoding="utf-8"), tmp)
    if old[:-2] != new[:-2] or old[-2:] != ["idle_reads 50", "refill_reads 3"] or new[-2:] != ["idle_reads 0", "refill_reads 3"]:
        raise RuntimeError("unexpected refill decisions or query counts")
    print(f"{len(old)-2} decision tuples matched. 50 full-store passes: queries 50 -> 0. Three refill passes: 3 -> 3.")


if __name__ == "__main__":
    main()
