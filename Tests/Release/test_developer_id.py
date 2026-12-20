import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import developer_id as signing


class DeveloperIDTests(unittest.TestCase):
    def test_only_developer_id_with_expected_team_timestamp_and_runtime(self):
        good = ("Authority=Developer ID Application: Test (" + signing.TEAM + ")\n"
                "TeamIdentifier=" + signing.TEAM + "\nTimestamp=Dec 20, 2026\n"
                "CodeDirectory v=20500 size=42424 flags=0x10000(runtime)\n")
        signing.check_signature(good)
        for before, after in [("Developer ID Application", "Apple Distribution"),
                              ("Developer ID Application", "Apple Development"),
                              (signing.TEAM, "OTHER12345"),
                              ("Timestamp=", "Signed Time="), ("runtime", "adhoc")]:
            with self.subTest(before=before), self.assertRaises(ValueError):
                signing.check_signature(good.replace(before, after))

    def test_manifest_requires_complete_evidence(self):
        good = dict(signing="developer-id", team_id=signing.TEAM, notarized=True, checks=signing.CHECKS)
        self.assertEqual(signing.check_manifest(good), "developer-id")
        for update in [dict(signing="ad-hoc"), dict(team_id="OTHER12345"), dict(notarized=False),
                       dict(checks=signing.CHECKS[:-1]), dict(notarized="true")]:
            with self.subTest(update=update), self.assertRaises(ValueError):
                signing.check_manifest({**good, **update})

    def test_inside_out_signing_order(self):
        with tempfile.TemporaryDirectory() as folder:
            app = Path(folder) / signing.APP
            widget = app / signing.PLUG_IN
            for bundle in (widget, app):
                library = bundle / "Contents/Frameworks/libswift_Concurrency.dylib"
                library.parent.mkdir(parents=True)
                library.touch()
            order = list(signing.components(app))
            self.assertEqual(order[-1], app)
            self.assertEqual(order[1], widget)
            self.assertEqual(len(order), 6)

    def test_xcode_submits_only_to_developer_id_once_per_architecture(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(signing, "validate_identity"), \
                patch.object(signing, "run") as run:
            root = Path(folder)
            for _ in range(2):
                signing.submit(root / "arm64.xcarchive", "arm64", {})
            run.assert_called_once()
            options = plistlib.loads((root / "developer-id.plist").read_bytes())
            self.assertEqual(options, dict(method="developer-id", teamID=signing.TEAM,
                                           destination="upload", signingStyle="automatic"))

    def test_failed_submission_can_be_retried(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(signing, "validate_identity"), \
                patch.object(signing, "run", side_effect=RuntimeError):
            root = Path(folder)
            with self.assertRaises(RuntimeError):
                signing.submit(root / "arm64.xcarchive", "arm64", {})
            self.assertFalse((root / "submitted-arm64").exists())

    def test_install_notes_for_signed_pair(self):
        for suffix in signing.ARCHES.values():
            content = (ROOT / "docs" / ("INSTALL" + suffix + ".txt")).read_text()
            notes = signing.signed_instructions(content)
            self.assertIn("Developer ID", notes)
            self.assertIn("Apple 公证", notes)
            self.assertNotIn("ad-hoc", notes)
            self.assertNotIn("not notarized", notes)
