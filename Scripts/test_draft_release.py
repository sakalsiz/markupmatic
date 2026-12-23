"""Exercise release guards using local files and a simulated GitHub CLI."""

import hashlib
import json
import os
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import DraftRelease as draft


class DraftTests(unittest.TestCase):
    def setUp(self):
        self.version = plistlib.loads(Path("Resources/Info.plist").read_bytes())["CFBundleShortVersionString"]
        self.repo, self.sha = "owner/example", "a" * 40
        self.target = self.repo, self.sha, self.version
        work = TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        env = patch.dict(os.environ, GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="workflow_dispatch",
                         GITHUB_STEP_SUMMARY=str(self.root / "summary"))
        env.start()
        self.addCleanup(env.stop)
        github = patch.object(draft, "gh")
        self.gh = github.start()
        self.addCleanup(github.stop)
        git = patch.object(draft.subprocess, "check_output", return_value=self.sha)
        git.start()
        self.addCleanup(git.stop)

    def test_release_requires_manual_main_and_matching_version(self):
        for changes in ({"GITHUB_REF": "refs/heads/feature"}, {"GITHUB_EVENT_NAME": "pull_request"}):
            with patch.dict(os.environ, changes), self.assertRaises(SystemExit):
                draft.check_target(*self.target)
        with self.assertRaises(SystemExit):
            draft.check_target(self.repo, self.sha, "1.2.3-rc1")
        self.gh.assert_not_called()

    def test_existing_tags_drafts_and_moved_head_are_rejected(self):
        tag = f"v{self.version}"
        for results in (["b" * 40], [self.sha, tag, ""], [self.sha, "", f"refs/tags/{tag}"]):
            self.gh.side_effect = results
            with self.assertRaises(SystemExit):
                draft.check_target(*self.target)
        self.gh.side_effect = [self.sha, f"{tag}-preview", f"refs/tags/{tag}-preview"]
        draft.check_target(*self.target)

    def packages(self):
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(self.root)
        directory = Path(".build/dist") / self.version
        directory.mkdir(parents=True)
        files = [directory / f"MarkupMatic-{self.version}-arm64.{ext}" for ext in ("dmg", "zip")]
        for p in files:
            p.write_bytes(p.name.encode())
        manifest = directory / "SHA256SUMS.txt"
        manifest.write_text("".join(f"{draft.sha256(p)}  {p.name}\n" for p in files))
        return [*files, manifest]

    def test_changed_package_prevents_upload(self):
        self.packages()[0].write_bytes(b"altered")
        with self.assertRaises(SystemExit):
            draft.create_draft(*self.target)
        self.gh.assert_not_called()

    def test_only_an_unpublished_draft_with_matching_assets_and_commit_passes(self):
        files = self.packages()
        assets = [{"name": f.name, "state": "uploaded", "digest": "sha256:" + hashlib.sha256(f.read_bytes()).hexdigest()}
                  for f in files]
        release = dict(draft=True, tag_name=f"v{self.version}", target_commitish=self.sha, assets=assets)
        for change in (dict(draft=False), dict(target_commitish="main"), dict(assets=assets[:-1]),
                       dict(assets=[*assets[:2], dict(assets[2], digest="wrong")])):
            self.gh.side_effect = ["", "123", json.dumps(dict(release, **change))]
            with self.assertRaises(SystemExit):
                draft.create_draft(*self.target)
        self.gh.reset_mock()
        self.gh.side_effect = ["", "123", json.dumps(release)]
        with patch("builtins.print"):
            draft.create_draft(*self.target)
        args = self.gh.call_args_list[0].args
        self.assertIn("--draft", args)
        self.assertEqual(args[args.index("--target") + 1], self.sha)
        self.assertEqual(args[3:6], tuple(map(str, files)))
