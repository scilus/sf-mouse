import os
import json
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
MOCKED_COMMANDS = (
    "mrgrid", "mrinfo", "antsMouseBrainExtraction", "N4BiasFieldCorrection", "fslmaths",
    "ImageMath", "scil_volume_math", "uv", "flirt",
    "scil_dwi_extract_b0", "scil_dwi_powder_average", "mrconvert",
)


class BrainMaskTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in ("b0.nii.gz", "dwi.nii.gz", "dwi.bval"):
            (self.root / name).touch()
        mocks = self.root / "mocks"
        mocks.mkdir()
        for name in MOCKED_COMMANDS:
            (mocks / name).symlink_to("/bin/true")
        self.env = os.environ.copy()
        self.env["NXF_ANSI_LOG"] = "false"
        self.env["PATH"] = str(mocks) + os.pathsep + self.env["PATH"]

    def nextflow(self, script, *args):
        return subprocess.run(
            ["nextflow", "-log", str(self.root / "nextflow.log"), "run", str(ROOT / script),
             "-work-dir", str(self.root / "work"), *args],
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=300,
        )

    def run_method(self, method):
        result = self.nextflow("test/brain_mask/workflow.nf", "-stub-run", "--method", method)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def test_nnunet_method_runs_nnunet_only(self):
        output = self.run_method("nnunet")
        self.assertIn("MASK subject subject___mask.nii.gz", output)
        self.assertIn("MOUSE_BETNNUNET", output)
        self.assertNotIn("MOUSE_BRAINEXTRACTION", output)

    def test_antspynet_method_runs_extraction_only(self):
        output = self.run_method("antspynet")
        self.assertIn("MASK subject subject_mask.nii.gz", output)
        self.assertIn("MOUSE_BRAINEXTRACTION", output)
        self.assertNotIn("MOUSE_BETNNUNET", output)

    def test_unknown_method_fails(self):
        result = self.nextflow("test/brain_mask/workflow.nf", "-stub-run", "--method", "bet")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Unknown brain mask method 'bet'", result.stdout + result.stderr)

    def check_invalid(self, *args):
        result = self.nextflow("main.nf", "--input", str(self.root), "--outdir", str(self.root / "out"), *args)
        self.assertNotEqual(result.returncode, 0)
        return result.stdout + result.stderr

    def test_invalid_eddy_mask_method_is_rejected(self):
        self.assertIn(
            "eddy_mask_method must be one of nnunet, antspynet, supplied",
            self.check_invalid("--run_topup", "--eddy_mask_method", "invalid"),
        )

    def test_invalid_invivo_is_rejected(self):
        self.assertIn(
            "invivo must be true or false, got 'invalid'",
            self.check_invalid("--invivo", "invalid"),
        )

    def test_invalid_eddy_shell_range_is_rejected(self):
        for value in ("0", "nope", "150;echo"):
            with self.subTest(value=value):
                self.assertIn(
                    "eddy_b_range must be a positive integer",
                    self.check_invalid("--run_topup", "--eddy_b_range", value),
                )

    def run_main_mask(self, options, with_mask=False, cli_args=()):
        subject = self.root / "input" / "subject"
        subject.mkdir(parents=True)
        for name in ("sample_dwi.nii.gz", "sample_dwi.bval", "sample_dwi.bvec", "sample_anat.nii.gz"):
            (subject / name).touch()
        if with_mask:
            (subject / "sample_mask.nii.gz").touch()
        params = {
            "input": str(self.root / "input"),
            "outdir": str(self.root / "out"),
            "run_denoising": False,
            "run_eddy": False,
            "run_n4": False,
            "run_resampling": False,
            "run_tracking": False,
            "run_fodf_metrics": False,
            **options,
        }
        config = self.root / "params.json"
        config.write_text(json.dumps(params))
        return self.nextflow("main.nf", "-c", str(ROOT / "test/brain_mask/main.config"),
                             "-stub-run", "-params-file", str(config), *cli_args)

    def test_main_default_uses_nnunet(self):
        result = self.run_main_mask({}, with_mask=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("NNUNET:MOUSE_BETNNUNET", result.stdout + result.stderr)
        tasks = [p for p in (self.root / "work").glob("*/*/.command.sh")
                 if "scil_dwi_powder_average" in p.read_text()]
        self.assertEqual(len(tasks), 1)
        self.assertTrue((tasks[0].parent / "sample_mask.nii.gz").exists())

    def test_main_invivo_takes_precedence_over_supplied_mask(self):
        result = self.run_main_mask({"invivo": True, "data_masked": True}, with_mask=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("BET:MOUSE_BRAINEXTRACTION", result.stdout + result.stderr)
        self.assertNotIn("NNUNET:", result.stdout + result.stderr)

    def test_main_cli_invivo_false_uses_nnunet(self):
        result = self.run_main_mask({}, cli_args=("--invivo", "false"))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("NNUNET:MOUSE_BETNNUNET", result.stdout + result.stderr)
        self.assertNotIn("BET:MOUSE_BRAINEXTRACTION", result.stdout + result.stderr)

    def test_main_cli_invivo_true_uses_antspynet(self):
        result = self.run_main_mask({}, cli_args=("--invivo", "true"))
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("BET:MOUSE_BRAINEXTRACTION", result.stdout + result.stderr)
        self.assertNotIn("NNUNET:", result.stdout + result.stderr)

    def test_main_params_invivo_false_uses_nnunet(self):
        result = self.run_main_mask({"invivo": False})
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("NNUNET:MOUSE_BETNNUNET", result.stdout + result.stderr)
        self.assertNotIn("BET:MOUSE_BRAINEXTRACTION", result.stdout + result.stderr)

    def test_main_supplied_mask_bypasses_extraction(self):
        result = self.run_main_mask({"data_masked": True}, with_mask=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("NNUNET:", result.stdout + result.stderr)
        self.assertNotIn("BET:MOUSE_BRAINEXTRACTION", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
