import os
import subprocess
import tempfile
import unittest
from pathlib import Path

import nibabel as nib
import numpy as np


ROOT = Path(__file__).resolve().parents[2]


@unittest.skipUnless(os.environ.get("SFMOUSE_REAL_MASK_TEST") == "1", "requires Docker imaging container")
class MaskComponentTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        image = np.zeros((16, 16, 16), dtype=np.float32)
        image[4:12, 4:12, 4:12] = 1
        self.image = image
        self.reference = self.root / "reference.nii.gz"
        self.mask = self.root / "mask.nii.gz"
        nib.save(nib.Nifti1Image(image, np.eye(4)), self.reference)
        nib.save(nib.Nifti1Image(image, np.eye(4)), self.mask)

    def run_component(self, component, *args):
        return subprocess.run(
            ["nextflow", "-log", str(self.root / "nextflow.log"), "run",
             str(ROOT / "test/brain_mask/component_workflow.nf"),
             "-work-dir", str(self.root / "work"), "-with-docker", "scilus/scilus:2.2.2",
             "--component", component, "--reference", str(self.reference), "--mask", str(self.mask),
             *args],
            cwd=self.root, capture_output=True, text=True, timeout=300,
        )

    def test_validate_accepts_matching_nonempty_mask(self):
        result = self.run_component("validate")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        output = next(line.split()[1] for line in result.stdout.splitlines() if line.startswith("MASK "))
        np.testing.assert_array_equal(nib.load(output).get_fdata(), self.image)

    def test_validate_rejects_mismatched_grid(self):
        nib.save(nib.Nifti1Image(self.image, np.diag([2, 1, 1, 1])), self.mask)
        result = self.run_component("validate")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Mask must be a 3D image on the reference DWI grid.", result.stdout + result.stderr)

    def test_validate_rejects_empty_mask(self):
        nib.save(nib.Nifti1Image(np.zeros_like(self.image), np.eye(4)), self.mask)
        result = self.run_component("validate")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("at least one positive voxel", result.stdout + result.stderr)

if __name__ == "__main__":
    unittest.main()
