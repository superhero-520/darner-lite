import importlib.util
import contextlib
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("diag", Path(__file__).resolve().parents[1] / "gpu-diagnostics.py")
diag = importlib.util.module_from_spec(spec)
spec.loader.exec_module(diag)


class DiagnosticTests(unittest.TestCase):
    def failure(self, name, text, exit_code=101):
        return diag.classify(name, f"test {name} ... {text}", exit_code, False)

    def test_host_gate_requires_its_message(self):
        r = self.failure(diag.GPU, "highest shader model here 0x65; such a root signature was refused)", 3)
        self.assertEqual(r["categories"], ["shader_model_below_6_6", "direct_indexed_root_refused"])
        self.assertEqual((r["reportedShaderModel"], r["directRoot"]), ("0x65", "refused"))
        self.assertEqual(self.failure(diag.GPU, "", 3)["categories"], ["unknown"])
        self.assertEqual(self.failure(diag.GPU, "no SM 6.6 device available")["categories"], ["no_sm66_backend"])

    def test_wave_values_and_private_output(self):
        text = ("panicked at C:\\private\\crates\\darner-shader\\src\\emit\\wave64_tests.rs:1640:5:\n"
                "expected recovered WaveSize(32)\n left: Some(64)\n right: Some(32)\n/private/game 0xdeadbeef HRESULT(0x80070057)")
        r = self.failure(diag.WAVE, text)
        self.assertEqual((r["categories"], r["actualWaveSize"], r["expectedWaveSize"]), (["wave_size_assertion"], 64, 32))
        self.assertEqual((r["sourceFile"], r["sourceLine"]), ("crates/darner-shader/src/emit/wave64_tests.rs", 1640))
        self.assertEqual(r["hresults"], ["0x80070057"])
        self.assertNotIn("deadbeef", json.dumps(r))
        self.assertNotIn("private", json.dumps(r))

    def test_early_z_requires_specific_output_and_warp_has_a_tier_skip(self):
        self.assertEqual(self.failure(diag.EARLY, "hardware opaque graphics PSO failed: (0x887A0005)")["categories"], ["early_z_graphics_pso"])
        self.assertEqual(self.failure(diag.EARLY, "panicked at emit/waterfall_tests.rs:1105:5:\nassertion failed")["categories"], ["early_z_assertion"])
        self.assertEqual(self.failure(diag.EARLY, "panicked before validation")["categories"], ["unknown"])
        self.assertEqual(self.failure(diag.WARP, "\nWARP: cannot make device")["categories"], ["warp_device_unavailable"])
        success = f"test {diag.WARP} ... WARP without DXR 1.1 here: pipeline not made\nok\ntest result: ok. 1 passed; 0 failed;"
        r = diag.classify(diag.WARP, success, 0, False)
        self.assertEqual((r["status"], r["coverage"]), ("passed", "dxr_1_1_pipeline_skipped"))
        self.assertEqual(diag.classify(diag.GPU, success, 0, False)["status"], "missing-test")
        self.assertEqual(diag.classify(diag.WARP, success, None, True)["status"], "timeout")

    def test_coverage_is_independent_of_process_exit(self):
        for case, detail, key, value in [
            (diag.WAVE, "no SM 6.6 hardware device; not run", "coverage", "hardware_dispatch_not_run"),
            (diag.EARLY, "Early-Z warp PSOs: device unavailable\nEarly-Z hardware PSOs: created\nEarly-Z DXIL: validated",
             "earlyZChecks", {"warp": "unsupported", "hardware": "passed", "validator": "passed"}),
            (diag.EARLY, "Early-Z DXIL: validator unavailable", "earlyZChecks", {"validator": "not_run"}),
        ]:
            output = f"test {case} ... {detail}\nok\ntest result: ok. 1 passed; 0 failed;"
            result = diag.classify(case, output, 0, False)
            self.assertEqual(result["status"], "passed")
            self.assertEqual(result[key], value)
        failure = self.failure(diag.EARLY, "DXIL validation failed: Not all elements of output SV_Depth were written.")
        self.assertEqual(failure["status"], "failed")
        self.assertEqual(failure["earlyZChecks"], {"validator": "failed"})
        self.assertEqual(failure["validatorRule"], "unwritten_sv_depth")

    def test_missing_executables_have_no_test_result(self):
        sha = "1" * 40
        with tempfile.TemporaryDirectory() as temp, patch.object(diag, "build", return_value=(1, {}, "failed")), \
                patch.object(subprocess, "check_output", return_value=sha), contextlib.redirect_stdout(io.StringIO()):
            out = Path(temp) / "report.json"
            self.assertEqual(diag.main(sha, out), 1)
            tests = json.loads(out.read_text())["tests"]
        self.assertEqual([t["test"] for t in tests], [diag.GPU, diag.WAVE, diag.EARLY, diag.WARP])
        self.assertTrue(all(t["status"] == "not_run" and t["exitCode"] is None and not t["matched"] for t in tests))

    def test_device_exit_preserves_failure_and_reports_unexecuted_operations(self):
        gpu = self.failure(diag.GPU, "highest shader model here 0x62; such a root signature was made)", 3)
        self.assertEqual((gpu["status"], gpu["exitCode"], gpu["coverage"]),
                         ("failed", 3, "upload_queue_operations_not_run"))
        warp = self.failure(diag.WARP, "\nWARP: device unavailable")
        self.assertEqual((warp["status"], warp["coverage"]), ("failed", "ray_query_pipeline_not_run"))

    def test_failed_case_does_not_hide_the_other_processes(self):
        names = []
        def run(args, *, stdout, stderr, timeout):
            exe, name, *flags = args
            names.append(name)
            self.assertEqual(exe, "gpu.exe" if name == diag.GPU else "shader.exe")
            self.assertEqual(flags, ["--exact", "--test-threads=1", "--nocapture"])
            stdout.write(f"test {name} ... ".encode())
            if name == diag.GPU:
                return subprocess.CompletedProcess(args, 3)
            if name == diag.WAVE:
                raise subprocess.TimeoutExpired(args, timeout)
            stdout.write(b"ok\ntest result: ok. 1 passed; 0 failed;")
            return subprocess.CompletedProcess(args, 0)
        sha = "1" * 40
        bins = {"darner_gpu": "gpu.exe", "darner_shader": "shader.exe"}
        with tempfile.TemporaryDirectory() as temp, patch.object(diag, "build", return_value=(0, bins, "ready")), \
                patch.object(subprocess, "check_output", return_value=sha), patch.object(subprocess, "run", run), \
                contextlib.redirect_stdout(io.StringIO()) as annotations:
            out = Path(temp) / "report.json"
            self.assertEqual(diag.main(sha, out), 1)
            report = json.loads(out.read_text())["tests"]
        self.assertEqual(annotations.getvalue().count("::error title="), 2)
        self.assertEqual([r["status"] for r in report], ["failed", "timeout", "passed", "passed"])
        self.assertEqual(names, [diag.GPU, diag.WAVE, diag.EARLY, diag.WARP])
        self.assertTrue(all(r["matched"] for r in report))


if __name__ == "__main__":
    unittest.main()
