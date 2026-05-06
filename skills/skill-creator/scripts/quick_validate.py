#!/usr/bin/env python3
"""
Minimal skill format validator stub.

Checks that the skill directory contains a SKILL.md with valid YAML frontmatter.
Exits 0 on success, 1 on failure.
"""

import sys
from pathlib import Path


def validate(skill_dir: str) -> tuple[bool, str]:
    d = Path(skill_dir)
    skill_md = d / "SKILL.md"
    if not skill_md.exists():
        return False, f"SKILL.md not found in {skill_dir}"

    content = skill_md.read_text(encoding="utf-8")
    if not content.strip():
        return False, "SKILL.md is empty"

    if content.startswith("---"):
        parts = content.split("---", 2)
        if len(parts) < 3:
            return False, "SKILL.md has malformed YAML frontmatter (unclosed ---)"

    return True, "OK"


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("Usage: quick_validate.py <skill_dir>", file=sys.stderr)
        sys.exit(1)

    ok, msg = validate(sys.argv[1])
    if ok:
        print(msg)
        sys.exit(0)
    else:
        print(f"FAIL: {msg}", file=sys.stderr)
        sys.exit(1)
