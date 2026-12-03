"""Compare only the two pinned SHA manifests produced by windows.yml."""

import json
import sys
from pathlib import Path

BASELINE = "68cb7c85677733919455b75e8c8ea06821ea3177"
CANDIDATE = "48462cedd2d9c1f7d26aa758cebb784ab62d2efe"
STAGES = ("Source", "Release", "Policy", "Core", "Clippy", "ClippyAll", "Format", "Workspace")


def read_evidence(root, role, sha):
    stages = {}
    for stage in STAGES:
        path = root / f"verification-{role}-{sha}" / f"{stage}.json"
        report = json.loads(path.read_text(encoding="utf-8-sig"))
        if (report["role"], report["sha"], report["stage"]) != (role, sha, stage):
            raise ValueError(f"Unexpected provenance in {path.name} for {role}")
        stages[stage] = report
    return stages


def outcome(report):
    if report["stage"] == "Format" and report["checks"]:
        check = report["checks"][0]
        return f"{check['status']} (exit {check['exitCode']}, {check['formatDiffs']} diff sections)"
    return ", ".join(dict.fromkeys(check["status"] for check in report["checks"])) or "not recorded"


def compare(root):
    before = read_evidence(root, "baseline", BASELINE)
    after = read_evidence(root, "candidate", CANDIDATE)
    fields = ("image", "imageVersion", "os", "target", "rustc", "cargo", "msvc", "windowsSdk", "lockSha256")
    missing = [f for f in fields if not before["Source"].get(f) or not after["Source"].get(f)]
    different = [f for f in fields if before["Source"].get(f) != after["Source"].get(f)]
    print("## Frozen Windows A/B\n")
    print(f"Baseline `{BASELINE}` and candidate `{CANDIDATE}`.\n")
    if missing or different:
        print(f"Missing environment fields: {', '.join(missing) or 'none'}. "
              f"Different environment fields: {', '.join(different) or 'none'}.\n")
    else:
        print("Both jobs reported the same image, toolchains, SDK and dependency lock hash.\n")
    print("| Check | Baseline | Candidate |\n| --- | --- | --- |")
    for stage in STAGES[1:]:
        print(f"| {stage} | {outcome(before[stage])} | {outcome(after[stage])} |")
    print(f"| Release SHA-256 | `{before['Release'].get('sha256', 'unavailable')}` "
          f"| `{after['Release'].get('sha256', 'unavailable')}` |")
    b = set(before["Workspace"]["checks"][0].get("failedTests", []))
    a = set(after["Workspace"]["checks"][0].get("failedTests", []))
    print(f"\nNamed workspace failures observed in both runs: {len(b & a)}. "
          f"Baseline only: {len(b - a)}. Candidate only: {len(a - b)}.")
    if a - b:
        print("\n" + "\n".join(f"- `{name}`" for name in sorted(a - b)))
    print("\nTimeouts or aborted processes can leave tests unreported. "
          "The runner timings cover compilation and tests. Gameplay frame times require a hardware capture.")


if __name__ == "__main__":
    compare(Path(sys.argv[1]))
