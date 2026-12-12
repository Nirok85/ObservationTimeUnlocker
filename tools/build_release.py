#!/usr/bin/env python3
"""Build and verify the ObservationTimeUnlocker release archive.

Archive layout (everything a player needs to install the mod by hand):

    INSTALL.txt
    LICENSE
    ObservationTimeUnlocker/
        Scripts/config_defaults.lua
        Scripts/main.lua
        Scripts/otu_session.lua

Layout decisions:

* ``enabled.txt`` is deliberately NOT shipped. UE4SS 4.0.0 also starts every mod
  folder that contains an ``enabled.txt`` marker, even when ``mods.txt`` carries
  ``ObservationTimeUnlocker : 0`` (OTU-06). The installer/disable path relies on
  the ``mods.txt`` entry being authoritative, so the release archive must not
  carry the marker. The repository copy stays in place: it is the marker source
  for the Thunderstore package, which still needs it.
* ``Scripts/config.lua`` is deliberately NOT shipped: it holds the user's
  settings, and it used to be in the archive, so unpacking an update over an
  existing install silently overwrote them. The mod creates it on first launch
  instead (see CONFIG_TEMPLATE in Scripts/main.lua), which also covers manual
  updates.
* ``LICENSE`` is shipped as the full MIT notice copied byte for byte from the
  repository root (OTU-18).

Outputs into dist/:
    ObservationTimeUnlocker-v<version>.zip
    SHA256SUMS.txt

Builds are reproducible: entries are sorted, timestamps are fixed, and file
modes are normalised, so the same sources always produce the same archive.

Commands:
    python tools/build_release.py                      # build into dist/
    python tools/build_release.py --check              # verify archive, SHA256SUMS.txt and release notes
    python tools/build_release.py --sync-notes         # build and write the archive SHA-256 into the notes
    python tools/build_release.py --check-tag v1.0.1   # CI: the git tag must match main.lua VERSION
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
LICENSE_NAME = "LICENSE"
CHECKSUMS_NAME = "SHA256SUMS.txt"
NOTES_TEMPLATE = "docs/release-notes-v{version}.md"
ENABLED_MARKER = "enabled.txt"

# Every shipped file, relative to MOD_DIR. Anything not listed is never packaged,
# which keeps stray notes and local runtime files out of the release.
#
# Scripts/config.lua is intentionally absent: it is the user's settings file and
# ships as nothing but a template that main.lua writes on first launch.
# enabled.txt is intentionally absent too: it is a Thunderstore-packaging marker
# only (see the module docstring and OTU-06).
SHIPPED_FILES = (
    "Scripts/config_defaults.lua",
    "Scripts/main.lua",
    "Scripts/otu_session.lua",
)

# Kept in the repository as the reference copy of what main.lua creates. It is
# never packaged, and it has to stay byte-identical to CONFIG_TEMPLATE in
# Scripts/main.lua so the file users read in the docs is the file they get.
USER_CONFIG = "Scripts/config.lua"
CONFIG_TEMPLATE_RE = re.compile(r'^local CONFIG_TEMPLATE = \[\[(.*?)\n\]\]$',
                                re.DOTALL | re.MULTILINE)

# A release-notes section ends with one fenced checksum line:
#     52803055...  ObservationTimeUnlocker-v1.0.0.zip
# --sync-notes rewrites that hash from the built artifact; --check fails when the
# notes and the artifact disagree (OTU-17).
NOTES_HASH_RE = re.compile(
    r"^(?P<hash>[0-9a-f]{64})  "
    r"(?P<name>ObservationTimeUnlocker-v(?P<version>\d+\.\d+\.\d+)\.zip)$",
    re.MULTILINE,
)

# Parsed SHA256SUMS.txt lines: exactly two spaces between hash and file name, the
# same shape sha256sum and PowerShell Get-FileHash users expect.
CHECKSUM_LINE_RE = re.compile(r"^([0-9a-f]{64})  (\S.*)$")

TAG_RE = re.compile(r"^v?(\d+\.\d+\.\d+)$")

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


def display(path: Path) -> str:
    try:
        return str(path.relative_to(REPO_ROOT))
    except ValueError:
        return str(path)


def config_template(main_lua_text: str) -> str | None:
    """The Scripts/config.lua text that main.lua writes on first launch."""
    match = CONFIG_TEMPLATE_RE.search(main_lua_text)
    if not match:
        return None
    # The long string has no newline right after the opening [[, so the captured
    # text is exactly what lands on disk.
    return match.group(1) + "\n"


def check_config_template(main_lua_text: str) -> None:
    """Fail when the reference Scripts/config.lua drifted from the template.

    The file is not packaged, so nothing else would notice that the copy in the
    repository no longer matches what the mod actually creates.
    """
    reference = MOD_DIR / USER_CONFIG
    if not reference.is_file():
        raise BuildError(f"missing reference file: {reference.relative_to(REPO_ROOT)}")
    expected = config_template(main_lua_text)
    if expected is None:
        raise BuildError("cannot find `local CONFIG_TEMPLATE = [[...]]` in Scripts/main.lua")
    if reference.read_text(encoding="utf-8") != expected:
        raise BuildError(
            f"{USER_CONFIG} differs from CONFIG_TEMPLATE in Scripts/main.lua; "
            "the reference copy and the file the mod creates must be identical"
        )


def license_bytes() -> bytes:
    """The full MIT text, copied byte for byte from the repository root."""
    path = REPO_ROOT / LICENSE_NAME
    if not path.is_file():
        raise BuildError(f"missing {LICENSE_NAME} in the repository root")
    data = path.read_bytes()
    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError as exc:
        raise BuildError(f"{LICENSE_NAME} is not valid UTF-8: {exc}") from exc
    if "MIT License" not in text:
        raise BuildError(f"{LICENSE_NAME} is not the expected MIT text")
    if "Copyright (c) " not in text:
        raise BuildError(f"{LICENSE_NAME} has no copyright line")
    return data


def collect(version: str) -> list[tuple[str, bytes]]:
    entries: list[tuple[str, bytes]] = []
    for relative in SHIPPED_FILES:
        path = MOD_DIR / relative
        if not path.is_file():
            raise BuildError(f"missing shipped file: {path.relative_to(REPO_ROOT)}")
        entries.append((f"{ARCHIVE_ROOT}/{relative}", path.read_bytes()))

    main_lua = (MOD_DIR / "Scripts" / "main.lua").read_text(encoding="utf-8")
    if f'local VERSION = "{version}"' not in main_lua:
        raise BuildError("version check failed for Scripts/main.lua")
    check_config_template(main_lua)

    instructions = PACKAGING_DIR / INSTRUCTIONS_NAME
    if not instructions.is_file():
        raise BuildError(f"missing {instructions.relative_to(REPO_ROOT)}")
    instructions_text = instructions.read_text(encoding="utf-8")
    if f"v{version}" not in instructions_text:
        raise BuildError(f"{INSTRUCTIONS_NAME} does not mention v{version}")
    entries.append((INSTRUCTIONS_NAME, instructions.read_bytes()))

    entries.append((LICENSE_NAME, license_bytes()))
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


def checksum_text(target: Path, entries: list[tuple[str, bytes]]) -> str:
    """The exact SHA256SUMS.txt content for a built archive."""
    lines = [f"{sha256(target)}  {target.name}"]
    lines += [f"{hashlib.sha256(data).hexdigest()}  {name}" for name, data in sorted(entries)]
    return "\n".join(lines) + "\n"


def build(out_dir: Path = DIST_DIR) -> Path:
    version = read_version()
    entries = collect(version)
    out_dir.mkdir(parents=True, exist_ok=True)
    target = out_dir / f"{ARCHIVE_ROOT}-v{version}.zip"
    if target.exists():
        target.unlink()
    write_archive(target, entries)
    (out_dir / CHECKSUMS_NAME).write_text(checksum_text(target, entries), encoding="utf-8")
    return target


def check_checksums(target: Path) -> list[str]:
    """Fully validate the SHA256SUMS.txt sidecar against the archive bytes.

    A sidecar that merely exists is not proof: it used to be counted line by line
    and a bogus file passed (OTU-17). Every line must be ``<sha256>  <name>``,
    name a file that is really in the archive (or the archive itself), and carry
    the hash of those exact bytes. Missing and extra lines are failures too.
    """
    path = target.parent / CHECKSUMS_NAME
    if not path.is_file():
        return [f"{CHECKSUMS_NAME} not found next to the archive"]
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except UnicodeDecodeError as exc:
        return [f"{CHECKSUMS_NAME} is not valid UTF-8: {exc}"]
    if not lines:
        return [f"{CHECKSUMS_NAME} is empty"]

    try:
        with zipfile.ZipFile(target) as archive:
            packaged = {name: archive.read(name) for name in archive.namelist()}
    except (OSError, zipfile.BadZipFile) as exc:
        return [f"cannot read the archive to validate {CHECKSUMS_NAME}: {exc}"]

    expected = {target.name: sha256(target)}
    expected.update({name: hashlib.sha256(data).hexdigest() for name, data in packaged.items()})

    problems: list[str] = []
    seen: set[str] = set()
    for number, line in enumerate(lines, 1):
        match = CHECKSUM_LINE_RE.match(line)
        if not match:
            problems.append(f"{CHECKSUMS_NAME}:{number} is not '<sha256>  <name>': {line!r}")
            continue
        digest, name = match.groups()
        if name in seen:
            problems.append(f"{CHECKSUMS_NAME}:{number} repeats the entry for {name}")
            continue
        seen.add(name)
        if name not in expected:
            problems.append(f"{CHECKSUMS_NAME}:{number} names {name!r}, which is not in the archive")
        elif digest != expected[name]:
            problems.append(f"{CHECKSUMS_NAME}:{number} hash for {name} does not match the bytes")
    for name in sorted(set(expected) - seen):
        problems.append(f"{CHECKSUMS_NAME} is missing an entry for {name}")
    return problems


def notes_path(version: str) -> Path:
    return REPO_ROOT / NOTES_TEMPLATE.format(version=version)


def notes_checksum(version: str, notes_file: Path | None = None) -> tuple[str | None, list[str]]:
    """Read the archive SHA-256 out of docs/release-notes-v<version>.md.

    Returns ``(hash, [])`` when the notes carry exactly one checksum line for
    this version's archive, and ``(None, problems)`` otherwise (OTU-17).
    """
    path = notes_file if notes_file is not None else notes_path(version)
    if not path.is_file():
        return None, [f"release notes not found: {display(path)}"]
    text = path.read_text(encoding="utf-8")
    matches = list(NOTES_HASH_RE.finditer(text))
    if not matches:
        return None, [
            f"{display(path)} has no '<sha256>  {ARCHIVE_ROOT}-v{version}.zip' checksum line"
        ]
    if len(matches) > 1:
        return None, [
            f"{display(path)} has {len(matches)} checksum lines; exactly one is expected"
        ]
    match = matches[0]
    expected_name = f"{ARCHIVE_ROOT}-v{version}.zip"
    if match.group("name") != expected_name:
        return None, [
            f"{display(path)} names {match.group('name')!r}; expected {expected_name!r}"
        ]
    return match.group("hash"), []


def check(out_dir: Path = DIST_DIR, notes_file: Path | None = None) -> list[str]:
    """Verify an existing archive, its checksum sidecar and the release notes."""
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

    problems.extend(check_checksums(target))

    expected_digest, note_problems = notes_checksum(version, notes_file)
    problems.extend(note_problems)
    actual_digest = sha256(target)
    if expected_digest is not None and expected_digest != actual_digest:
        problems.append(
            f"release notes checksum {expected_digest} does not match the built archive "
            f"{actual_digest}; run python tools/build_release.py --sync-notes"
        )
    return problems


def sync_notes(out_dir: Path = DIST_DIR) -> int:
    """Build the archive and write its SHA-256 into docs/release-notes-v<version>.md."""
    version = read_version()
    path = notes_path(version)
    if not path.is_file():
        print(f"FAIL release notes not found: {display(path)}")
        return 1
    target = build(out_dir)
    digest = sha256(target)
    text = path.read_text(encoding="utf-8")
    matches = list(NOTES_HASH_RE.finditer(text))
    expected_name = f"{ARCHIVE_ROOT}-v{version}.zip"
    if len(matches) != 1:
        print(f"FAIL {display(path)} must contain exactly one '<sha256>  {expected_name}' "
              f"line (found {len(matches)}); add the placeholder line first")
        return 1
    match = matches[0]
    if match.group("name") != expected_name:
        print(f"FAIL {display(path)} names {match.group('name')!r}; expected {expected_name!r}")
        return 1
    print(f"built {display(target)}")
    print(f"sha256 {digest}")
    if match.group("hash") == digest:
        print(f"OK   release notes already carry {digest}")
        return 0
    updated = text[:match.start("hash")] + digest + text[match.end("hash"):]
    path.write_text(updated, encoding="utf-8")
    print(f"OK   updated {display(path)}")
    return 0


def check_tag(tag: str) -> list[str]:
    """CI guard: a v* tag must name the version main.lua actually builds (OTU-20)."""
    match = TAG_RE.match(tag.strip())
    if not match:
        return [f"tag {tag!r} is not vMAJOR.MINOR.PATCH"]
    version = read_version()
    if match.group(1) != version:
        return [f"tag {tag} does not match VERSION {version} in Scripts/main.lua"]
    return []


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Build the ObservationTimeUnlocker release zip.")
    parser.add_argument("--out", type=Path, default=DIST_DIR, help="output directory (default: dist/)")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true",
                      help="verify an existing archive, SHA256SUMS.txt and the release notes")
    mode.add_argument("--sync-notes", action="store_true",
                      help="build and write the archive SHA-256 into docs/release-notes-v<version>.md")
    parser.add_argument("--check-tag", metavar="TAG",
                        help="CI: fail unless TAG (vX.Y.Z or X.Y.Z) equals VERSION in main.lua")
    args = parser.parse_args(argv)

    try:
        if args.check_tag is not None:
            problems = check_tag(args.check_tag)
            for problem in problems:
                print(f"FAIL {problem}")
            if problems:
                return 1
            print(f"OK   tag {args.check_tag} matches VERSION {read_version()}")
            if not args.check and not args.sync_notes:
                return 0

        if args.sync_notes:
            return sync_notes(args.out)

        if args.check:
            problems = check(args.out)
            for problem in problems:
                print(f"FAIL {problem}")
            if problems:
                return 1
            print(f"OK   archive, SHA256SUMS.txt and release notes agree ({read_version()})")
            return 0

        target = build(args.out)
    except BuildError as exc:
        print(f"FAIL {exc}")
        return 1

    print(f"built {display(target)}")
    print(f"sha256 {sha256(target)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
