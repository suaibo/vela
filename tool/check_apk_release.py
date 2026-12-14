#!/usr/bin/env python3
"""Audit a built Android Release APK for Vela compliance, assets, permissions, and optional signature."""

from __future__ import annotations

import argparse
import hashlib
import os
import pathlib
import re
import shutil
import subprocess
import sys
import zipfile
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[1]

EXPECTED_PACKAGE = "com.vela.speak.vela"
REQUIRED_ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")
ALLOWED_PERMISSIONS = {
    "android.permission.INTERNET",
    "android.permission.RECORD_AUDIO",
    "android.permission.MODIFY_AUDIO_SETTINGS",
    f"{EXPECTED_PACKAGE}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
}
REQUIRED_ASSETS = (
    "assets/flutter_assets/LICENSE",
    "assets/flutter_assets/THIRD_PARTY_NOTICES.md",
    "assets/flutter_assets/NOTICES.Z",
    "assets/flutter_assets/assets/brand/vela.png",
    "assets/flutter_assets/assets/stage/vela_3d.js",
    "assets/flutter_assets/assets/stage/harbor-dark.png",
    "assets/flutter_assets/assets/stage/harbor-light.png",
)
FORBIDDEN_PATTERNS = (
    "key.properties",
    ".jks",
    ".keystore",
    ".p12",
    ".env",
    "vela_memory.db",
    "backend_progress",
    "user_feedback",
    "vela_review",
)


def parse_pubspec_version() -> tuple[str, str]:
    pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"^version:\s*([^\s+#]+)\+(\d+)\s*$", pubspec, re.M)
    if not match:
        raise ValueError("Could not parse version: <name>+<code?> from pubspec.yaml")
    return match.group(1), match.group(2)


def find_build_tool(name: str) -> str:
    candidates = [name]
    if os.name == "nt":
        candidates = [f"{name}.exe", f"{name}.bat", name]

    for cand in candidates:
        found = shutil.which(cand)
        if found:
            return found

    sdk_roots = [
        os.environ.get("ANDROID_HOME"),
        os.environ.get("ANDROID_SDK_ROOT"),
        r"D:\A-sdk\Sdk",
        str(pathlib.Path.home() / "AppData/Local/Android/Sdk"),
        str(pathlib.Path.home() / "Android/Sdk"),
        "/usr/local/lib/android/sdk",
    ]
    for sdk_root in sdk_roots:
        if not sdk_root:
            continue
        bt = pathlib.Path(sdk_root) / "build-tools"
        if not bt.is_dir():
            continue
        for version_dir in sorted(bt.iterdir(), reverse=True):
            for cand in candidates:
                tool_path = version_dir / cand
                if tool_path.is_file():
                    return str(tool_path)
    raise FileNotFoundError(f"Could not locate Android SDK build-tool: {name}")


def audit_zip_contents(apk: pathlib.Path) -> list[str]:
    errors: list[str] = []
    with zipfile.ZipFile(apk, "r") as zf:
        names = set(zf.namelist())

        abis = sorted(
            {
                n.split("/")[1]
                for n in names
                if n.startswith("lib/") and len(n.split("/")) >= 3
            }
        )
        for required_abi in REQUIRED_ABIS:
            if required_abi not in abis:
                errors.append(f"Missing required native ABI in APK: {required_abi}")

        for asset in REQUIRED_ASSETS:
            if asset not in names:
                errors.append(f"Missing required asset in APK: {asset}")

        for name in sorted(names):
            low = name.lower()
            if any(pat in low for pat in FORBIDDEN_PATTERNS):
                errors.append(f"Forbidden/sensitive file found in APK: {name}")

        if "assets/flutter_assets/LICENSE" in names:
            mit = zf.read("assets/flutter_assets/LICENSE").decode(
                "utf-8", errors="replace"
            )
            for snippet in ("MIT License", "Copyright (c) 2026 suaibo"):
                if snippet not in mit:
                    errors.append(f"Bundled LICENSE missing expected text: {snippet}")

        if "assets/flutter_assets/THIRD_PARTY_NOTICES.md" in names:
            notices = zf.read("assets/flutter_assets/THIRD_PARTY_NOTICES.md").decode(
                "utf-8", errors="replace"
            )
            required_snippets = (
                "Three.js",
                "Copyright 2010-2024 Three.js Authors",
                "JetBrains Mono",
                "Copyright 2020 The JetBrains Mono Project Authors",
                "Plus Jakarta Sans",
                "Copyright 2020 The Plus Jakarta Sans Project Authors",
                "SIL OPEN FONT LICENSE Version 1.1",
                "ECDICT",
                "GeoNames",
                "CC BY 4.0",
            )
            for snippet in required_snippets:
                if snippet not in notices:
                    errors.append(
                        f"Bundled THIRD_PARTY_NOTICES.md missing required text: {snippet}"
                    )

        if "assets/flutter_assets/NOTICES.Z" in names:
            raw_notices_z = zf.read("assets/flutter_assets/NOTICES.Z")
            try:
                # Flutter NOTICES.Z uses gzip/zlib compression
                decompressed = zlib.decompress(raw_notices_z, 16 + zlib.MAX_WBITS)
            except zlib.error:
                try:
                    decompressed = zlib.decompress(raw_notices_z)
                except zlib.error as exc:
                    errors.append(f"Failed to decompress NOTICES.Z: {exc}")
                    decompressed = b""
            if len(decompressed) < 1024:
                errors.append("Decompressed NOTICES.Z is unexpectedly small")

    return errors


