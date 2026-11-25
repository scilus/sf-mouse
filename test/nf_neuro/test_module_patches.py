import hashlib
import json
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

from nf_core.components.components_differ import ComponentsDiffer


ROOT = Path(__file__).resolve().parents[2]
UPSTREAM = "https://github.com/nf-neuro/modules.git"
REVISION = "98234c97094e4632b5c910141ae34c779196b2fb"
MODULE_REVISIONS = {"qc/multiqc": "a7ff2bbe8248fbddbe543c1e8ecb981bf2ceee47"}
# Git blob IDs from each module's pinned upstream tree, including unchanged files.
UPSTREAM_BLOBS = {
    "preproc/eddy": {
        "environment.yml": "5009b00436c5cb86d118ec7a41ddc7e0e809a2cd",
        "main.nf": "1c925ed1ceaf45b363d286dec00ca6e7f16723fa",
        "meta.yml": "cee144776665c22298a3a51441341cc3ea2a6155",
        "tests/main.nf.test": "066bae462ab09b1ca311a5d10fc55dbacd8c8d04",
        "tests/main.nf.test.snap": "2b84200510954443ae619731b6a514bb388ce4bd",
        "tests/nextflow.config": "8d0e9a0770dd56b284c76cf4f91fc585e77d3819",
        "tests/tags.yml": "c1b5cb490ca0499cc7739882cefc366eb1ebc1f9",
    },
    "preproc/topup": {
        "environment.yml": "e7bbee35cf7f4a25343da079e6fcaeb6d68bb6bb",
        "main.nf": "01996026bf3b6e2fa51d76c002e1caf6187baed4",
        "meta.yml": "7dfa1973ffd4a6c387a7b35e920816150ae3e8f5",
        "tests/main.nf.test": "f6cc4c07bd0ef97ace16df1d3d19c728583ec161",
        "tests/main.nf.test.snap": "59a43b14749f0604565861b34515ba31e1d2da9a",
        "tests/nextflow.config": "a5e2472983e5573ab199769b0a58dfe9e2014302",
        "tests/tags.yml": "1df37d5ddc81c38babe7edea0d1416d1328bf1e8",
    },
    "qc/multiqc": {
        "main.nf": "ff2335daaa57d09e818b9679ae160afe06806761",
        "meta.yml": "0b1086fcaaa80ba662b345fbcd0598650d0c2e95",
    },
}


def git_blob_id(data):
    header = f"blob {len(data)}\0".encode("ascii")
    return hashlib.sha1(header + data, usedforsecurity=False).hexdigest()


class ModulePatchTests(unittest.TestCase):
    def restore_upstream(self, tmp, relative, hashes, diff):
        installed = ROOT / relative
        scratch = Path(tmp) / relative
        for name in hashes:
            target = scratch / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(installed / name, target)

        command = [
            "patch",
            "--batch",
            "--fuzz=0",
            "-p0",
            "-d",
            tmp,
            "--quiet",
            "-i",
            str(diff),
        ]
        subprocess.run(command + ["--reverse"], check=True)
        for name, expected in hashes.items():
            self.assertEqual(
                git_blob_id((scratch / name).read_bytes()),
                expected,
                f"{relative}/{name}",
            )
        return scratch, command

    def test_patches_match_pinned_upstream(self):
        manifest = json.loads((ROOT / "modules.json").read_text())
        modules = manifest["repos"][UPSTREAM]["modules"]["nf-neuro"]
        for module, hashes in UPSTREAM_BLOBS.items():
            with self.subTest(module=module), tempfile.TemporaryDirectory() as tmp:
                info = modules[module]
                self.assertEqual(
                    info["git_sha"], MODULE_REVISIONS.get(module, REVISION)
                )
                relative = Path("modules/nf-neuro") / module
                installed = ROOT / relative
                diff = ROOT / info["patch"]
                scratch, command = self.restore_upstream(tmp, relative, hashes, diff)
                subprocess.run(command + ["--forward"], check=True)
                for name in hashes:
                    self.assertEqual(
                        (scratch / name).read_bytes(),
                        (installed / name).read_bytes(),
                        f"{module}/{name}",
                    )

    def test_patches_apply_with_nf_core(self):
        manifest = json.loads((ROOT / "modules.json").read_text())
        modules = manifest["repos"][UPSTREAM]["modules"]["nf-neuro"]
        for module, hashes in UPSTREAM_BLOBS.items():
            info = modules[module]
            self.assertEqual(info["git_sha"], MODULE_REVISIONS.get(module, REVISION))
            relative = Path("modules/nf-neuro") / module
            installed = ROOT / relative
            diff = ROOT / info["patch"]
            with tempfile.TemporaryDirectory() as tmp:
                scratch, _ = self.restore_upstream(tmp, relative, hashes, diff)
                for reverse, source, expected in (
                    (False, scratch, installed),
                    (True, installed, scratch),
                ):
                    with self.subTest(module=module, reverse=reverse):
                        files = ComponentsDiffer.try_apply_patch(
                            "modules", module, "nf-neuro", diff, source, reverse=reverse
                        )
                        self.assertFalse(
                            set(files) - set(hashes),
                            f"Unexpected patched files for {module}",
                        )
                        for name in hashes:
                            actual = (
                                "".join(files[name]).encode("utf-8")
                                if name in files
                                else (source / name).read_bytes()
                            )
                            self.assertEqual(
                                actual,
                                (expected / name).read_bytes(),
                                f"{module}/{name}",
                            )

                with self.subTest(module=module, upstream_change=True):
                    main = scratch / "main.nf"
                    upstream_change = b"// Unrelated upstream change\n"
                    main.write_bytes(upstream_change + main.read_bytes())
                    files = ComponentsDiffer.try_apply_patch(
                        "modules", module, "nf-neuro", diff, scratch
                    )
                    self.assertIn("main.nf", files)
                    self.assertEqual(
                        "".join(files["main.nf"]).encode("utf-8"),
                        upstream_change + (installed / "main.nf").read_bytes(),
                    )


if __name__ == "__main__":
    unittest.main()
