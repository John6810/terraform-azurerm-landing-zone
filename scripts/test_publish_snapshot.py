"""Offline checks for Git history separation and repeatable public snapshots."""
import os
from pathlib import Path
import tempfile
import unittest

from publish_snapshot import check_source, git, snapshot, synchronize


class PublicationTest(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.source = self.repo("source", "Internal library")
        self.target = self.repo("target", "Public reading guide")
        for key, value in (("GITHUB_PUBLISH_NAME", "Example"), ("GITHUB_PUBLISH_EMAIL", "author@example.org")):
            if key in os.environ:
                self.addCleanup(os.environ.__setitem__, key, os.environ[key])
            else:
                self.addCleanup(os.environ.pop, key)
            os.environ[key] = value

    def repo(self, name, readme):
        repo = self.root / name
        repo.mkdir()
        git(repo, "init", "--quiet", "-b", "main")
        git(repo, "config", "user.name", "Fixture")
        git(repo, "config", "user.email", "fixture@example.org")
        self.change(repo, "README.md", readme)
        return repo

    def change(self, repo, name, value):
        (repo / name).write_bytes(value.encode())
        git(repo, "add", "--", name)
        git(repo, "commit", "--quiet", "-m", "Fixture change")

    def publish(self):
        with tempfile.TemporaryDirectory() as scratch:
            folder = Path(scratch)
            files = snapshot(self.source, folder, ["internal-only-marker"])
            synchronize(folder, files, self.target)

    def test_public_history_and_content(self):
        starting_public = git(self.target, "rev-parse", "HEAD")
        self.change(self.source, "module.tf", "# sample")
        self.publish()
        self.assertEqual(git(self.target, "rev-parse", "HEAD^"), starting_public)
        self.assertEqual(git(self.target, "log", "-1", "--format=%an/%ae/%cn/%ce").strip(),
                         b"Example/author@example.org/Example/author@example.org")
        self.assertIn("Public reading guide", (self.target / "README.md").read_text())
        self.assertEqual((self.target / "MODULES.md").read_text(), "Internal library")
        published = git(self.target, "rev-parse", "HEAD")
        self.publish()
        self.assertEqual(git(self.target, "rev-parse", "HEAD"), published)
        self.change(self.target, "article.md", "Independent public article")
        git(self.source, "rm", "module.tf")
        git(self.source, "commit", "--quiet", "-m", "Remove module fixture")
        self.publish()
        self.assertTrue((self.target / "article.md").exists())
        self.assertFalse((self.target / "module.tf").exists())
        self.change(self.target, "MODULES.md", "Independent edit")
        with self.assertRaisesRegex(ValueError, "requires reconciliation"):
            self.publish()

    def test_private_marker_and_sensitive_files(self):
        self.change(self.source, "sample.tf", "# INTERNAL-ONLY-MARKER")
        with self.assertRaisesRegex(ValueError, "Content requires publication review"):
            self.publish()
        for path, mode in [("prod.tfvars", "100644"), ("example.tfstate.backup", "100644"),
                           ("module-link", "120000"), ("archive.zip", "100644")]:
            with self.subTest(path=path), self.assertRaises(ValueError):
                check_source(path, mode, [])


if __name__ == "__main__":
    unittest.main()
