#!/usr/bin/env python3
"""Build, sign and verify the desktop release on the maintainer's Mac."""
import argparse
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile

from developer_id import (APP, ARCHES, ROOT, TEAM, digest, finish_pair, require, run,
                          signed_instructions, signed_manifest, submit, verify_pair)
from macos_compatibility import EXECUTABLES

SDK = "26.5"


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def check_tree(commit):
    require(os.environ.get("GITHUB_ACTIONS") != "true" and platform.system() == "Darwin",
            "Run the desktop release locally on macOS")
    require(git("rev-parse", "HEAD") == commit and not git("status", "--porcelain"),
            "A clean working tree at the checked release commit is required")


def current_release():
    commit = git("rev-parse", "HEAD")
    check_tree(commit)
    info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
    version, build = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version) and build.isdigit(), "Invalid release version or build")
    notes = ROOT / f"docs/releases/v{version}.md"
    require(notes.is_file() and notes.read_text().strip(), f"Missing release notes: {notes}")
    for suffix in ARCHES.values():
        header = (ROOT / f"docs/INSTALL{suffix}.txt").read_text().splitlines()
        require(len(header) >= 2 and header[0].startswith(f"showmac {version} ")
                and re.search(rf"\bbuild {build}\b", header[1]), "Update both installation guides")
    return ROOT / "build/local-releases" / f"v{version}-{commit}", version, build, commit


def build_environment():
    env = os.environ.copy()
    for key in ("THERMALSCOPE_ARCH", "THERMALSCOPE_APP_GROUP",
                "THERMALSCOPE_SIGN_IDENTITY", "SHOWMAC_ENGINE_CACHE"):
        env.pop(key, None)
    if "THERMALSCOPE_SDK" in env:
        candidates = [Path(env["THERMALSCOPE_SDK"])]
    else:
        candidates = [Path(subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"],
                                                   text=True).strip()),
                      Path(f"/Library/Developer/CommandLineTools/SDKs/MacOSX{SDK}.sdk")]
    for sdk in candidates:
        settings = sdk / "SDKSettings.json"
        if settings.is_file() and json.loads(settings.read_text())["Version"] == SDK:
            env["THERMALSCOPE_SDK"] = env["SDKROOT"] = str(sdk.resolve())
            env["THERMALSCOPE_BUILD_DIR"] = str(swift_build_dir(platform.machine()))
            return env
    raise ValueError(f"Set THERMALSCOPE_SDK to the macOS {SDK} SDK for the macOS 11 deployment target")


def swift_build_dir(arch):
    # SwiftPM can otherwise reuse an executable linked with a different SDKROOT.
    return ROOT / ".build" / f"distribution-{SDK}" / arch


def prepare(work, version, commit):
    if work.exists():
        return
    env = build_environment()
    work.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work.parent) as name:
        stage = Path(name) / "release"
        pair = stage / "pair"
        pair.mkdir(parents=True)
        run("bash", "scripts/check-usage-engine.sh", env=env)
        run("bash", "scripts/check.sh", env=env)
        for script in ("app.js", "stats.js"):
            run("node", "--check", "website/" + script)
        run("node", "--test", *sorted((ROOT / "website/tests").glob("*.test.mjs")))
        run("python3", "-m", "unittest", "discover", "-s", "website/tests", "-p", "*_test.py")
        for arch, suffix in ARCHES.items():
            out = Path(name) / arch
            run("bash", "scripts/package-release.sh", out,
                env=dict(env, THERMALSCOPE_ARCH=arch, THERMALSCOPE_BUILD_DIR=str(swift_build_dir(arch))))
            for filename in (f"showmac-{version}-macOS-{arch}.zip", f"release-manifest{suffix}.json",
                             f"INSTALL{suffix}.txt", f"SHA256SUMS{suffix}.txt"):
                shutil.copyfile(out / filename, pair / filename)
        run("python3", "scripts/developer_id.py", "prepare", pair, stage / "signing", "--commit", commit)
        check_tree(commit)
        stage.rename(work)


def local_inputs(work, version, build, commit):
    pair = work / "pair"
    verify_pair(pair, version, commit)
    inputs = json.loads((work / "signing/inputs.json").read_text())
    require(set(inputs) == set(ARCHES), "Expected two prepared Xcode archives")
    for arch, suffix in ARCHES.items():
        record = json.loads((pair / f"release-manifest{suffix}.json").read_text())
        require(record == inputs[arch] and record["build_environment"] == "local"
                and record["workflow_run_url"] is None and record["build_sdk"] == SDK
                and record["build"] == build and record["signing"] == "ad-hoc"
                and record["product"] == "showmac", f"Unexpected local build for {arch}")
        install = f"INSTALL{suffix}.txt"
        require((pair / install).read_bytes() == (ROOT / "docs" / install).read_bytes(),
                f"Installation guide changed: {install}")
    return inputs


def products(archive):
    root = archive / "Products"
    return {path.relative_to(root): digest(path) for path in root.rglob("*") if path.is_file()}


