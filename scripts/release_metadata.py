#!/usr/bin/env python3
"""Validate a global release ref and select a reachable prior stable SemVer tag."""
import os
import re
import subprocess

SEMVER = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")


def version(tag):
    match = SEMVER.fullmatch(tag)
    return tuple(map(int, match.groups())) if match else None


def metadata(ref, git):
    if not ref.startswith("refs/tags/") or version(ref.removeprefix("refs/tags/")) is None:
        raise ValueError("Release requires a global stable tag vX.Y.Z")
    tag = ref.removeprefix("refs/tags/")
    commit = git("rev-parse", "--verify", f"{ref}^{{commit}}")
    if commit != git("rev-parse", "HEAD"):
        raise ValueError("Release tag does not match the checked-out commit")
    tags = git("tag", "--merged", commit).splitlines()
    previous = [item for item in tags if version(item) is not None and version(item) < version(tag)]
    return tag, max(previous, key=version) if previous else ""


def main():
    def git(*args):
        return subprocess.check_output(["git", *args], text=True).strip()
    tag, previous = metadata(os.environ.get("BUILD_SOURCEBRANCH", ""), git)
    print(f"##vso[task.setvariable variable=TAG]{tag}")
    print(f"##vso[task.setvariable variable=PREVIOUS_TAG]{previous}")
    print(f"Release {tag}; previous reachable global release: {previous or '(first release)'}")


if __name__ == "__main__":
    main()
