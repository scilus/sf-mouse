import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]


class EddyModuleTests(unittest.TestCase):
    def test_fractional_nan_percentage_is_detected(self):
        source = (ROOT / "modules/nf-neuro/preproc/eddy/main.nf").read_text()
        self.assertIn(
            """if awk -v percentage="\\${nan_percentage}" 'BEGIN { exit !(percentage > 0) }';""",
            source,
        )
        for percentage, expected in (("0", 1), ("0.01", 0), ("1", 0)):
            result = subprocess.run(
                ["awk", "-v", f"percentage={percentage}", "BEGIN { exit !(percentage > 0) }"],
                check=False,
            )
            self.assertEqual(result.returncode, expected)

    def test_optional_mask_input_replaces_bet(self):
        source = (ROOT / "modules/nf-neuro/preproc/eddy/main.nf").read_text()
        self.assertIn("path(topup_movpart), path(mask)", source)
        self.assertEqual(source.count('if [[ -f "$mask" ]]'), 2)
        self.assertEqual(
            source.count("fslmaths $mask -bin ${prefix}__b0_bet_mask.nii.gz -odt char"), 2
        )

    def test_patch_file_reproduces_installed_module(self):
        diff = ROOT / "modules/nf-neuro/preproc/eddy/preproc-eddy.diff"
        with tempfile.TemporaryDirectory() as tmp:
            for name in ("main.nf", "meta.yml", "tests/main.nf.test"):
                target = Path(tmp) / "modules/nf-neuro/preproc/eddy" / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text((ROOT / "modules/nf-neuro/preproc/eddy" / name).read_text())
            subprocess.run(["patch", "-R", "-p0", "-d", tmp, "--quiet", "-i", str(diff)], check=True)
            subprocess.run(["patch", "-p0", "-d", tmp, "--quiet", "-i", str(diff)], check=True)
            for name in ("main.nf", "meta.yml", "tests/main.nf.test"):
                self.assertEqual(
                    (Path(tmp) / "modules/nf-neuro/preproc/eddy" / name).read_text(),
                    (ROOT / "modules/nf-neuro/preproc/eddy" / name).read_text(),
                )


if __name__ == "__main__":
    unittest.main()
