#!/usr/bin/env python3
"""Local gate for ObservationTimeUnlocker: lint, icon, behaviour spec, archives, installer, publisher.

    python tests/run_tests.py                       # everything
    python tests/run_tests.py --only spec           # one stage
    python tests/run_tests.py --only thunderstore   # lint | icon | spec | release |
                                                    # thunderstore | installer | publish

Requires lupa with its Lua 5.4 module (``lupa.lua54``, see tools/requirements.txt):
that is the Lua version UE4SS 4.0.0 embeds, so the behaviour spec must run there.
The icon check is stdlib-only; Pillow is needed only to regenerate the icon, never
to run this gate. The ``installer`` stage runs tests/test_installer.py (it must not
silently skip: a missing installer smoke test is a failure) and the ``publish``
stage runs the publisher's offline self-test (no network).
"""

from __future__ import annotations

import argparse
import io
import json
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = REPO_ROOT / "tools"
SCRIPTS_DIR = REPO_ROOT / "Mod" / "ObservationTimeUnlocker" / "Scripts"
TESTS_DIR = REPO_ROOT / "tests"

sys.path.insert(0, str(TOOLS_DIR))

import build_release  # noqa: E402  (path set up above)
import build_thunderstore  # noqa: E402


def stage_lint() -> bool:
    print("== lint ==")
    result = subprocess.run([sys.executable, str(TOOLS_DIR / "lint_lua.py")], cwd=REPO_ROOT)
    return result.returncode == 0


def stage_icon() -> bool:
    # make_icon --check validates the committed PNG itself (size, colour probes
    # and a pinned pixel hash), so it needs no system fonts; see AUD-21.
    print("== icon ==")
    result = subprocess.run([sys.executable, str(TOOLS_DIR / "make_icon.py"), "--check"], cwd=REPO_ROOT)
    return result.returncode == 0


def stage_spec() -> bool:
    print("== behaviour spec ==")
    try:
        from lupa import lua54
    except ImportError:
        # A missing parser is a hard failure, never a silent pass (AUD-23), and
        # the gate needs Lua 5.4 to match the installed UE4SS DLL (OTU-22).
        print("FAIL the behaviour spec cannot run: lupa with its lua54 module is not installed")
        print(f"     {sys.executable} -m pip install -r {TOOLS_DIR / 'requirements.txt'}")
        return False
    if lua54.LUA_VERSION != (5, 4):
        print("FAIL the behaviour spec must run on Lua 5.4 (UE4SS 4.0.0 embeds Lua 5.4.7), "
              f"but lupa.lua54 reports {lua54.LUA_VERSION}")
        return False

    lua = lua54.LuaRuntime(unpack_returned_tuples=True)
    aborted = None
    try:
        lua.execute((TESTS_DIR / "mock_ue4ss.lua").read_text(encoding="utf-8"))
        lua.globals().OTU_MAIN = str(SCRIPTS_DIR / "main.lua")
        lua.execute((TESTS_DIR / "spec.lua").read_text(encoding="utf-8"))
    except Exception as exc:  # lupa.LuaError, or anything a broken spec throws
        # A Lua error used to escape as a raw Python traceback from lupa instead
        # of a readable failure (AUD-20).
        aborted = f"{type(exc).__name__}: {exc}"

    passed = int(lua.globals().HARNESS_PASSED or 0)
    failed = int(lua.globals().HARNESS_FAILED or 0)
    print(f"\n{passed} passed, {failed} failed")
    if aborted:
        print(f"FAIL the behaviour spec aborted: {aborted}")
        return False
    return failed == 0 and passed > 0


