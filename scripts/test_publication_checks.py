import unittest
from unittest.mock import Mock

from publication_checks import AzureRepos, ready

PIPELINES = {2: "CI", 3: "Drift", 9: "Security"}
SHA = "a" * 40


def build(number, status="completed", result="succeeded"):
    return {"id": number, "status": status, "result": result}


class PublicationChecksTest(unittest.TestCase):
    def setUp(self):
        self.api = Mock()
        self.api.main_head.return_value = SHA
        self.api.direct_build.return_value = None
        self.api.pr_builds.return_value = {}

    def test_same_tree_pr_reuses_all_three_checks(self):
        self.api.pr_builds.return_value = {2: 20, 3: 30, 9: 90}
        self.assertTrue(ready(self.api, SHA, PIPELINES, True))
        self.api.queue.assert_not_called()

    def test_direct_push_queues_missing_checks_only_once_from_push_event(self):
        self.api.direct_build.side_effect = lambda d, sha: build(20) if d == 2 else None
        self.assertFalse(ready(self.api, SHA, PIPELINES, True))
        self.assertEqual([c.args for c in self.api.queue.call_args_list], [(3, SHA), (9, SHA)])
        self.api.queue.reset_mock()
        self.assertFalse(ready(self.api, SHA, PIPELINES, False))
        self.api.queue.assert_not_called()

    def test_newer_main_run_overrides_green_pr(self):
        self.api.pr_builds.return_value = {3: 30, 9: 90}
        for result in ("failed", "partiallySucceeded", "canceled"):
            with self.subTest(result=result):
                self.api.direct_build.side_effect = lambda d, sha: build(21, result=result) if d == 2 else None
                with self.assertRaises(SystemExit):
                    ready(self.api, SHA, PIPELINES, False)
        self.api.direct_build.side_effect = lambda d, sha: build(21, "inProgress", None) if d == 2 else None
        self.assertFalse(ready(self.api, SHA, PIPELINES, False))
        self.api.direct_build.side_effect = lambda d, sha: build(d * 10)
        self.assertTrue(ready(self.api, SHA, PIPELINES, False))

    def test_newer_commit_suppresses_publication(self):
        self.api.main_head.return_value = "b" * 40
        self.assertFalse(ready(self.api, SHA, PIPELINES, True))
        self.api.direct_build.assert_not_called()
        self.api.queue.assert_not_called()

    def test_pr_proof_requires_right_ref_repository_and_git_tree(self):
        api = object.__new__(AzureRepos)
        api.project, api.repo = "project", "repo"
        query = {"results": [{SHA: [{"status": "completed", "targetRefName": "refs/heads/main",
                                     "lastMergeCommit": {"commitId": SHA}, "pullRequestId": 7}]}]}
        policy = {"status": "approved", "configuration": {"settings": {"buildDefinitionId": 2}},
                  "context": {"buildId": 20}}
        run = {**build(20), "repository": {"id": "repo"}, "definition": {"id": 2},
               "sourceBranch": "refs/pull/7/merge", "sourceVersion": "synthetic-merge"}
        for branch, repo, tree, expected in (
            ("refs/pull/7/merge", "repo", "same", {2: 20}), ("refs/pull/7/merge", "repo", "other", {}),
            ("refs/pull/8/merge", "repo", "same", {}), ("refs/pull/7/merge", "different", "same", {}),
        ):
            with self.subTest(branch=branch, repo=repo, tree=tree):
                api.request = Mock(side_effect=[query, {"value": [policy]},
                                                {**run, "sourceBranch": branch, "repository": {"id": repo}}])
                api.tree = Mock(side_effect=["same", tree])
                self.assertEqual(api.pr_builds(SHA, {2}), expected)


if __name__ == "__main__":
    unittest.main()
