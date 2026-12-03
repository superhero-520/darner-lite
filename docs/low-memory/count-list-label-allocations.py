"""Count allocator calls in two revisions' actual cardmeter::name_of using synthetic labels."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile


COUNTER = """
use std::alloc::{GlobalAlloc, Layout, System};
use std::hint::black_box;
use std::sync::atomic::{AtomicUsize, Ordering};

struct Counter;
static CALLS: AtomicUsize = AtomicUsize::new(0);
unsafe impl GlobalAlloc for Counter {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        CALLS.fetch_add(1, Ordering::Relaxed);
        unsafe { System.alloc(layout) }
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, size: usize) -> *mut u8 {
        CALLS.fetch_add(1, Ordering::Relaxed);
        unsafe { System.realloc(ptr, layout, size) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}
#[global_allocator]
static ALLOCATOR: Counter = Counter;

fn main() {
    for count in [0, 1, 2] {
        let names = (0..count).map(|i| format!("{i}{}", "0123456789".repeat(8))).collect();
        let before = CALLS.load(Ordering::Relaxed);
        let mut bytes = 0;
        for _ in 0..100_000 {
            bytes += black_box(name_of(black_box(&names))).len();
        }
        let calls = CALLS.load(Ordering::Relaxed) - before;
        println!("{count},{calls},{bytes}");
    }
}
"""


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("revision", nargs="+", help="Local Git revisions to compare")
    revisions = args.parse_args().revision
    print("revision,pipeline_names,allocation_calls,output_bytes")
    with tempfile.TemporaryDirectory() as folder:
        src = Path(folder, "bench.rs")
        exe = Path(folder, "bench.exe" if sys.platform == "win32" else "bench")
        for revision in revisions:
            commit = subprocess.check_output(
                ["git", "rev-parse", "--verify", "--end-of-options", revision + "^{commit}"], text=True
            ).strip()
            module = subprocess.check_output(
                ["git", "show", commit + ":crates/darner-gpu/src/cardmeter.rs"], encoding="utf-8"
            )
            start = module.index("\nfn name_of(")
            end = module.index("\n}", start) + 2
            src.write_text(module[start:end] + COUNTER, encoding="utf-8")
            subprocess.run(["rustc", "--edition", "2024", "-O", str(src), "-o", str(exe)], check=True)
            for row in subprocess.check_output([str(exe)], text=True).splitlines():
                print(f"{commit},{row}")


if __name__ == "__main__":
    main()
