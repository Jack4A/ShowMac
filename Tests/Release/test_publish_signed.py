import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import publish_signed as publication


class SignedDraftTests(unittest.TestCase):
    def test_draft_must_match_exact_commit_and_be_unpublished(self):
        expected = {"isDraft": True, "isPrerelease": False, "tagName": "v1.2.3", "targetCommitish": "a"*40}
        with patch.object(publication, "gh") as gh:
            gh.return_value = json.dumps(expected)
            self.assertEqual(publication.draft("org/repo", "v1.2.3", "a"*40), expected)
            for change in [dict(isDraft=False), dict(isPrerelease=True), dict(tagName="v1.2.4"),
                           dict(targetCommitish="main")]:
                gh.return_value = json.dumps({**expected, **change})
                with self.assertRaises(ValueError):
                    publication.draft("org/repo", "v1.2.3", "a"*40)

    def test_checks_all_uploads_against_remote_digests(self):
        with tempfile.TemporaryDirectory() as name:
            folder = Path(name)
            assets = []
            for n in range(8):
                p = folder / str(n)
                p.write_text(str(n))
                assets.append({"name": p.name, "size": 1, "digest": "sha256:" + publication.digest(p)})
            publication.check_assets(folder, assets)
            with self.assertRaises(ValueError):
                publication.check_assets(folder, assets[:-1])
            (folder / "7").write_text("0")
            with self.assertRaises(ValueError):
                publication.check_assets(folder, assets)

    def test_build_must_be_approved_workflow_for_same_commit(self):
        with tempfile.TemporaryDirectory() as name, patch.object(publication, "gh") as gh:
            folder = Path(name)
            url = "https://github.com/org/repo/actions/runs/32"
            for suffix in ["", "-arm64"]:
                (folder / f"release-manifest{suffix}.json").write_text(json.dumps({"workflow_run_url": url}))
            good = {"path": ".github/workflows/build-release.yml", "head_sha": "a"*40,
                    "event": "workflow_dispatch", "conclusion": "success"}
            gh.return_value = json.dumps(good)
            publication.check_build(folder, "org/repo", "a"*40)
            for change in [dict(event="pull_request"), dict(conclusion="failure"), dict(head_sha="b"*40)]:
                gh.return_value = json.dumps({**good, **change})
                with self.assertRaises(ValueError):
                    publication.check_build(folder, "org/repo", "a"*40)
            with self.assertRaises(ValueError):
                publication.check_build(folder, "other/repo", "a"*40)
