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

    def test_pushed_commit_required_and_existing_tag_never_replaced(self):
        commit = "a"*40
        branch = commit + "\trefs/heads/release"
        with patch.object(publication, "git", return_value=branch) as git:
            publication.check_remote("v1.2.3", commit)
            for refs in ("", branch.replace(commit, "b"*40), branch + "\n" + commit + "\trefs/tags/v1.2.3"):
                git.return_value = refs
                with self.assertRaises(ValueError):
                    publication.check_remote("v1.2.3", commit)

    def test_do_not_downgrade_or_recreate_draft(self):
        with patch.object(publication, "gh") as gh:
            gh.return_value = json.dumps([dict(tagName="v1.2.4", isLatest=True)])
            with self.assertRaisesRegex(ValueError, "newer"):
                publication.ensure_draft("org/repo", "v1.2.3", "a"*40, None)
            gh.return_value = json.dumps([dict(tagName="v1.2.3", isLatest=False)])
            publication.ensure_draft("org/repo", "v1.2.3", "a"*40, None)
            self.assertEqual([c.args[:2] for c in gh.call_args_list], [("release", "list")] * 2)

    def test_local_release_never_queries_actions_and_binds_draft_to_local_files(self):
        with tempfile.TemporaryDirectory() as name:
            signed = Path(name)
            for i in range(8):
                (signed / str(i)).write_bytes(b"1")
            assets = [dict(name=file.name, size=1, digest="sha256:" + publication.digest(file))
                      for file in signed.iterdir()]
            commit = "a"*40
            draft = dict(id="draft", tagName="v1.2.3", targetCommitish=commit, isDraft=True,
                         isPrerelease=False, assets=assets)
            calls = []

            def gh(*args):
                calls.append(args[:2])
                if args[:2] == ("repo", "view"):
                    return "Jack4A/ShowMac"
                if args[:2] == ("release", "list"):
                    return "[]"
                if args[:2] == ("release", "view"):
                    return json.dumps(draft)
                if args[:2] == ("release", "create"):
                    self.assertIn("--draft", args)
                    self.assertIn(commit, args)
                    self.assertEqual(set(args[-8:]), set(map(str, signed.iterdir())))
                elif args[:2] == ("release", "download"):
                    for src in signed.iterdir():
                        (Path(args[-1]) / src.name).write_bytes(src.read_bytes())
                else:
                    self.assertEqual(args[:2], ("release", "edit"))
                    self.assertIn("--draft=false", args)
                return ""

            with patch.object(publication, "current_release", return_value=(None, "1.2.3", "1", commit)), \
                    patch.object(publication, "verify_local", return_value=signed) as verify, \
                    patch.object(publication, "check_appearance") as appearance, \
                    patch.object(publication, "check_tree"), patch.object(publication, "check_remote"), \
                    patch.object(publication, "verify_pair") as pair, patch.object(publication, "gh", gh):
                publication.publish_signed(True)
                self.assertEqual(calls[-1], ("release", "edit"))
                self.assertTrue(pair.call_args.kwargs["public"])
                appearance.assert_called_once_with(signed)
                calls.clear()
                publication.publish_signed(False)
                self.assertNotIn(("release", "create"), calls)
                self.assertNotIn(("release", "edit"), calls)
                calls.clear()
                (signed / "7").write_bytes(b"2")
                with self.assertRaisesRegex(ValueError, "asset mismatch"):
                    publication.publish_signed(True)
                self.assertNotIn(("release", "edit"), calls)
                calls.clear()
                verify.side_effect = ValueError("Not notarized")
                with self.assertRaisesRegex(ValueError, "Not notarized"):
                    publication.publish_signed(True)
                self.assertEqual(calls, [])
