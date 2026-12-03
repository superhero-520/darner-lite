"""Run four fixed Windows regressions. Only classified evidence leaves the runner."""
import json
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

GPU = "host::upq::tests::uploads_preserve_bytes_and_reuse_only_after_drawing"
WAVE = "emit::wave64_tests::lds_shared_atomic_add_producer_executes_wave32_on_hardware"
EARLY = "emit::waterfall_tests::sampled_marks_restore_early_depth_only_when_safe_in_pixel_shaders"
WARP = "emit::rayquery_tests::a_ray_query_program_validates_and_makes_a_pipeline_on_warp"
CASES = {"darner_gpu": (GPU,), "darner_shader": (WAVE, EARLY, WARP)}
TIMEOUT = 120
BUILD_TIMEOUT = 40 * 60


def classify(name, output, exit_code, timed_out):
    matched = bool(re.search(r"^test " + re.escape(name) + r" \.\.\.", output, re.M))
    result = {"test": name, "matched": matched, "exitCode": exit_code,
              "status": "failed", "categories": [], "hresults": []}
    if timed_out:
        result["status"] = "timeout"
    elif exit_code == 0:
        complete = re.search(r"^test result: ok\. 1 passed; 0 failed;", output, re.M)
        result["status"] = "passed" if matched and complete else "missing-test"
    if name == WAVE and ("no SM 6.6 hardware device; not run" in output
                         or "device does not support WaveSize(32)" in output and "not run" in output):
        result["coverage"] = "hardware_dispatch_not_run"
    if name == EARLY:
        stages = {}
        for backend in ("hardware", "warp"):
            for marker, status in (("device unavailable", "unsupported"), ("created", "passed")):
                if f"Early-Z {backend} PSOs: {marker}" in output:
                    stages[backend] = status
        if "Early-Z DXIL: validated" in output:
            stages["validator"] = "passed"
        elif "Early-Z DXIL: validator unavailable" in output:
            stages["validator"] = "not_run"
        elif "DXIL validation failed" in output:
            stages["validator"] = "failed"
            if "Not all elements of output SV_Depth were written." in output:
                result["validatorRule"] = "unwritten_sv_depth"
        if stages:
            result["earlyZChecks"] = stages
    if name == WARP and "WARP without DXR 1.1 here: pipeline not made" in output:
        result["coverage"] = "dxr_1_1_pipeline_skipped"
    if result["status"] == "passed":
        return result
    # Keep a line number from project source, even when the cause is unknown.
    # The runner's absolute path and the panic body stay private.
    panic = re.search(r"panicked at [^\n]*?(crates/darner-(?:gpu|shader)/src/"
                      r"(?:host(?:/upq)?|emit/(?:host|rayquery_tests|wave64_tests|waterfall_tests))\.rs)"
                      r":(\d{1,6}):\d+:", output.replace("\\", "/"))
    if panic:
        result.update(sourceFile=panic[1], sourceLine=int(panic[2]))

    categories = result["categories"]
    capability = re.search(r"highest shader model here (0x[0-9a-f]{1,4}); such a root signature was (made|refused)\)", output)
    if name == GPU and capability:
        model, root = capability.groups()
        result.update(reportedShaderModel=model, directRoot=root, coverage="upload_queue_operations_not_run")
        if int(model, 16) < 0x66:
            categories.append("shader_model_below_6_6")
        if root == "refused":
            categories.append("direct_indexed_root_refused")
        if not categories:
            categories.append("shader_model_query_failed")
    elif "neither hardware nor WARP SM 6.6 device available" in output or "no SM 6.6 device available" in output:
        categories.append("no_sm66_backend")
    elif name == GPU and "D3D12 device required for upload queue test" in output:
        categories.append("host_device_unavailable")
        result["coverage"] = "upload_queue_operations_not_run"
    elif name == WARP and re.search(r"^WARP:", output, re.M):
        categories.append("warp_device_unavailable")
        result["coverage"] = "ray_query_pipeline_not_run"
    elif name == WAVE and "expected recovered WaveSize(32)" in output:
        categories.append("wave_size_assertion")
        sizes = re.search(r"left: Some\((32|64)\)\s+right: Some\((32|64)\)", output)
        if sizes:
            result.update(actualWaveSize=int(sizes[1]), expectedWaveSize=int(sizes[2]))
    elif name == EARLY:
        if re.search(r"(hardware|warp) (opaque|looped) graphics PSO failed:", output):
            categories.append("early_z_graphics_pso")
        elif "DXIL validation failed" in output:
            categories.append("early_z_dxil_validation")
        elif re.search(r"panicked at [^\n]*waterfall_tests\.rs:\d+:\d+:\s*assertion", output):
            categories.append("early_z_assertion")
    if not categories:
        categories.append("unknown")
    # Accept tagged HRESULTs and known Windows error codes in the Display suffix.
    # An unlabelled address or shader literal can also look like eight hex digits.
    tagged = re.findall(r"\bHRESULT[(:= ]+(0x[89a-f][0-9a-f]{7})\b", output, re.I)
    known = re.findall(r"\((0x(?:8007000[5e]|80070057|8000400[125]|887a000[4567]|887a002[02d]|887e000[12]))\)", output, re.I)
    result["hresults"] = sorted({code.lower() for code in tagged + known})
    return result