def stage_release() -> bool:
    print("== release archive ==")
    problems: list[str] = []
    version = build_release.read_version()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        first = build_release.build(work / "a")
        second = build_release.build(work / "b")

        if first.read_bytes() != second.read_bytes():
            problems.append("the archive is not reproducible: two builds differ")

        expected = sorted(
            [build_release.INSTRUCTIONS_NAME, build_release.LICENSE_NAME]
            + [f"{build_release.ARCHIVE_ROOT}/{name}" for name in build_release.SHIPPED_FILES]
        )
        with zipfile.ZipFile(first) as archive:
            names = sorted(archive.namelist())
            if names != expected:
                problems.append(f"unexpected archive layout: {names}")

            # enabled.txt would let UE4SS 4.0.0 auto-start the mod even when
            # mods.txt says `ObservationTimeUnlocker : 0` (OTU-06).
            if any(name.endswith("/" + build_release.ENABLED_MARKER) for name in names):
                problems.append(
                    "the release archive ships enabled.txt; UE4SS 4.0.0 would start the "
                    "mod regardless of mods.txt"
                )
            if any(name == "Install-ObservationTimeUnlocker.ps1" or
                   name.endswith("/Install-ObservationTimeUnlocker.ps1") for name in names):
                problems.append("the release archive ships the installer; it stays in the repository")

            # Scripts/config.lua is the user's file: the mod creates it on first
            # launch. Shipping it would overwrite those settings on every manual
            # update (AUD-03).
            if any(name.endswith("/Scripts/config.lua") for name in names):
                problems.append(
                    "the archive ships Scripts/config.lua, which would overwrite user settings"
                )

            for name in build_release.SHIPPED_FILES:
                entry = f"{build_release.ARCHIVE_ROOT}/{name}"
                if entry not in names:
                    continue
                shipped = archive.read(entry)
                source = (REPO_ROOT / "Mod" / "ObservationTimeUnlocker" / name).read_bytes()
                if shipped != source:
                    problems.append(f"archived {name} differs from the source file")

            license_data = archive.read(build_release.LICENSE_NAME)
            if license_data != (REPO_ROOT / "LICENSE").read_bytes():
                problems.append("LICENSE in the archive differs from the repository LICENSE")
            if b"MIT License" not in license_data or b"Copyright (c) " not in license_data:
                problems.append("LICENSE in the archive is not the full MIT notice (OTU-18)")

            instructions = archive.read(build_release.INSTRUCTIONS_NAME)
            if instructions != (REPO_ROOT / "packaging" / "INSTALL.txt").read_bytes():
                problems.append("INSTALL.txt in the archive differs from packaging/INSTALL.txt")
            if b"ObservationTimeUnlocker : 1" not in instructions:
                problems.append("INSTALL.txt does not mention the mods.txt entry")

        # Full check: archive vs sources, every SHA256SUMS.txt line, release notes.
        problems.extend(build_release.check(work / "a"))

        # Negative tests: the checker must reject a doctored sidecar (OTU-17).
        doctor = build_release.build(work / "doctor")
        sums_path = doctor.parent / build_release.CHECKSUMS_NAME
        good_sums = sums_path.read_text(encoding="utf-8")
        lines = good_sums.splitlines()
        expected_lines = len(build_release.SHIPPED_FILES) + 3  # entries + INSTALL + LICENSE + archive
        doctored: dict[str, list[str]] = {}
        if len(lines) != expected_lines:
            problems.append(f"SHA256SUMS.txt has {len(lines)} lines, expected {expected_lines}")
        else:
            doctored = {
                "bogus hash": ["0" * 64 + lines[0][64:]] + lines[1:],
                "missing entry": lines[:-1],
                "extra entry": lines + [f"{'0' * 64}  not-shipped.txt"],
                "duplicated entry": lines + [lines[1]],
                "malformed line": lines + ["not-a-checksum-line"],
                "wrong file name": [lines[0], lines[1].replace(lines[1].split("  ", 1)[1],
                                                              "renamed.lua")] + lines[2:],
            }
        for label, doctored_lines in doctored.items():
            sums_path.write_text("\n".join(doctored_lines) + "\n", encoding="utf-8")
            if not build_release.check_checksums(doctor):
                problems.append(f"the archive check accepted a SHA256SUMS.txt with a {label}")
        sums_path.write_text(good_sums, encoding="utf-8")
        if build_release.check_checksums(doctor):
            problems.append("the archive check rejects a valid SHA256SUMS.txt")

        # Negative test: a release-notes hash that disagrees with the artifact (OTU-17).
        bogus_notes = work / "bogus-notes.md"
        bogus_notes.write_text(f"{'0' * 64}  {first.name}\n", encoding="utf-8")
        if not any("release notes checksum" in problem
                   for problem in build_release.check(work / "a", notes_file=bogus_notes)):
            problems.append("the release-notes checksum check accepted a wrong hash")
        good_notes = work / "good-notes.md"
        good_notes.write_text(f"{build_release.sha256(first)}  {first.name}\n", encoding="utf-8")
        for problem in build_release.check(work / "a", notes_file=good_notes):
            problems.append(f"a correct release-notes checksum was rejected: {problem}")

        print(f"archive: {first.name} ({first.stat().st_size} bytes, version {version})")

    for problem in problems:
        print(f"FAIL {problem}")
    return not problems


