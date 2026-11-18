import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
MOCKED_COMMANDS = (
    "mrgrid", "mrinfo", "antsMouseBrainExtraction", "N4BiasFieldCorrection", "fslmaths",
    "ImageMath", "scil_volume_math", "uv", "flirt",
)


class BrainMaskTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in ("b0.nii.gz", "avg.nii.gz", "anat.nii.gz"):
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

    def test_anat_method_runs_anatomical_extraction_only(self):
        output = self.run_method("anat")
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

    def test_invalid_method_is_rejected(self):
        self.assertIn("brain_mask_method must be one of nnunet, anat", self.check_invalid("--brain_mask_method", "bet"))

    def test_invalid_input_is_rejected(self):
        self.assertIn("brain_mask_input must be one of dwi, anat", self.check_invalid("--brain_mask_input", "t2"))

    def test_nnunet_with_anat_input_is_rejected(self):
        self.assertIn("brain_mask_method nnunet needs", self.check_invalid("--brain_mask_input", "anat"))


if __name__ == "__main__":
    unittest.main()
