import os
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class ApplyTopupTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        for name in ("image.nii.gz", "fieldcoef.nii.gz", "movpar.txt"):
            (self.root / name).touch()

    def run_workflow(self, direction, *args):
        env = os.environ.copy()
        env["NXF_ANSI_LOG"] = "false"
        return subprocess.run(
            ["nextflow", "-log", str(self.root / "nextflow.log"), "run",
             str(ROOT / "test/topup/applytopup_workflow.nf"), "-work-dir", str(self.root / "work"),
             "--direction", direction, *args],
            cwd=self.root, env=env, capture_output=True, text=True, timeout=300,
        )

    def test_stub_emits_corrected_image(self):
        result = self.run_workflow("y", "-stub-run")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("CORRECTED subject subject__topup_corrected.nii.gz", result.stdout + result.stderr)

    def test_rejects_unknown_direction(self):
        result = self.run_workflow("j")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("meta.dir must be x, y or z", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
