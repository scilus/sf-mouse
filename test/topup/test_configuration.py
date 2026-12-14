import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class ConfigurationTests(unittest.TestCase):
    def test_topup_validation_matrix(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            result = subprocess.run(
                ["nextflow", "-log", str(root / "nextflow.log"), "run",
                 str(ROOT / "test/topup/validation.nf"), "-work-dir", str(root / "work")],
                cwd=root, env={**os.environ, "NXF_ANSI_LOG": "false"},
                capture_output=True, text=True, timeout=180,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("TOPUP_VALIDATION_TESTS_PASSED", result.stdout)

    def test_topup_parameter_defaults(self):
        with tempfile.TemporaryDirectory() as temporary:
            result = subprocess.run(
                ["nextflow", "-log", str(Path(temporary) / "nextflow.log"),
                 "config", "-flat", str(ROOT)],
                cwd=temporary, env={**os.environ, "NXF_ANSI_LOG": "false"},
                capture_output=True, text=True, timeout=180,
            )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for expected in (
            "params.run_topup = false",
            "params.eddy_b_range = null",
            "params.eddy_mask_method = null",
            "params.topup_forward_phase_encoding = null",
            "params.topup_forward_readout = null",
            "params.topup_reverse_phase_encoding = null",
            "params.topup_reverse_readout = null",
            "params.topup_config = 'b02b0.cnf'",
            "params.topup_config_file = null",
            "params.topup_run_qc = true",
        ):
            self.assertIn(expected, result.stdout)

    def test_topup_schema_group(self):
        schema = json.loads((ROOT / "nextflow_schema.json").read_text())
        run_topup = schema["$defs"]["skip_steps_options"]["properties"]["run_topup"]
        self.assertIs(run_topup["default"], False)
        self.assertIn({"$ref": "#/$defs/topup_options"}, schema["allOf"])
        properties = schema["$defs"]["topup_options"]["properties"]
        self.assertEqual(properties["topup_forward_phase_encoding"]["enum"], ["i", "j", "k"])
        self.assertEqual(properties["topup_reverse_phase_encoding"]["enum"], ["i-", "j-", "k-"])
        for direction in ("forward", "reverse"):
            self.assertEqual(properties[f"topup_{direction}_readout"]["minimum"], 0.00005)
        self.assertEqual(properties["topup_config"]["default"], "b02b0.cnf")
        self.assertTrue(properties["topup_config_file"]["exists"])
        self.assertIs(properties["topup_run_qc"]["default"], True)

    def test_brain_mask_schema_group(self):
        schema = json.loads((ROOT / "nextflow_schema.json").read_text())
        self.assertIn({"$ref": "#/$defs/brain_mask_options"}, schema["allOf"])
        properties = schema["$defs"]["brain_mask_options"]["properties"]
        self.assertEqual(properties["eddy_mask_method"]["enum"], ["nnunet", "antspynet", "supplied"])
        self.assertNotIn("default", properties["eddy_mask_method"])
        self.assertIn("antspynet for invivo data and nnunet otherwise", properties["eddy_mask_method"]["description"])
        self.assertIn("Topup-corrected forward b=0", properties["eddy_mask_method"]["description"])
        self.assertIn("antsMouseBrainExtraction", properties["eddy_mask_method"]["description"])
        self.assertEqual(properties["eddy_b_range"]["minimum"], 1)

    def test_eddy_range_is_passed_only_when_set(self):
        with tempfile.TemporaryDirectory() as temporary:
            for value, expected in ((None, "--niter=15"), ("150", "--niter=15 --b_range=150")):
                args = [] if value is None else ["--eddy_b_range", value]
                result = subprocess.run(
                    ["nextflow", "-log", str(Path(temporary) / "nextflow.log"), "run",
                     str(ROOT / "test/topup/eddy_range_workflow.nf"), "-c", str(ROOT / "nextflow.config"),
                     "-work-dir", str(Path(temporary) / "work"),
                     "--outdir", str(Path(temporary) / "results"), *args],
                    cwd=temporary, env={**os.environ, "NXF_ANSI_LOG": "false"},
                    capture_output=True, text=True, timeout=180,
                )
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(f"EDDY_ARGS {expected}", result.stdout)
                if value is None:
                    self.assertNotIn("--b_range=", result.stdout)
                self.assertTrue((Path(temporary) / "results/subject/dwi/subject_desc-eddy_mask.nii.gz").exists())

    def test_pre_eddy_powder_threshold_is_scoped(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            for name in ("dwi.nii.gz", "dwi.bval"):
                (root / name).touch()
            command = root / "scil_dwi_powder_average"
            command.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\" > powder.args\ntouch \"$3\"\n")
            command.chmod(0o755)
            (root / "uv").symlink_to("/bin/true")
            result = subprocess.run(
                ["nextflow", "-log", str(root / "nextflow.log"), "run",
                 str(ROOT / "test/topup/powder_threshold_workflow.nf"),
                 "-c", str(ROOT / "nextflow.config"), "-work-dir", str(root / "work"),
                 "--dwi", str(root / "dwi.nii.gz"), "--bval", str(root / "dwi.bval"),
                 "--b0_threshold", "150"],
                cwd=root, env={**os.environ, "NXF_ANSI_LOG": "false",
                               "PATH": str(root) + os.pathsep + os.environ["PATH"]},
                capture_output=True, text=True, timeout=180,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            args = {}
            for path in (root / "work").glob("*/*/powder.args"):
                lines = path.read_text().splitlines()
                args[lines[2]] = lines
            self.assertEqual(set(args), {"eddy_pwd_avg.nii.gz", "downstream_pwd_avg.nii.gz"})
            self.assertIn("--b0_thr", args["eddy_pwd_avg.nii.gz"])
            self.assertIn("150", args["eddy_pwd_avg.nii.gz"])

    def test_candidate_configurations(self):
        schedules = []
        for species in ("mouse", "rat"):
            config = ROOT / "assets" / "topup" / f"{species}-candidate.cnf"
            options = {}
            for line in config.read_text().splitlines():
                if line.startswith("--"):
                    key, value = line.split("=", 1)
                    options[key] = value
            for key in ("--warpres", "--subsamp", "--fwhm", "--miter", "--lambda", "--estmov", "--minmet"):
                self.assertEqual(len(options[key].split(",")), 9, f"{species}: {key}")
            self.assertEqual(options["--subsamp"], "1,1,1,1,1,1,1,1,1")
            self.assertEqual(options["--warpres"], "2,1.6,1.4,1.2,1,0.6,0.4,0.4,0.4")
            self.assertEqual(options["--fwhm"], "0.8,0.6,0.4,0.3,0.3,0.2,0.1,0,0")
            schedules.append(options)
        self.assertEqual(*schedules)


if __name__ == "__main__":
    unittest.main()
