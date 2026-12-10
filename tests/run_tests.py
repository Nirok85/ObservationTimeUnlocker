#!/usr/bin/env python3
"""Local gate for ObservationTimeUnlocker: lint, behaviour spec, release, Thunderstore.

    python tests/run_tests.py                       # everything
    python tests/run_tests.py --only spec           # one stage
    python tests/run_tests.py --only thunderstore   # lint | spec | release | thunderstore

Requires lupa (see tools/requirements.txt) for the behaviour spec and Pillow only
when regenerating the icon (tools/make_icon.py).
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = REPO_ROOT / "tools"
SCRIPTS_DIR = REPO_ROOT / "Mod" / "ObservationTimeUnlocker" / "Scripts"

sys.path.insert(0, str(TOOLS_DIR))

import build_release  # noqa: E402  (path set up above)
import build_thunderstore  # noqa: E402


def stage_lint() -> bool:
    import subprocess

    print("== lint ==")
    result = subprocess.run([sys.executable, str(TOOLS_DIR / "lint_lua.py")], cwd=REPO_ROOT)
    return result.returncode == 0


def stage_spec() -> bool:
    print("== behaviour spec ==")
    from lupa import LuaRuntime

    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((REPO_ROOT / "tests" / "mock_ue4ss.lua").read_text(encoding="utf-8"))
    lua.globals().OTU_MAIN = str(SCRIPTS_DIR / "main.lua")
    lua.execute((REPO_ROOT / "tests" / "spec.lua").read_text(encoding="utf-8"))

    passed = int(lua.globals().HARNESS_PASSED or 0)
    failed = int(lua.globals().HARNESS_FAILED or 0)
    print(f"\n{passed} passed, {failed} failed")
    return failed == 0 and passed > 0


def stage_release() -> bool:
    print("== release archive ==")
    problems: list[str] = []
    with tempfile.TemporaryDirectory() as temporary:
        first = build_release.build(Path(temporary) / "a")
        second = build_release.build(Path(temporary) / "b")

        if first.read_bytes() != second.read_bytes():
            problems.append("the archive is not reproducible: two builds differ")

        with zipfile.ZipFile(first) as archive:
            installed = [f"ObservationTimeUnlocker/{name}" for name in build_release.SHIPPED_FILES]
            expected = sorted(installed + [build_release.INSTRUCTIONS_NAME])
            if sorted(archive.namelist()) != expected:
                problems.append(f"unexpected archive layout: {sorted(archive.namelist())}")

            for name in build_release.SHIPPED_FILES:
                entry = f"ObservationTimeUnlocker/{name}"
                if entry not in archive.namelist():
                    continue
                shipped = archive.read(entry)
                source = (REPO_ROOT / "Mod" / "ObservationTimeUnlocker" / name).read_bytes()
                if shipped != source:
                    problems.append(f"archived {name} differs from the source file")

            if archive.read("ObservationTimeUnlocker/enabled.txt").strip():
                problems.append("enabled.txt in the archive is not empty")

            instructions = archive.read(build_release.INSTRUCTIONS_NAME)
            if instructions != (REPO_ROOT / "packaging" / "INSTALL.txt").read_bytes():
                problems.append("INSTALL.txt in the archive differs from packaging/INSTALL.txt")
            if b"ObservationTimeUnlocker : 1" not in instructions:
                problems.append("INSTALL.txt does not mention the mods.txt entry")

        problems.extend(build_release.check(Path(temporary) / "a"))

        sums = Path(temporary) / "a" / "SHA256SUMS.txt"
        if not sums.is_file() or len(sums.read_text(encoding="utf-8").splitlines()) != (
            len(build_release.SHIPPED_FILES) + 2  # + INSTALL.txt + the archive itself
        ):
            problems.append("SHA256SUMS.txt is missing entries")
        else:
            print(sums.read_text(encoding="utf-8").strip().splitlines()[0])

        print(f"archive: {first.name} ({first.stat().st_size} bytes)")

    for problem in problems:
        print(f"FAIL {problem}")
    return not problems


def stage_thunderstore() -> bool:
    print("== thunderstore package ==")
    problems: list[str] = []
    with tempfile.TemporaryDirectory() as temporary:
        first = build_thunderstore.build(Path(temporary) / "a")
        second = build_thunderstore.build(Path(temporary) / "b")
        if first.read_bytes() != second.read_bytes():
            problems.append("the Thunderstore package is not reproducible")

        expected = sorted(
            list(build_thunderstore.ROOT_FILES)
            + [f"ObservationTimeUnlocker/{name}" for name in build_release.SHIPPED_FILES]
        )
        with zipfile.ZipFile(first) as archive:
            if sorted(archive.namelist()) != expected:
                problems.append(f"unexpected Thunderstore layout: {sorted(archive.namelist())}")

            manifest = json.loads(archive.read("manifest.json"))
            version = build_release.read_version()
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

        problems.extend(build_thunderstore.check(Path(temporary) / "a"))
        print(f"archive: {first.name} ({first.stat().st_size} bytes)")

    for problem in problems:
        print(f"FAIL {problem}")
    return not problems


STAGES = {"lint": stage_lint, "spec": stage_spec, "release": stage_release,
          "thunderstore": stage_thunderstore}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--only", choices=sorted(STAGES), help="run a single stage")
    args = parser.parse_args()

    selected = [args.only] if args.only else list(STAGES)
    results = {}
    for name in selected:
        results[name] = STAGES[name]()
        print()
        if not results[name]:
            break

    summary = ", ".join(f"{name}={'ok' if ok else 'FAIL'}" for name, ok in results.items())
    print(summary)
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