def build():
    args = ["cargo", "test", "--locked", "--target", "x86_64-pc-windows-msvc",
            "--no-run", "--lib", "-p", "darner-gpu", "-p", "darner-shader",
            "--features", "darner-shader/host", "--message-format=json"]
    try:
        proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=BUILD_TIMEOUT)
    except subprocess.TimeoutExpired:
        return None, {}, "timeout"
    except OSError:
        return None, {}, "could_not_start"
    binaries = {}
    if proc.returncode == 0:
        for line in proc.stdout.splitlines():
            message = json.loads(line)
            if message.get("reason") == "compiler-artifact" and message["profile"]["test"]:
                target, exe = message["target"], message.get("executable")
                if target["name"] in CASES and target["kind"] == ["lib"] and exe:
                    if target["name"] in binaries:
                        return proc.returncode, {}, "ambiguous_test_executable"
                    binaries[target["name"]] = exe
    status = "ready" if set(binaries) == set(CASES) else "missing_test_executable"
    return proc.returncode, binaries, "failed" if proc.returncode else status


def run_test(exe, name):
    started = time.monotonic()
    # The two streams share a private temporary handle. Nothing from the
    # program is inherited by the Actions log or copied into an artifact.
    with tempfile.TemporaryFile() as stream:
        try:
            proc = subprocess.run([exe, name, "--exact", "--test-threads=1", "--nocapture"],
                                  stdout=stream, stderr=subprocess.STDOUT, timeout=TIMEOUT)
            code, timed_out = proc.returncode, False
        except subprocess.TimeoutExpired:
            code, timed_out = None, True
        except OSError:
            return {"test": name, "matched": False, "exitCode": None, "status": "could_not_start",
                    "categories": ["unknown"], "hresults": []}
        stream.seek(0)
        # Preserve the libtest start and final reason even if a driver is noisy.
        limit = 512 * 1024
        raw = stream.read(limit)
        if stream.seek(0, 2) > limit:
            size = stream.tell()
            stream.seek(max(limit, size - limit))
            raw += b"\n" + stream.read(limit)
        output = raw.decode("utf-8", "replace").replace("\r\n", "\n")
    record = classify(name, output, code, timed_out)
    record["seconds"] = round(time.monotonic() - started, 2)
    return record


def main(sha, destination):
    actual = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    if not re.fullmatch(r"[0-9a-f]{40}", sha) or sha != actual:
        raise SystemExit("Unexpected source checkout")
    build_code, binaries, status = build()
    report = {"source": sha, "buildExitCode": build_code, "buildStatus": status,
              "limitSecondsPerTest": TIMEOUT, "tests": []}
    for package, names in CASES.items():
        exe = binaries.get(package)
        if exe is None:
            report["tests"].extend({"test": name, "matched": False, "exitCode": None,
                                    "status": "not_run", "categories": [], "hresults": []}
                                   for name in names)
            continue
        for name in names:
            record = run_test(exe, name)
            report["tests"].append(record)
            level = "notice" if record["status"] == "passed" else "error"
            details = [f"exit {record['exitCode']}"] + record["categories"] + record["hresults"]
            if "reportedShaderModel" in record:
                details.append(f"SM {record['reportedShaderModel']}, root {record['directRoot']}")
            if "actualWaveSize" in record:
                details.append(f"wave {record['actualWaveSize']}, expected {record['expectedWaveSize']}")
            if "coverage" in record:
                details.append(record["coverage"])
            print(f"::{level} title=GPU diagnostic::{name}: {record['status']} ({', '.join(details)})", flush=True)
    if status != "ready":
        print(f"::error::Windows test build: {status}")
    destination.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return int(status != "ready" or any(r["status"] != "passed" for r in report["tests"]))


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], Path(sys.argv[2])))
