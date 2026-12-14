#!/usr/bin/env python3
"""Verify repository documentation links, image references, and Gradle wrapper integrity."""

from __future__ import annotations

import hashlib
import pathlib
import re
import sys
from urllib.parse import unquote

ROOT = pathlib.Path(__file__).resolve().parents[1]

EXPECTED_WRAPPER_JAR_SHA256 = (
    "7d3a4ac4de1c32b59bc6a4eb8ecb8e612ccd0cf1ae1e99f66902da64df296172"
)

DOC_GLOBS = (
    "README.md",
    "README.zh-CN.md",
    "CONTRIBUTING.md",
    "SECURITY.md",
    "THIRD_PARTY_NOTICES.md",
    "AGENTS.md",
    "docs/*.md",
)

LINK_RE = re.compile(r"!?\[[^\]]*\]\(([^)]+)\)")
HTML_SRC_RE = re.compile(r'(?:src|href)="([^"]+)"')
FENCE_RE = re.compile(r"^```")


def iter_doc_files() -> list[pathlib.Path]:
    files: list[pathlib.Path] = []
    for pattern in DOC_GLOBS:
        files.extend(sorted(ROOT.glob(pattern)))
    return files


def strip_code_blocks(text: str) -> str:
    out: list[str] = []
    in_fence = False
    for line in text.splitlines():
        if FENCE_RE.match(line.strip()):
            in_fence = not in_fence
            continue
        if not in_fence:
            out.append(line)
    return "\n".join(out)


def check_links() -> list[str]:
    errors: list[str] = []
    docs = iter_doc_files()
    if not docs:
        return ["No documentation files found to check."]
    for doc in docs:
        body = strip_code_blocks(doc.read_text(encoding="utf-8"))
        targets = [m.group(1) for m in LINK_RE.finditer(body)]
        targets.extend(m.group(1) for m in HTML_SRC_RE.finditer(body))
        for raw_target in targets:
            target = raw_target.strip().split()[0].strip("<>")
            if (
                not target
                or target.startswith("#")
                or target.startswith(("http://", "https://", "mailto:"))
            ):
                continue
            path_part = unquote(target.split("#", 1)[0].split("?", 1)[0])
            if not path_part:
                continue
            resolved = (doc.parent / path_part).resolve()
            try:
                resolved.relative_to(ROOT.resolve())
            except ValueError:
                errors.append(
                    f"{doc.relative_to(ROOT)}: link escapes repository root -> {raw_target}"
                )
                continue
            if not resolved.exists():
                errors.append(
                    f"{doc.relative_to(ROOT)}: broken local link -> {raw_target}"
                )
    return errors


def check_gradle_wrapper() -> list[str]:
    errors: list[str] = []
    required = [
        ROOT / "android/gradlew",
        ROOT / "android/gradlew.bat",
        ROOT / "android/gradle/wrapper/gradle-wrapper.jar",
        ROOT / "android/gradle/wrapper/gradle-wrapper.properties",
    ]
    for path in required:
        if not path.is_file():
            errors.append(f"Missing Gradle wrapper file: {path.relative_to(ROOT)}")
    if errors:
        return errors

    gradlew_bytes = (ROOT / "android/gradlew").read_bytes()
    if b"\r\n" in gradlew_bytes:
        errors.append("android/gradlew must use LF line endings (found CRLF)")

    jar_hash = hashlib.sha256(
        (ROOT / "android/gradle/wrapper/gradle-wrapper.jar").read_bytes()
    ).hexdigest()
    if jar_hash != EXPECTED_WRAPPER_JAR_SHA256:
        errors.append(
            "android/gradle/wrapper/gradle-wrapper.jar SHA-256 mismatch: "
            f"got {jar_hash}, expected {EXPECTED_WRAPPER_JAR_SHA256}"
        )

    props = (ROOT / "android/gradle/wrapper/gradle-wrapper.properties").read_text(
        encoding="utf-8"
    )
    if "distributionSha256Sum=" not in props:
        errors.append(
            "android/gradle/wrapper/gradle-wrapper.properties is missing distributionSha256Sum"
        )
    return errors


def main() -> int:
    errors = check_links() + check_gradle_wrapper()
    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1
    print(f"OK: checked {len(iter_doc_files())} doc files and Gradle 8.14 wrapper.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