def organizer_archive(original, library):
    # Organizer imports an archive into ~/Library and records the submission on that copy.
    original_info = plistlib.loads((original / "Info.plist").read_bytes())
    candidates = [original, *library.glob(f"*/{original.stem}*.xcarchive")]
    for archive in candidates:
        if not (archive / "Info.plist").is_file():
            continue
        info = plistlib.loads((archive / "Info.plist").read_bytes())
        if (info.get("CreationDate") != original_info["CreationDate"]
                or info.get("ApplicationProperties") != original_info["ApplicationProperties"]
                or not info.get("Distributions")):
            continue
        dist = info["Distributions"][-1]
        if (dist.get("teamID") != TEAM or dist.get("uploadDestination") != "Developer ID"
                or str(dist.get("uploadedBuildNumber")) != original_info["ApplicationProperties"]["CFBundleVersion"]
                or any(dist.get(event, {}).get("state") != "success" or dist[event].get("errors")
                       for event in ("uploadEvent", "processingCompletedEvent"))):
            continue
        contents = products(original)
        if contents and products(archive) == contents:
            return archive
    return None


def sign(work, version, commit, inputs):
    signing = work / "signing"
    if (signing / "signed").exists():
        verify_pair(signing / "signed", version, commit, public=True)
        return
    archives = {}
    pending = []
    for arch, manifest in inputs.items():
        archive = signing / f"{arch}.xcarchive"
        organizer = signing / "use-organizer"
        if not organizer.exists() or (signing / f"submitted-{arch}").exists():
            try:
                submit(archive, arch, manifest)
                archives[arch] = archive
                continue
            except subprocess.CalledProcessError as error:
                if "exportArchive No Accounts" not in (error.stdout or ""):
                    raise
                organizer.touch()
        approved = organizer_archive(archive, Path.home() / "Library/Developer/Xcode/Archives")
        if approved is None:
            pending.append(archive)
        else:
            archives[arch] = approved
    if pending:
        marker = signing / "opened-organizer"
        if not marker.exists():
            run("open", "-a", "Xcode", *pending)
            marker.touch()
        raise SystemExit("In Xcode Organizer, use Distribute App → Direct Distribution → Developer ID "
                         f"({TEAM}) for each unsubmitted archive. Resume after Apple approval. Pending: "
                         + ", ".join(map(str, pending)))
    check_tree(commit)
    finish_pair(work / "pair", signing, inputs, version, commit, archives)


def check_payload(source, signed):
    # Xcode changes code signatures and adds a ticket, but retains the linker
    # UUIDs and all application resources. Reject a different build of the same version.
    def files(package):
        return {name for name in package.namelist() if name.startswith(APP + "/")
                and not name.endswith("/") and "/_CodeSignature/" not in name
                and name != APP + "/Contents/CodeResources"}

    def uuids(binary):
        path = Path(directory) / "binary"
        path.write_bytes(binary)
        output = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", path], text=True)
        return re.findall(r"^UUID: (\S+ \(\S+\))", output, re.MULTILINE)

    with tempfile.TemporaryDirectory() as directory, zipfile.ZipFile(source) as raw, zipfile.ZipFile(signed) as final:
        require(files(raw) == files(final), "Application files changed during signing")
        for name in files(raw):
            before, after = raw.read(name), final.read(name)
            if before == after:
                continue
            relative = name[len(APP) + 1:]
            require(relative in EXECUTABLES or ("/Frameworks/" in relative and name.endswith(".dylib")),
                    f"Resource changed during signing: {name}")
            expected = uuids(before)
            require(expected and uuids(after) == expected, f"Binary build UUID mismatch: {name}")


def verify_local(work, version, build, commit):
    inputs = local_inputs(work, version, build, commit)
    folder = work / "signing/signed"
    verify_pair(folder, version, commit, public=True)
    for arch, suffix in ARCHES.items():
        manifest = inputs[arch]
        signed = json.loads((folder / f"release-manifest{suffix}.json").read_text())
        require(signed == signed_manifest(manifest, folder / manifest["archive"]),
                f"Signed {arch} manifest differs from the prepared local build")
        check_payload(work / "pair" / manifest["archive"], folder / manifest["archive"])
        install = f"INSTALL{suffix}.txt"
        require((folder / install).read_text() == signed_instructions((work / "pair" / install).read_text()),
                f"Signed installation guide mismatch: {install}")
    return folder


def check_appearance(folder):
    # Exercise both signed downloads on this Mac, including Intel under Rosetta.
    with tempfile.TemporaryDirectory(dir=folder.parent) as temporary:
        root = Path(temporary)
        for arch, suffix in ARCHES.items():
            manifest = json.loads((folder / f"release-manifest{suffix}.json").read_text())
            run("ditto", "-x", "-k", folder / manifest["archive"], root / arch)
            output = root / "renders" / arch
            output.mkdir(parents=True)
            run(root / arch / APP / "Contents/MacOS/ThermalScope", "--appearance-ui-check", "--ui-check",
                env=dict(os.environ, THERMALSCOPE_COMPATIBILITY_OUTPUT=str(output)))
        run("python3", ROOT / "scripts/compare-ui-appearance.py", root / "renders", "--architectures")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("step", choices=("prepare", "sign", "verify"))
    args = parser.parse_args()
    os.chdir(ROOT)
    work, version, build, commit = current_release()
    if args.step != "verify":
        prepare(work, version, commit)
        inputs = local_inputs(work, version, build, commit)
        if args.step == "prepare":
            print(f"Prepared both local archives in {work / 'signing'}. Nothing submitted.")
            return
        sign(work, version, commit, inputs)
        return
    signed = verify_local(work, version, build, commit)
    check_appearance(signed)
    check_tree(commit)
    print(f"Both local downloads verified at {signed}")


if __name__ == "__main__":
    main()