def audit_aapt2_badging(
    apk: pathlib.Path, expected_version_name: str, expected_version_code: str
) -> list[str]:
    errors: list[str] = []
    aapt2 = find_build_tool("aapt2")
    proc = subprocess.run(
        [aapt2, "dump", "badging", str(apk)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=True,
    )
    out = proc.stdout

    pkg_match = re.search(
        r"package:\s+name='([^']+)'\s+versionCode='([^']+)'\s+versionName='([^']+)'",
        out,
    )
    if not pkg_match:
        errors.append("Could not parse package line from aapt2 dump badging")
    else:
        pkg_name, ver_code, ver_name = pkg_match.groups()
        if pkg_name != EXPECTED_PACKAGE:
            errors.append(
                f"Unexpected package name: {pkg_name} (expected {EXPECTED_PACKAGE})"
            )
        if ver_code != expected_version_code:
            errors.append(
                f"APK versionCode={ver_code} != pubspec.yaml +{expected_version_code}"
            )
        if ver_name != expected_version_name:
            errors.append(
                f"APK versionName={ver_name} != pubspec.yaml {expected_version_name}"
            )

    if re.search(r"^application-debuggable\b", out, re.M):
        errors.append("Release APK has application-debuggable flag enabled")

    perms = set(re.findall(r"^uses-permission:\s+name='([^']+)'", out, re.M))
    unexpected = sorted(perms - ALLOWED_PERMISSIONS)
    if unexpected:
        errors.append(f"Unexpected Android permissions requested: {unexpected}")

    return errors


def audit_signature(apk: pathlib.Path, expected_cert_sha256: str) -> list[str]:
    errors: list[str] = []
    apksigner = find_build_tool("apksigner")
    proc = subprocess.run(
        [apksigner, "verify", "--verbose", "--print-certs", str(apk)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if proc.returncode != 0:
        errors.append(f"apksigner verify failed: {proc.stderr.strip() or proc.stdout.strip()}")
        return errors

    expected_norm = expected_cert_sha256.replace(":", "").strip().lower()
    m = re.search(r"Signer #1 certificate SHA-256 digest:\s*([0-9a-fA-F:]+)", proc.stdout)
    if not m:
        errors.append("Could not extract Signer #1 certificate SHA-256 from apksigner output")
    else:
        actual = m.group(1).replace(":", "").strip().lower()
        if actual != expected_norm:
            errors.append(
                f"Signing certificate SHA-256 mismatch: got {actual}, expected {expected_norm}"
            )
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=pathlib.Path, help="Path to built Release APK")
    parser.add_argument(
        "--expected-tag",
        help="Optional Git tag (e.g. v1.0.0-beta.2) to check against pubspec & APK versionName",
    )
    parser.add_argument(
        "--expected-cert-sha256",
        help="Optional signing certificate SHA-256 (hex or colon-separated) to verify with apksigner",
    )
    args = parser.parse_args()

    if not args.apk.is_file():
        print(f"ERROR: APK file not found: {args.apk}", file=sys.stderr)
        return 1

    expected_ver_name, expected_ver_code = parse_pubspec_version()
    errors: list[str] = []

    if args.expected_tag:
        tag_ver = args.expected_tag.removeprefix("v")
        if tag_ver != expected_ver_name:
            errors.append(
                f"Git tag {args.expected_tag} does not match pubspec.yaml version {expected_ver_name}"
            )

    errors.extend(audit_zip_contents(args.apk))
    errors.extend(audit_aapt2_badging(args.apk, expected_ver_name, expected_ver_code))
    if args.expected_cert_sha256:
        errors.extend(audit_signature(args.apk, args.expected_cert_sha256))

    apk_sha256 = hashlib.sha256(args.apk.read_bytes()).hexdigest()

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(
        f"OK: audited {args.apk.name} ({args.apk.stat().st_size} bytes, "
        f"versionName={expected_ver_name}, versionCode={expected_ver_code}, "
        f"sha256={apk_sha256})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
