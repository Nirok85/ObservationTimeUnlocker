#!/usr/bin/env python3
"""Build the ObservationTimeUnlocker release archive.

The archive is the minimum needed to install the mod: the installable folder and
one short instruction file. Nothing else is shipped.

    INSTALL.txt
    ObservationTimeUnlocker/
        enabled.txt
        Scripts/config.lua
        Scripts/config_defaults.lua
        Scripts/main.lua
        Scripts/otu_session.lua

Outputs into dist/:
    ObservationTimeUnlocker-v<version>.zip
    SHA256SUMS.txt

Builds are reproducible: entries are sorted, timestamps are fixed, and file
modes are normalised, so the same sources always produce the same archive.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import sys
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
MOD_DIR = REPO_ROOT / "Mod" / "ObservationTimeUnlocker"
PACKAGING_DIR = REPO_ROOT / "packaging"
DIST_DIR = REPO_ROOT / "dist"
ARCHIVE_ROOT = "ObservationTimeUnlocker"
INSTRUCTIONS_NAME = "INSTALL.txt"

# Every shipped file, relative to MOD_DIR. Anything not listed is never packaged,
# which keeps stray notes and local runtime files out of the release.
SHIPPED_FILES = (
    "enabled.txt",
    "Scripts/config.lua",
    "Scripts/config_defaults.lua",
    "Scripts/main.lua",
    "Scripts/otu_session.lua",
)

FIXED_TIMESTAMP = (1980, 1, 1, 0, 0, 0)
FILE_MODE = 0o644


class BuildError(RuntimeError):
    pass


def read_version() -> str:
    """Read the single source of truth: VERSION in Scripts/main.lua."""
    text = (MOD_DIR / "Scripts" / "main.lua").read_text(encoding="utf-8")
    match = re.search(r'^local VERSION = "([^"]+)"', text, re.MULTILINE)
    if not match:
        raise BuildError("cannot find `local VERSION = \"...\"` in Scripts/main.lua")
    version = match.group(1)
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise BuildError(f"version {version!r} is not semver (MAJOR.MINOR.PATCH)")
    return version


def collect(version: str) -> list[tuple[str, bytes]]:
    entries: list[tuple[str, bytes]] = []
    for relative in SHIPPED_FILES:
        path = MOD_DIR / relative
        if not path.is_file():
            raise BuildError(f"missing shipped file: {path.relative_to(REPO_ROOT)}")
        data = path.read_bytes()
        if relative == "enabled.txt" and data.strip():
            raise BuildError("enabled.txt must be an empty marker file")
        entries.append((f"{ARCHIVE_ROOT}/{relative}", data))

    main_lua = (MOD_DIR / "Scripts" / "main.lua").read_text(encoding="utf-8")
    if f'local VERSION = "{version}"' not in main_lua:
        raise BuildError("version check failed for Scripts/main.lua")

    instructions = PACKAGING_DIR / INSTRUCTIONS_NAME
    if not instructions.is_file():
        raise BuildError(f"missing {instructions.relative_to(REPO_ROOT)}")
    instructions_text = instructions.read_text(encoding="utf-8")
    if f"v{version}" not in instructions_text:
        raise BuildError(f"{INSTRUCTIONS_NAME} does not mention v{version}")
    entries.append((INSTRUCTIONS_NAME, instructions.read_bytes()))
    return entries


def write_archive(target: Path, entries: list[tuple[str, bytes]]) -> None:
    with zipfile.ZipFile(target, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in sorted(entries):
            info = zipfile.ZipInfo(name, date_time=FIXED_TIMESTAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3  # Unix, so the mode below is meaningful
            info.external_attr = FILE_MODE << 16
            archive.writestr(info, data)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def build(out_dir: Path = DIST_DIR) -> Path:
    version = read_version()
    entries = collect(version)
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / f"{ARCHIVE_ROOT}-v{version}.zip"
    if target.exists():
        target.unlink()
    write_archive(target, entries)

    checksums = [f"{sha256(target)}  {target.name}"]
    checksums += [f"{hashlib.sha256(data).hexdigest()}  {name}" for name, data in sorted(entries)]
    (out_dir / "SHA256SUMS.txt").write_text("\n".join(checksums) + "\n", encoding="utf-8")
    return target


def check(out_dir: Path = DIST_DIR) -> list[str]:
    """Verify an existing archive matches the shipped sources byte for byte."""
    version = read_version()
    target = out_dir / f"{ARCHIVE_ROOT}-v{version}.zip"
    problems: list[str] = []
    if not target.is_file():
        return [f"archive not found: {target}"]

    expected = collect(version)
    with zipfile.ZipFile(target) as archive:
        names = sorted(archive.namelist())
        if names != sorted(name for name, _ in expected):
            problems.append(f"unexpected entry set: {names}")
        for name, data in expected:
            if name not in archive.namelist():
                continue
            if archive.read(name) != data:
                problems.append(f"content differs from source: {name}")
    return problems


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Build the ObservationTimeUnlocker release zip.")
    parser.add_argument("--out", type=Path, default=DIST_DIR, help="output directory (default: dist/)")
    parser.add_argument("--check", action="store_true", help="verify an existing archive instead of writing")
    args = parser.parse_args(argv)

    if args.check:
        problems = check(args.out)
        for problem in problems:
            print(f"FAIL {problem}")
        if problems:
            return 1
        print(f"OK   archive matches sources ({read_version()})")
        return 0

    target = build(args.out)
    print(f"built {target.relative_to(REPO_ROOT) if target.is_relative_to(REPO_ROOT) else target}")
    print(f"sha256 {sha256(target)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
