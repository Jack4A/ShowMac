#!/usr/bin/env python3
"""Verify the signed GitHub draft on macOS before making it public."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

from developer_id import ROOT, digest, require, verify_pair


def gh(*args):
    return subprocess.check_output(["gh", *args], cwd=ROOT, text=True)


def draft(repo, tag, commit):
    result = json.loads(gh("release", "view", tag, "--repo", repo,
                           "--json", "id,tagName,isDraft,isPrerelease,targetCommitish,assets"))
    require(result["isDraft"] and not result["isPrerelease"] and result["tagName"] == tag
            and result["targetCommitish"] == commit, "Expected an unpublished draft targeting this exact commit")
    return result


def check_assets(folder, assets):
    files = {item.name: item for item in folder.iterdir()}
    require(len(files) == len(assets) == 8 and set(files) == {a["name"] for a in assets},
            "Draft asset inventory mismatch")
    for asset in assets:
        file = files[asset["name"]]
        require(asset["size"] == file.stat().st_size and asset["digest"] == "sha256:" + digest(file),
                f"Draft asset mismatch for {file.name}")


def check_build(folder, repo, commit):
    runs = {json.loads(p.read_text()).get("workflow_run_url") for p in folder.glob("release-manifest*.json")}
    require(len(runs) == 1, "Both builds must come from one CI run")
    match = re.fullmatch("https://github.com/" + re.escape(repo) + r"/actions/runs/(\d+)", runs.pop() or "")
    require(match, "Missing CI run for this repository")
    run = json.loads(gh("api", f"repos/{repo}/actions/runs/{match[1]}"))
    require(run["path"] == ".github/workflows/build-release.yml" and run["head_sha"] == commit
            and run["event"] in ("workflow_dispatch", "push") and run["conclusion"] == "success",
            "This CI run has not passed the release checks")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true", help="Publish the verified draft. Default is verification only.")
    args = parser.parse_args()
    repo = gh("repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner").strip()
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    version = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
    tag = "v" + version
    before = draft(repo, tag, commit)
    with tempfile.TemporaryDirectory() as name:
        folder = Path(name)
        gh("release", "download", tag, "--repo", repo, "--dir", name)
        check_assets(folder, before["assets"])
        verify_pair(folder, version, commit, public=True)
        check_build(folder, repo, commit)
        remote = subprocess.check_output(["git", "ls-remote", "origin", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}"],
                                         cwd=ROOT, text=True).splitlines()
        require(not remote or remote[-1].split()[0] == commit, "Tag points to a different commit")
        current = draft(repo, tag, commit)
        require(current["id"] == before["id"], "Release draft changed during verification")
        check_assets(folder, current["assets"])
        if args.publish:
            print(gh("release", "edit", tag, "--repo", repo, "--draft=false", "--latest"))
        else:
            print(f"{repo} {tag} is verified and still a draft.")


if __name__ == "__main__":
    main()
