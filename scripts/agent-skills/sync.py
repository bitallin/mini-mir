#!/usr/bin/env python3
"""Copy awesome-gamedev-agent-skills into this project's agent skill folders.

The upstream repository stores skills as ``skills/<category>/<name>/SKILL.md``
and the dispatcher as ``router/SKILL.md``. Claude Code reads ``.claude/skills``
and Codex / Gemini CLI / Copilot read ``.agents/skills``; both get one flat
folder per skill, byte-for-byte from the source checkout.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import NoReturn

PROJECT_ROOT = Path(__file__).resolve().parents[2]
TARGETS = (Path(".claude/skills"), Path(".agents/skills"))
DEFAULT_SOURCE = (
    Path.home() / ".claude/plugins/marketplaces/awesome-gamedev-agent-skills"
)
NAME_RE = re.compile(r"^name:\s*(.+?)\s*$", re.MULTILINE)


def fail(message: str) -> NoReturn:
    print(f"skills-sync: {message}", file=sys.stderr)
    raise SystemExit(2)


def read_skill_name(skill_md: Path) -> str:
    text = skill_md.read_text(encoding="utf-8")
    if not text.startswith("---"):
        fail(f"{skill_md}: missing YAML front matter")
    end = text.find("\n---", 3)
    if end < 0:
        fail(f"{skill_md}: unterminated YAML front matter")
    match = NAME_RE.search(text[3:end])
    if not match:
        fail(f"{skill_md}: front matter has no name")
    return match.group(1).strip().strip("'\"")


def discover(source: Path) -> dict[str, Path]:
    skills_root = source / "skills"
    if not (source / "router" / "SKILL.md").is_file() or not skills_root.is_dir():
        fail(f"{source} is not an awesome-gamedev-agent-skills checkout")
    found: dict[str, Path] = {"router": source / "router"}
    for category in sorted(skills_root.iterdir()):
        if not category.is_dir():
            continue
        for folder in sorted(category.iterdir()):
            skill_md = folder / "SKILL.md"
            if not skill_md.is_file():
                continue
            name = folder.name
            if name in found:
                fail(f"duplicate skill name {name!r}: {found[name]} and {folder}")
            declared = read_skill_name(skill_md)
            if declared != name:
                fail(f"{skill_md}: front matter name {declared!r} != folder {name!r}")
            found[name] = folder
    if len(found) < 2:
        fail(f"no skills found under {skills_root}")
    return found


def manifest(root: Path) -> dict[str, str]:
    files: dict[str, str] = {}
    for path in sorted(root.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(root).as_posix()
        if "__pycache__/" in rel or rel.endswith(".pyc"):
            continue
        files[rel] = hashlib.sha256(path.read_bytes()).hexdigest()
    return files


def source_manifest(found: dict[str, Path]) -> dict[str, str]:
    digest: dict[str, str] = {}
    for name, folder in found.items():
        for rel, value in manifest(folder).items():
            digest[f"{name}/{rel}"] = value
    return digest


def installed_manifest(target: Path) -> dict[str, str]:
    if not target.is_dir():
        return {}
    digest: dict[str, str] = {}
    for folder in sorted(target.iterdir()):
        if not folder.is_dir():
            continue
        for rel, value in manifest(folder).items():
            digest[f"{folder.name}/{rel}"] = value
    return digest


def install(source: Path, found: dict[str, Path]) -> None:
    for rel_target in TARGETS:
        target = PROJECT_ROOT / rel_target
        target.parent.mkdir(parents=True, exist_ok=True)
        stage = Path(tempfile.mkdtemp(prefix=".skills-stage-", dir=target.parent))
        backup = target.parent / f".{target.name}.old-{os.getpid()}"
        try:
            for name, folder in found.items():
                shutil.copytree(
                    folder,
                    stage / name,
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"),
                )
            if target.exists():
                os.replace(target, backup)
            os.replace(stage, target)
        except BaseException:
            shutil.rmtree(stage, ignore_errors=True)
            if backup.exists() and not target.exists():
                os.replace(backup, target)
            raise
        finally:
            shutil.rmtree(backup, ignore_errors=True)
        print(f"installed {len(found)} skills -> {rel_target.as_posix()}")


def check(found: dict[str, Path]) -> int:
    expected = source_manifest(found)
    status = 0
    for rel_target in TARGETS:
        actual = installed_manifest(PROJECT_ROOT / rel_target)
        missing = sorted(expected.keys() - actual.keys())
        extra = sorted(actual.keys() - expected.keys())
        changed = sorted(k for k in expected.keys() & actual.keys() if expected[k] != actual[k])
        if missing or extra or changed:
            status = 1
            print(
                f"{rel_target.as_posix()}: {len(missing)} missing, "
                f"{len(extra)} extra, {len(changed)} different",
                file=sys.stderr,
            )
            for label, items in (("missing", missing), ("extra", extra), ("different", changed)):
                for item in items[:10]:
                    print(f"  {label}: {item}", file=sys.stderr)
        else:
            print(f"{rel_target.as_posix()}: OK ({len(actual)} files, {len(found)} skills)")
    return status


def source_revision(source: Path) -> str:
    try:
        result = subprocess.run(
            ["git", "-C", str(source), "rev-parse", "--short=12", "HEAD"],
            capture_output=True,
            text=True,
            check=True,
        )
    except (OSError, subprocess.CalledProcessError):
        return "unknown"
    return result.stdout.strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--source",
        default=os.environ.get("AWESOME_GAMEDEV_SKILLS") or str(DEFAULT_SOURCE),
        help="path to an awesome-gamedev-agent-skills checkout",
    )
    parser.add_argument("--check", action="store_true", help="verify installed copies only")
    args = parser.parse_args()

    source = Path(args.source).expanduser().resolve()
    found = discover(source)
    print(f"source {source} @ {source_revision(source)}: {len(found)} skills")
    if args.check:
        return check(found)
    install(source, found)
    return check(found)


if __name__ == "__main__":
    raise SystemExit(main())
