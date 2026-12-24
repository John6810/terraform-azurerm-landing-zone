"""Copy an approved Git tree into an independent public repository's history."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tempfile

MANIFEST = ".github/published-files.json"
GUIDE = "MODULES.md"
FIXTURES = {
    "tflint.tfvars",
    *(f"modules/ApplicationGatewayManaged/examples/{name}.tfvars.json" for name in ("bootstrap", "gateway")),
    *(f"modules/WafStack/examples/{name}.tfvars.json" for name in ("bootstrap", "foundation", "gateway", "reservation", "reserved-gateway")),
}
AUDIT = Path(__file__).with_name("publication-scan-baseline.json")
PUBLIC_FIXTURE = "modules/ApplicationGatewayManaged/tests/fixtures/public-root.cer"
PUBLIC_FIXTURE_SHA256 = "c23de90d25caacfb9b01ed43512b9782a7bcf746637592c22d1b2ae3e3497c84"


def git(repo, *args, data=None):
    return subprocess.run(["git", "-C", repo, *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def tree(repo, staged=False):
    if staged:
        raw = git(repo, "ls-files", "--stage", "-z")
    else:
        raw = git(repo, "ls-tree", "-rz", "HEAD")
    result = {}
    for entry in raw.split(b"\0"):
        if entry:
            meta, name = entry.decode().split("\t", 1)
            mode, kind_or_oid, oid_or_stage = meta.split()
            result[name] = [mode, kind_or_oid if staged else oid_or_stage]
    return result


def check_path(name):
    path = PurePosixPath(name)
    if (path.is_absolute() or str(path) != name or ".." in path.parts
            or any(p.lower() == ".git" for p in path.parts)
            or re.search(r"[\\:\x00-\x1f]", name)):
        raise ValueError(f"Unsupported Git path: {name!r}")


def check_source(name, mode, blocked):
    check_path(name)
    path = PurePosixPath(name.lower())
    if (mode not in ("100644", "100755") or path.name.startswith(".env")
            or any(p in (".terraform", ".terragrunt-cache", "__pycache__") for p in path.parts)
            or re.search(r"\.tfstate(?:\.|$)|\.tfplan(?:\.|$)", name, re.I)
            or path.suffix in (".plan", ".pfx", ".p12", ".pem", ".key", ".zip", ".tar", ".gz")
            or (re.search(r"\.tfvars(?:\.json)?$", name, re.I) and name not in FIXTURES)
            or any(term in name.casefold() for term in blocked)):
        raise ValueError(f"File requires publication review: {name}")


def snapshot(repo, out, blocked):
    items = tree(repo)
    for name, (mode, _) in items.items():
        check_source(name, mode, blocked)
    with subprocess.Popen(["git", "-C", repo, "cat-file", "--batch"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as reader:
        try:
            for name, (_, oid) in items.items():
                reader.stdin.write(oid.encode() + b"\n")
                reader.stdin.flush()
                actual_oid, kind, size = reader.stdout.readline().split()
                if kind != b"blob" or actual_oid.decode() != oid:
                    raise ValueError("Unexpected Git object")
                content = reader.stdout.read(int(size))
                if len(content) != int(size) or reader.stdout.read(1) != b"\n":
                    raise ValueError("Truncated Git content")
                if name == PUBLIC_FIXTURE:
                    if hashlib.sha256(content).hexdigest() != PUBLIC_FIXTURE_SHA256:
                        raise ValueError(f"Public certificate fixture changed: {name}")
                else:
                    try:
                        decoded = content.decode("utf-8-sig").casefold()
                    except UnicodeDecodeError:
                        raise ValueError(f"Binary content requires publication review: {name}") from None
                    if "\x00" in decoded or any(term in decoded for term in blocked):
                        raise ValueError(f"Content requires publication review: {name}")
                dest = out / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(content)
        finally:
            reader.stdin.close()
    if reader.returncode:
        raise ValueError("Git object reader failed")
    return items


def scan(folder, scanner, temp):
    config = temp / "gitleaks.toml"
    config.write_text("[extend]\nuseDefault = true\n", encoding="utf-8")
    ignore = temp / "empty.ignore"
    ignore.touch()
    report = temp / "report.json"
    result = subprocess.run([scanner, "dir", str(folder), "--config", str(config),
                             "--gitleaks-ignore-path", str(ignore), "--ignore-gitleaks-allow",
                             "--redact=100", "--no-banner", "--report-format", "json",
                             "--report-path", str(report)], cwd=temp)
    if result.returncode not in (0, 1):
        raise RuntimeError("Gitleaks could not complete")
    reviewed = json.loads(AUDIT.read_text(encoding="utf-8"))
    findings = json.loads(report.read_text(encoding="utf-8"))
    if result.returncode and not findings:
        raise RuntimeError("Gitleaks returned an unexplained error")
    for finding in findings:
        path = Path(finding["File"])
        path = path if path.is_absolute() else folder / path
        rel = path.relative_to(folder).as_posix()
        lines = path.read_bytes().splitlines()[finding["StartLine"] - 1:finding["EndLine"]]
        digest = hashlib.sha256(b"\n".join(lines)).hexdigest()
        if [rel, finding["RuleID"], digest] not in reviewed:
            raise ValueError(f"Review {finding['RuleID']} in {rel} at line {finding['StartLine']}")


def landing_page(target):
    readme = target / "README.md"
    current = readme.read_text(encoding="utf-8") if readme.exists() else "# Azure Terraform modules\n"
    current = current.replace(" This repository contains no Terraform modules.", "")
    readme.write_bytes((current.rstrip() + "\n\n[Terraform module library and usage](./MODULES.md)\n").encode())


def synchronize(folder, source, target):
    # HEAD and index must describe the same clean, independent public clone.
    if git(target, "status", "--porcelain=v1", "--untracked-files=all"):
        raise ValueError("Destination checkout must be clean")
    dest = tree(target, staged=True)
    if any(mode not in ("100644", "100755") for mode, _ in dest.values()):
        raise ValueError("Destination contains a link or submodule")
    if GUIDE in source or MANIFEST in source or "README.md" not in source:
        raise ValueError("Source collides with public landing page or manifest")
    desired = {(GUIDE if name == "README.md" else name): value for name, value in source.items()}
    manifest = target / MANIFEST
    if MANIFEST in dest:
        previous = json.loads(manifest.read_text(encoding="utf-8"))
    else:
        if set(dest) - {"README.md"}:
            raise ValueError("Initial destination contains files requiring reconciliation")
        previous = {}
        landing_page(target)
    for name in previous.keys() | desired.keys():
        check_path(name)
        if name in ("README.md", MANIFEST):
            raise ValueError("Invalid ownership manifest")
        if dest.get(name) not in (previous.get(name), desired.get(name)):
            raise ValueError(f"Independent destination change requires reconciliation: {name}")
    for name in previous.keys() - desired.keys():
        (target / name).unlink(missing_ok=True)
    for name in desired:
        if dest.get(name) == desired[name]:
            continue
        dest_path = target / name
        dest_path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(folder / ("README.md" if name == GUIDE else name), dest_path)
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_bytes((json.dumps(desired, sort_keys=True, indent=1) + "\n").encode())
    git(target, "add", "-f", "-A", "--", ".")
    staged = tree(target, staged=True)
    for mode in ("100755", "100644"):
        changes = [name for name, value in desired.items() if value[0] == mode and staged[name][0] != mode]
        if changes:
            git(target, "update-index", "--chmod=" + ("+x" if mode == "100755" else "-x"), "--", *changes)
    staged = tree(target, staged=True)
    if any(staged.get(name) != value for name, value in desired.items()):
        raise ValueError("Staged Git objects differ from the scanned snapshot")
    if git(target, "diff", "--cached", "--name-only"):
        name = os.environ["GITHUB_PUBLISH_NAME"]
        email = os.environ["GITHUB_PUBLISH_EMAIL"]
        env = {**os.environ, **{f"GIT_{role}_{field}": value for role in ("AUTHOR", "COMMITTER")
                               for field, value in (("NAME", name), ("EMAIL", email))}}
        subprocess.run(["git", "-C", target, "-c", "commit.gpgsign=false", "commit", "--quiet",
                        "-m", "Update the Terraform module library"], env=env, check=True)
        identity = git(target, "show", "-s", "--format=%an <%ae>%n%cn <%ce>").decode().splitlines()
        if identity != [f"{name} <{email}>"] * 2:
            raise ValueError("Unexpected public commit identity")
        print("Prepared a public snapshot commit")
    else:
        print("The public snapshot is already current")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    cli.add_argument("target", type=Path)
    cli.add_argument("--gitleaks", required=True)
    args = cli.parse_args()
    blocked = [s.strip().casefold() for s in os.environ["GITHUB_PUBLISH_BLOCKED_TERMS"].split("|") if s.strip()]
    if not blocked or any("$(" in s for s in blocked):
        raise ValueError("Configure the private list of blocked publication terms")
    with tempfile.TemporaryDirectory() as directory:
        temp = Path(directory).resolve()
        folder = temp / "snapshot"
        folder.mkdir()
        items = snapshot(args.source.resolve(), folder, blocked)
        scan(folder, args.gitleaks, temp)
        synchronize(folder, items, args.target.resolve())


if __name__ == "__main__":
    main()
