#!/usr/bin/env python3
"""Prepare checked ShowMac builds for local Xcode signing and notarization."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TEAM = "35PQA6NV57"
APP_ID = "local.jack.ThermalScope"
APP = "showmac.app"
PLUG_IN = "Contents/PlugIns/ThermalScopeWidget.appex"
ARCHES = {"arm64": "-arm64", "x86_64": ""}
CHECKS = ["developer_id_application", "secure_timestamp", "hardened_runtime", "stapled_ticket", "gatekeeper"]


def run(*args, **options):
    return subprocess.run(args, check=True, **options)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_pair(folder, version, commit, public=False):
    flags = ["--require-developer-id"] if public else []
    run("python3", ROOT / "scripts/verify-release-assets.py", folder, "--version", version, "--commit", commit, *flags)


def components(app):
    # Nested libraries and helper executables must be sealed before their containers.
    for bundle in (app / PLUG_IN, app):
        yield from sorted((bundle / "Contents/Frameworks").glob("*.dylib"))
        if bundle == app:
            yield app / "Contents/Helpers/ThermalScopeHelper"
            yield app / "Contents/Helpers/ShowMacUsageEngine"
        yield bundle


def info(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())


def validate_identity(app, arch, manifest):
    for bundle, suffix in ((app, ""), (app / PLUG_IN, ".Widget")):
        meta = info(bundle)
        require(meta["CFBundleIdentifier"] == APP_ID + suffix, "Unexpected desktop bundle identifier")
        require(meta["CFBundleVersion"] == manifest["build"] and
                meta["CFBundleShortVersionString"] == manifest["version"], "Unexpected app version")
    run("python3", ROOT / "scripts/macos_compatibility.py", app, "--arch", arch)
    run("codesign", "--verify", "--deep", "--strict", app)


def prepare(source, archive, arch, manifest):
    require(manifest["product"] == "showmac" and manifest["signing"] == "ad-hoc"
            and manifest["notarized"] is False, "Expected the checked, ad-hoc desktop build")
    relative = "Applications/" + APP
    app = archive / "Products" / relative
    app.parent.mkdir(parents=True)
    run("ditto", "-x", "-k", source / manifest["archive"], app.parent)
    validate_identity(app, arch, manifest)
    for path in components(app):
        run("codesign", "--force", "--sign", "-", "--options", "runtime",
            "--preserve-metadata=identifier,entitlements", path)
    run("codesign", "--verify", "--deep", "--strict", app)
    meta = info(app)
    props = {key: meta[key] for key in ("CFBundleIdentifier", "CFBundleVersion", "CFBundleShortVersionString")}
    props.update(ApplicationPath=relative, Architectures=[arch], SigningIdentity="Sign to Run Locally", Team=TEAM)
    label = "Apple Silicon" if arch == "arm64" else "Intel"
    data = dict(ArchiveVersion=2, ApplicationProperties=props, Name=f"ShowMac {label} {manifest['build']}", SchemeName="ShowMac",
                CreationDate=datetime.now(timezone.utc).replace(tzinfo=None))
    (archive / "Info.plist").write_bytes(plistlib.dumps(data))


def submit(archive, arch, manifest):
    app = archive / "Products/Applications" / APP
    validate_identity(app, arch, manifest)
    marker = archive.parent / ("submitted-" + arch)
    if marker.exists():
        print(f"{arch} was already submitted. Skipping duplicate upload.")
        return
    options = archive.parent / "developer-id.plist"
    options.write_bytes(plistlib.dumps(dict(method="developer-id", teamID=TEAM,
                                            destination="upload", signingStyle="automatic")))
    try:
        run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportOptionsPlist", options,
            "-exportPath", archive.parent / ("upload-" + arch), "-allowProvisioningUpdates",
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    except subprocess.CalledProcessError as error:
        print(error.stdout)
        raise
    marker.touch()


def check_signature(text):
    require("Authority=Developer ID Application:" in text and
            ("TeamIdentifier=" + TEAM) in text.splitlines(), "Expected ShowMac's Developer ID Application team")
    require(re.search(r"^Timestamp=.+", text, re.M) and re.search(r"^CodeDirectory .*\bruntime\b", text, re.M),
            "Secure timestamp or hardened runtime missing")


def verify_distribution(app, arch, manifest):
    validate_identity(app, arch, manifest)
    for path in components(app):
        result = subprocess.run(["codesign", "-dv", "--verbose=4", path], check=True,
                                capture_output=True, text=True)
        check_signature(result.stderr)
    run("xcrun", "stapler", "validate", app)
    run("spctl", "--assess", "--type", "execute", "--verbose=2", app)


def check_manifest(data):
    mode = data.get("signing", "ad-hoc")
    if mode == "ad-hoc":
        require(data.get("notarized", False) is False, "Ad-hoc builds cannot claim notarization")
    else:
        require(mode == "developer-id" and data.get("notarized") is True and data.get("team_id") == TEAM
                and set(CHECKS).issubset(data.get("checks", [])), "Missing Developer ID or notarization evidence")
    return mode


def signed_instructions(instructions):
    instructions = instructions.replace("ad-hoc signed · not notarized", "Developer ID · Apple notarized")
    instructions = re.sub(r"^当前为 ad-hoc 签名.*$", "已使用 Developer ID 签名并通过 Apple 公证。首次打开时，macOS 可能要求确认。", instructions, flags=re.M)
    instructions = re.sub(r"^(The package is ad-hoc|This is an ad-hoc).*$",
                          "Signed with Developer ID and notarized by Apple. macOS may ask for confirmation on first launch.",
                          instructions, flags=re.M)
    require(not re.search("ad-hoc|not notarized|未经公证", instructions, re.I), "Review installation notes")
    return instructions


def verify_signed_package(package, arch, manifest):
    with tempfile.TemporaryDirectory() as name:
        restored = Path(name)
        run("ditto", "-x", "-k", package, restored)
        verify_distribution(restored / APP, arch, manifest)


def signed_manifest(manifest, package):
    return dict(manifest, signing="developer-id", team_id=TEAM, notarized=True, archive_sha256=digest(package),
                checks=manifest["checks"] + CHECKS)


def finish(source, archive, arch, manifest, output):
    suffix = ARCHES[arch]
    with tempfile.TemporaryDirectory(dir=output.parent) as name:
        export = Path(name) / "export"
        run("xcodebuild", "-exportNotarizedApp", "-archivePath", archive, "-exportPath", export)
        app = export / APP
        if not app.exists():
            files = list(export.glob("*.zip"))
            require(len(files) == 1, "No notarized app returned by Xcode")
            run("ditto", "-x", "-k", files[0], export)
        package = output / manifest["archive"]
        run("ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", app, package)
    manifest = signed_manifest(manifest, package)
    notes = output / ("INSTALL" + suffix + ".txt")
    notes.write_text(signed_instructions((source / notes.name).read_text()))
    record = output / ("release-manifest" + suffix + ".json")
    record.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    (output / ("SHA256SUMS" + suffix + ".txt")).write_text(
        "".join(f"{digest(path)}  {path.name}\n" for path in (package, notes, record)))


def finish_pair(source, work, records, version, commit, archives):
    destination = work / "signed"
    require(not destination.exists(), "Refusing to replace a previously verified pair")
    with tempfile.TemporaryDirectory(dir=work) as staging:
        folder = Path(staging) / "pair"
        folder.mkdir()
        for arch, manifest in records.items():
            finish(source, archives[arch], arch, manifest, folder)
        verify_pair(folder, version, commit, public=True)
        folder.rename(destination)
    print(f"Verified both Developer ID packages at {destination}. No public release was changed.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=("prepare", "submit", "finish"))
    parser.add_argument("source", type=Path, help="Directory with the eight original checked release artifacts")
    parser.add_argument("workspace", type=Path, help="Separate local directory for archives and signed output")
    parser.add_argument("--commit", required=True, help="Full checked source commit SHA")
    parser.add_argument("--arch", choices=ARCHES, help="Submit just one architecture, e.g. after a partial upload")
    args = parser.parse_args()
    if args.arch and args.step != "submit":
        parser.error("--arch is only valid for submit")
    source, work = args.source.resolve(), args.workspace.resolve()
    version = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
    verify_pair(source, version, args.commit)
    records = {arch: json.loads((source / ("release-manifest" + suffix + ".json")).read_text())
               for arch, suffix in ARCHES.items()}
    if args.step == "prepare":
        work.mkdir(parents=True, exist_ok=False)
        for arch, manifest in records.items():
            prepare(source, work / (arch + ".xcarchive"), arch, manifest)
        (work / "inputs.json").write_text(json.dumps(records))
        print("Prepared both archives locally. Nothing submitted to Apple.")
        return
    require(json.loads((work / "inputs.json").read_text()) == records, "Release inputs changed since preparation")
    if args.step == "submit":
        for arch, manifest in records.items():
            if args.arch is None or args.arch == arch:
                submit(work / (arch + ".xcarchive"), arch, manifest)
        return
    finish_pair(source, work, records, version, args.commit,
                {arch: work / (arch + ".xcarchive") for arch in records})


if __name__ == "__main__":
    main()
