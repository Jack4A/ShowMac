#!/usr/bin/env python3
"""Verify the signed GitHub draft on macOS before making it public."""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from developer_id import ROOT, digest, require, verify_pair
from release_local import check_appearance, check_tree, current_release, git, verify_local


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


def check_remote(tag, commit):
    refs = git("ls-remote", "origin", "refs/heads/*", f"refs/tags/{tag}", f"refs/tags/{tag}^{{}}")
    refs = {ref: sha for sha, ref in (line.split() for line in refs.splitlines())}
    require(any(sha == commit for ref, sha in refs.items() if ref.startswith("refs/heads/")),
            "Push the exact release commit to origin before creating the draft")
    require(f"refs/tags/{tag}" not in refs, "A remote release tag already exists, refusing to overwrite it")


def ensure_draft(repo, tag, commit, signed):
    releases = json.loads(gh("release", "list", "--repo", repo, "--limit", "100",
                             "--json", "tagName,isDraft,isLatest"))
    for item in releases:
        if item["isLatest"]:
            require(tuple(map(int, tag[1:].split("."))) > tuple(map(int, item["tagName"].lstrip("v").split("."))),
                    "The release must be newer than the current public version")
    if any(item["tagName"] == tag for item in releases):
        return  # draft() below must still match the commit, status and all eight local assets.
    gh("release", "create", tag, "--repo", repo, "--draft", "--target", commit,
       "--title", f"ShowMac {tag} · Intel + Apple Silicon",
       "--notes-file", str(ROOT / f"docs/releases/{tag}.md"), *map(str, sorted(signed.iterdir())))


def publish_signed(publish):
    work, version, build, commit = current_release()
    signed = verify_local(work, version, build, commit)
    check_appearance(signed)
    check_tree(commit)
    tag = "v" + version
    repo = gh("repo", "view", "--json", "nameWithOwner", "--jq", ".nameWithOwner").strip()
    require(repo == "Jack4A/ShowMac", "Unexpected GitHub repository")
    check_remote(tag, commit)
    if publish:
        ensure_draft(repo, tag, commit, signed)
    before = draft(repo, tag, commit)
    check_assets(signed, before["assets"])
    with tempfile.TemporaryDirectory() as name:
        folder = Path(name)
        gh("release", "download", tag, "--repo", repo, "--dir", name)
        check_assets(folder, before["assets"])
        verify_pair(folder, version, commit, public=True)
        check_remote(tag, commit)
        current = draft(repo, tag, commit)
        require(current["id"] == before["id"], "Release draft changed during verification")
        check_assets(folder, current["assets"])
        check_assets(signed, current["assets"])
        check_tree(commit)
        if publish:
            print(gh("release", "edit", tag, "--repo", repo, "--draft=false", "--latest"))
        else:
            print(f"{repo} {tag} is verified and still a draft.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true",
                        help="Create or resume a draft and publish it after verifying it against the local signed pair.")
    publish_signed(parser.parse_args().publish)