def stage_thunderstore() -> bool:
    print("== thunderstore package ==")
    problems: list[str] = []
    version = build_release.read_version()
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        first = build_thunderstore.build(work / "a")
        second = build_thunderstore.build(work / "b")
        if first.read_bytes() != second.read_bytes():
            problems.append("the Thunderstore package is not reproducible")

        expected = sorted(
            list(build_thunderstore.ROOT_FILES)
            + [f"{build_thunderstore.MOD_PREFIX}/{name}" for name in build_thunderstore.MOD_FILES]
        )
        with zipfile.ZipFile(first) as archive:
            names = sorted(archive.namelist())
            if names != expected:
                problems.append(f"unexpected Thunderstore layout: {names}")
            if any(name.endswith("/Scripts/config.lua") for name in names):
                problems.append("the Thunderstore package ships Scripts/config.lua")

            manifest = json.loads(archive.read("manifest.json"))
            if manifest.get("version_number") != version:
                problems.append(f"manifest version {manifest.get('version_number')} != {version}")
            if manifest.get("name") != "ObservationTimeUnlocker":
                problems.append(f"manifest name is {manifest.get('name')!r}")
            if not any(str(d).startswith(build_thunderstore.LOADER_PREFIX)
                       for d in manifest.get("dependencies", [])):
                problems.append("manifest does not depend on the community UE4SS loader")
            if len(manifest.get("description", "")) > 250:
                problems.append("manifest description exceeds 250 characters")

            width, height = build_thunderstore.png_size(archive.read("icon.png"))
            if (width, height) != (256, 256):
                problems.append(f"icon is {width}x{height}, expected 256x256")

            if b"MecchaChameleon_UE4SS" not in archive.read("README.md"):
                problems.append("README does not name the loader dependency")

            license_data = archive.read(build_release.LICENSE_NAME)
            if license_data != (REPO_ROOT / "LICENSE").read_bytes():
                problems.append("LICENSE in the Thunderstore package differs from the repository LICENSE")
            if b"MIT License" not in license_data or b"Copyright (c) " not in license_data:
                problems.append("LICENSE in the Thunderstore package is not the full MIT notice (OTU-18)")

            # The mod-manager path has no mods.txt entry, so the enabled marker
            # must stay here (unlike the release archive).
            marker = archive.read(f"{build_thunderstore.MOD_PREFIX}/{build_release.ENABLED_MARKER}")
            if marker.strip():
                problems.append("enabled.txt in the Thunderstore package is not empty")

        problems.extend(build_thunderstore.check(work / "a"))

        # One-buffer validation: the publisher hashes what check_bytes approved.
        payload = first.read_bytes()
        if build_thunderstore.check_bytes(payload):
            problems.append("the valid package is rejected by check_bytes")
        tampered = io.BytesIO()
        with zipfile.ZipFile(first) as source, zipfile.ZipFile(tampered, "w",
                                                               zipfile.ZIP_DEFLATED) as target:
            for info in source.infolist():
                data = source.read(info.filename)
                if info.filename == "manifest.json":
                    data = data.replace(b'"description"', b'"description" ', 1)
                target.writestr(info, data)
        if not any("content differs" in problem
                   for problem in build_thunderstore.check_bytes(tampered.getvalue())):
            problems.append("check_bytes accepted a package whose bytes differ from the sources")

        print(f"archive: {first.name} ({first.stat().st_size} bytes, version {version})")

    for problem in problems:
        print(f"FAIL {problem}")
    return not problems


def stage_installer() -> bool:
    print("== installer ==")
    script = TESTS_DIR / "test_installer.py"
    if not script.is_file():
        print(f"FAIL installer smoke test is missing: {script.relative_to(REPO_ROOT)}")
        print("     the installer stage exercises install/update/remove and must not be skipped")
        return False
    result = subprocess.run(
        [sys.executable, str(script)],
        cwd=REPO_ROOT,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )
    if result.stdout:
        print(result.stdout, end="" if result.stdout.endswith("\n") else "\n")
    if result.stderr:
        print(result.stderr, end="" if result.stderr.endswith("\n") else "\n")
    if result.returncode != 0:
        print(f"FAIL installer smoke test exited {result.returncode}")
        return False
    lines = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    match = re.fullmatch(r"(\d+) passed, (\d+) failed", lines[-1]) if lines else None
    if not match:
        print("FAIL installer smoke test did not end with its summary line "
              "`N passed, M failed`")
        return False
    passed, failed = int(match.group(1)), int(match.group(2))
    if failed or passed == 0:
        print(f"FAIL installer smoke test reports {passed} passed, {failed} failed")
        return False
    return True


def stage_publish() -> bool:
    print("== publisher ==")
    result = subprocess.run(
        [sys.executable, str(TOOLS_DIR / "publish_thunderstore.py"), "--self-test"],
        cwd=REPO_ROOT,
    )
    return result.returncode == 0


STAGES = {"lint": stage_lint, "icon": stage_icon, "spec": stage_spec,
          "release": stage_release, "thunderstore": stage_thunderstore,
          "installer": stage_installer, "publish": stage_publish}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", choices=sorted(STAGES), help="run a single stage")
    args = parser.parse_args()

    selected = [args.only] if args.only else list(STAGES)
    results = {}
    for name in selected:
        try:
            results[name] = STAGES[name]()
        except (build_release.BuildError, build_thunderstore.PackageError) as exc:
            # A source tree that cannot even be packaged (for example a version
            # bump that has not reached packaging/INSTALL.txt yet) must print a
            # readable FAIL for the stage, not a Python traceback.
            print(f"FAIL the {name} stage aborted: {exc}")
            results[name] = False
        print()
        if not results[name]:
            break

    summary = ", ".join(f"{name}={'ok' if ok else 'FAIL'}" for name, ok in results.items())
    print(summary)
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
