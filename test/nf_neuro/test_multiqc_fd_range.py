import json
import re
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
MODULE = ROOT / "modules/nf-neuro/qc/multiqc/main.nf"


class MultiqcFdRangeTests(unittest.TestCase):
    def range_script(self, single_subject=True):
        source = MODULE.read_text()
        start = source.index("    fd_plot_args=()")
        end = source.index("    multiqc \\", start)
        return source[start:end].replace(
            "$single_subject", "--single-subject-report" if single_subject else ""
        ).replace("\\$", "$")

    def run_range(self, files, single_subject=True):
        script = self.range_script(single_subject)
        script += '\n printf "%s\\n" "${fd_plot_args[@]}"\n'
        with tempfile.TemporaryDirectory() as tmp:
            for index, data in enumerate(files):
                Path(tmp, f"sample{index}__dwi_eddy_restricted_movement_rms.txt").write_text(data)
            return subprocess.run(
                ["bash", "-eu", "-c", script], cwd=tmp, text=True, capture_output=True
            )

    def test_axis_ceiling(self):
        cases = [
            ("0 0\n0.1 0.06275565172\n", 0.075),
            ("0 0.83\n", 1.0),
            ("0 0.000009\n", 0.000011),
            ("0 12.345\n", 15.0),
            ("0 0\n0 0\n", 0.001),
            ("\n0 2.5e-2\n\n", 0.03),
        ]
        for data, expected in cases:
            with self.subTest(data=data):
                result = self.run_range([data])
                self.assertEqual(result.returncode, 0, result.stderr)
                match = re.search(r"ymax: ([^,}]+)", result.stdout)
                self.assertIsNotNone(match)
                self.assertEqual(float(match.group(1)), expected)
                clip = re.search(r"y_clipmax: ([^}]+)", result.stdout)
                self.assertIsNotNone(clip)
                self.assertEqual(float(clip.group(1)), expected)

    def test_uses_relative_column_across_files(self):
        result = self.run_range(["10 0.01\n", "20 0.06275565172\n"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("ymax: 7.5e-02", result.stdout)

    def test_no_fd_or_multi_subject_has_no_override(self):
        for files, single_subject in [([], True), (["0 0.1\n"], False)]:
            with self.subTest(files=files, single_subject=single_subject):
                result = self.run_range(files, single_subject)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), "")

    def test_invalid_or_empty_fd_is_reported(self):
        for data in ["", "\n", "0 nan\n", "0 -0.1\n", "0\n", "0 0.1 extra\n"]:
            with self.subTest(data=data):
                result = self.run_range([data])
                self.assertNotEqual(result.returncode, 0)
                self.assertRegex(result.stderr, "Invalid framewise|No framewise")

    @unittest.skipUnless(shutil.which("multiqc"), "Requires the MultiQC container")
    def test_rendered_axis_keeps_exact_rounded_ceiling(self):
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            (directory / "sample__dwi_eddy_restricted_movement_rms.txt").write_text(
                "0 0\n0.1 0.06275565172\n"
            )
            shutil.copyfile(ROOT / "assets/multiqc_custom.css", directory / "multiqc_custom.css")
            script = self.range_script() + (
                '\n multiqc --force --single-subject-report --config "$1" '
                '--outdir . --filename fd_test "${fd_plot_args[@]}" .\n'
            )
            result = subprocess.run(
                ["bash", "-eu", "-c", script, "bash", str(ROOT / "assets/multiqc_config.yml")],
                cwd=tmp, text=True, capture_output=True
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            data = json.loads((directory / "fd_test_data/multiqc_data.json").read_text())
            plot = data["report_plot_data"]["fd_single_subject_plot"]
            self.assertEqual(plot["pconfig"]["ymax"], 0.075)
            self.assertEqual(plot["pconfig"]["ylab"], "FD (mm)")
            self.assertEqual(plot["datasets"][0]["layout"]["yaxis"]["range"], [0, 0.075])


if __name__ == "__main__":
    unittest.main()
