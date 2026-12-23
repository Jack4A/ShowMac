import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import release_local as local


class LocalReleaseTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.work = Path(temporary.name)
        self.pair = self.work / "pair"
        self.signing = self.work / "signing"
        self.signed = self.signing / "signed"
        self.pair.mkdir()
        self.signing.mkdir()
        self.inputs = {}
        for arch, suffix in local.ARCHES.items():
            record = dict(architecture=arch, product="showmac", build="303", build_environment="local",
                          build_sdk=local.SDK, signing="ad-hoc", workflow_run_url=None,
                          archive=arch + ".zip", checks=[])
            self.inputs[arch] = record
            guide = f"INSTALL{suffix}.txt"
            (self.pair / guide).write_bytes((ROOT / "docs" / guide).read_bytes())
        self.write_inputs()

    def write_inputs(self):
        for arch, suffix in local.ARCHES.items():
            (self.pair / f"release-manifest{suffix}.json").write_text(json.dumps(self.inputs[arch]))
        (self.signing / "inputs.json").write_text(json.dumps(self.inputs))

    def test_compiler_and_linker_use_same_sdk_and_isolated_build_paths(self):
        sdk = self.work / "MacOSX26.5.sdk"
        sdk.mkdir()
        settings = sdk / "SDKSettings.json"
        settings.write_text(json.dumps({"Version": "26.5"}))
        with patch.dict(os.environ, THERMALSCOPE_SDK=str(sdk), SDKROOT="/old/sdk", SHOWMAC_ENGINE_CACHE="old"):
            env = local.build_environment()
            self.assertEqual(env["SDKROOT"], str(sdk.resolve()))
            self.assertEqual(env["SDKROOT"], env["THERMALSCOPE_SDK"])
            self.assertNotIn("SHOWMAC_ENGINE_CACHE", env)
            self.assertNotEqual(local.swift_build_dir("arm64"), local.swift_build_dir("x86_64"))
            settings.write_text(json.dumps({"Version": "27.2"}))
            with self.assertRaisesRegex(ValueError, "26.5"):
                local.build_environment()

    def test_only_matching_local_evidence_can_reach_signing(self):
        with patch.object(local, "verify_pair") as verify:
            args = self.work, "1.2.3", "303", "a"*40
            self.assertEqual(local.local_inputs(*args), self.inputs)
            verify.assert_called_once_with(self.pair, args[1], args[3])
            for change in (dict(build="304"), dict(build_environment="github_actions"),
                           dict(workflow_run_url="https://example.com/123"), dict(build_sdk="27.2"),
                           dict(product="unknown"), dict(signing="developer-id")):
                old = self.inputs["arm64"]
                self.inputs["arm64"] = {**old, **change}
                self.write_inputs()
                with self.subTest(change=change), self.assertRaises(ValueError):
                    local.local_inputs(*args)
                self.inputs["arm64"] = old
            self.write_inputs()
            (self.signing / "inputs.json").write_text("{}")
            with self.assertRaises(ValueError):
                local.local_inputs(*args)

    def test_signed_pair_requires_full_verification_and_matching_inputs(self):
        self.signed.mkdir()
        for arch, suffix in local.ARCHES.items():
            record = self.inputs[arch]
            package = self.signed / record["archive"]
            with zipfile.ZipFile(package, "w") as zipped:
                zipped.writestr("showmac.app/Contents/Info.plist", b"unchanged")
            (self.pair / package.name).write_bytes(package.read_bytes())
            manifest = local.signed_manifest(record, package)
            (self.signed / f"release-manifest{suffix}.json").write_text(json.dumps(manifest))
            guide = f"INSTALL{suffix}.txt"
            (self.signed / guide).write_text(local.signed_instructions((self.pair / guide).read_text()))
        with patch.object(local, "verify_pair") as verify:
            args = self.work, "1.2.3", "303", "a"*40
            self.assertEqual(local.verify_local(*args), self.signed)
            verify.assert_called_with(self.signed, args[1], args[3], public=True)
            (self.signed / "arm64.zip").write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "manifest differs"):
                local.verify_local(*args)

    def test_resigning_can_only_change_signatures_and_ticket_for_same_build(self):
        raw = self.work / "raw.zip"
        final = self.work / "final.zip"
        for path in (raw, final):
            with zipfile.ZipFile(path, "w") as zipped:
                zipped.writestr("showmac.app/Contents/MacOS/ThermalScope", path.name)
                zipped.writestr("showmac.app/Contents/_CodeSignature/CodeResources", path.name)
                if path == final:
                    zipped.writestr("showmac.app/Contents/CodeResources", "ticket")
        with patch.object(local.subprocess, "check_output", return_value="UUID: AAA (arm64) binary") as output:
            local.check_payload(raw, final)
            output.side_effect = ["UUID: AAA (arm64) binary", "UUID: BBB (arm64) binary"]
            with self.assertRaisesRegex(ValueError, "UUID mismatch"):
                local.check_payload(raw, final)
        with zipfile.ZipFile(final, "a") as zipped:
            zipped.writestr("showmac.app/Contents/Resources/extra", b"changed")
        with self.assertRaisesRegex(ValueError, "files changed"):
            local.check_payload(raw, final)

    def test_command_line_account_failure_resumes_with_organizer_without_reupload(self):
        args = self.work, "1.2.3", "a"*40, self.inputs
        error = subprocess.CalledProcessError(70, "xcodebuild", output="error: exportArchive No Accounts")
        with patch.object(local, "submit", side_effect=error) as submit, \
                patch.object(local, "organizer_archive", return_value=None) as imported, \
                patch.object(local, "run") as run, patch.object(local, "finish_pair") as finish, \
                patch.object(local, "check_tree"):
            for _ in range(2):
                with self.assertRaisesRegex(SystemExit, "Organizer"):
                    local.sign(*args)
            finish.assert_not_called()
            run.assert_called_once()
            self.assertEqual(run.call_args.args[:3], ("open", "-a", "Xcode"))
            imported.side_effect = [Path("approved-arm"), Path("approved-intel")]
            local.sign(*args)
            submit.assert_called_once()
            self.assertEqual(finish.call_args.args[-1], dict(arm64=Path("approved-arm"), x86_64=Path("approved-intel")))

    def test_other_xcode_errors_abort(self):
        with patch.object(local, "submit", side_effect=subprocess.CalledProcessError(1, "xcodebuild")), \
                patch.object(local, "finish_pair") as finish, self.assertRaises(subprocess.CalledProcessError):
            local.sign(self.work, "1.2.3", "a"*40, self.inputs)
        finish.assert_not_called()
        self.assertFalse((self.signing / "use-organizer").exists())

    def test_organizer_copy_requires_same_app_team_and_successful_apple_processing(self):
        original = self.signing / "arm64.xcarchive"
        library = self.work / "Archives"
        copy = library / "date/arm64.xcarchive"
        base = dict(CreationDate="today", ApplicationProperties=dict(CFBundleVersion="303"))
        dist = dict(uploadEvent=dict(state="success"), processingCompletedEvent=dict(state="success"),
                    teamID=local.TEAM, uploadDestination="Developer ID", uploadedBuildNumber="303")
        for archive in (original, copy):
            (archive / "Products").mkdir(parents=True)
            (archive / "Products/app").write_bytes(b"app")
            (archive / "Info.plist").write_bytes(plistlib.dumps(base))

        def check(distribution):
            (copy / "Info.plist").write_bytes(plistlib.dumps(dict(base, Distributions=[distribution])))
            return local.organizer_archive(original, library)

        self.assertEqual(check(dist), copy)
        for change in (dict(teamID="wrong"), dict(uploadDestination="TestFlight"), dict(uploadedBuildNumber="304"),
                       dict(processingCompletedEvent=dict(state="pending")), dict(uploadEvent=dict(state="failed"))):
            self.assertIsNone(check({**dist, **change}))
        (copy / "Products/app").write_bytes(b"other")
        self.assertIsNone(check(dist))

    def test_github_runner_and_uncommitted_changes_block_distribution(self):
        with patch.dict(os.environ, GITHUB_ACTIONS="true"), self.assertRaises(ValueError):
            local.check_tree("a"*40)
        with patch.dict(os.environ, GITHUB_ACTIONS="false"), patch.object(local.platform, "system", return_value="Darwin"), \
                patch.object(local, "git", side_effect=["a"*40, " M Resources/Info.plist"]), self.assertRaises(ValueError):
            local.check_tree("a"*40)
