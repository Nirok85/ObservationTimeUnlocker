#!/usr/bin/env python3
"""Publish the ObservationTimeUnlocker package to Thunderstore.

The package is sent in one ``multipart/form-data`` request to
``/api/experimental/submission/upload/``: a ``metadata`` field (JSON) and the
``file`` field (the package zip). That one-shot endpoint is used deliberately:
the alternative multi-step usermedia flow hands out presigned DigitalOcean Spaces
URLs, and Spaces is unreachable from some networks (the connection is reset or
times out), which makes publishing impossible there. The one-shot endpoint uploads
through thunderstore.io itself.

The token is read from an environment variable (never from an argument, so it stays
out of shell history and process listings):

    $env:THUNDERSTORE_TOKEN = '<your token>'
    python tools/publish_thunderstore.py --namespace <Team> --yes

Without --yes the script validates the package, looks up whether the version is
already published and prints exactly what it would send, including a follow-up
command built from the same effective options (community, file, token source,
category) so copying it cannot silently change the target.

The duplicate-version pre-check uses the authoritative package lookup
``/api/experimental/package/<namespace>/<name>/``. A 404 means "not published";
a 200 gives the published version list (the live endpoint returns it as
``latest.version_number``, the documented shape as ``versions[].version_number``;
both are read). Anything else (network error, unexpected shape, bad JSON) is
reported as ``unknown`` and is never mistaken for a first upload.

The package bytes are read once into memory, validated, hashed and uploaded from
that single buffer, so the reviewed SHA-256 always describes what the server gets.

    python tools/publish_thunderstore.py --self-test   # offline checks, no network

Token: https://thunderstore.io/settings/tokens/
Community: https://thunderstore.io/c/meccha-chameleon/
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import io
import json
import os
import sys
import tempfile
import urllib.error
import urllib.request
import uuid
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_thunderstore  # noqa: E402

UPLOAD_URL = "https://thunderstore.io/api/experimental/submission/upload/"
PACKAGE_LOOKUP_URL = "https://thunderstore.io/api/experimental/package/{namespace}/{name}/"
COMMUNITY_DEFAULT = "meccha-chameleon"
CATEGORY_DEFAULT = "mods"
PACKAGE_NAME = "ObservationTimeUnlocker"
USER_AGENT = ("ObservationTimeUnlocker-publisher/1.2 "
              "(+https://github.com/Nirok85/ObservationTimeUnlocker)")


def request(url: str, *, data: bytes | None = None, headers: dict | None = None,
            method: str = "GET"):
    req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    return urllib.request.urlopen(req, timeout=300)


def _version_numbers(document: dict) -> list[str]:
    """Version numbers from an authoritative package document.

    The documented shape carries ``versions: [{version_number: ...}, ...]``. The
    live ``/api/experimental/package/<ns>/<name>/`` endpoint answers with the
    package summary instead, where only ``latest.version_number`` is present, so
    both shapes are accepted. A 200 response that carries neither is an
    unexpected shape: raise TypeError and let the caller report ``unknown``
    rather than guessing.
    """
    versions = document.get("versions")
    if versions is not None:
        if not isinstance(versions, list) or not versions:
            raise TypeError("'versions' is not a non-empty list")
        numbers: list[str] = []
        for entry in versions:
            if not isinstance(entry, dict):
                raise TypeError("a 'versions' entry is not an object")
            number = entry.get("version_number")
            if not isinstance(number, str) or not number:
                raise TypeError("a 'versions' entry has no 'version_number' string")
            numbers.append(number)
        return numbers

    latest = document.get("latest")
    if isinstance(latest, dict):
        number = latest.get("version_number")
        if isinstance(number, str) and number:
            return [number]
    raise TypeError("response has neither a 'versions' list nor a 'latest' version")


def published_versions(namespace: str) -> tuple[list[str] | None, str]:
    """Published versions of the target package, from the authoritative lookup.

    Returns ``(versions, "")`` only when the server answered 200 with a readable
    version list (or the current API's ``latest`` version) or 404, which means
    the package does not exist yet. Returns ``(None, reason)`` for every other
    outcome - a failed pre-check must never be reported as "first upload"
    (OTU-19).
    """
    url = PACKAGE_LOOKUP_URL.format(namespace=namespace, name=PACKAGE_NAME)
    try:
        with request(url, headers={"User-Agent": USER_AGENT}) as response:
            body = response.read()
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return [], ""
        detail = ""
        try:
            detail = exc.read().decode("utf-8", "replace").strip()
        except Exception:  # noqa: BLE001 - the HTTP code is already the useful part
            pass
        return None, f"HTTP {exc.code}: {detail[:200]}"
    except Exception as exc:  # noqa: BLE001 - a failed pre-check must not crash the dry run
        return None, f"{type(exc).__name__}: {exc}"

    try:
        document = json.loads(body)
    except (json.JSONDecodeError, UnicodeDecodeError) as exc:
        return None, f"invalid JSON: {exc}"

    # Whole traversal is guarded: a changed/error response shape used to escape
    # here as AttributeError ({"results": []} was enough).
    try:
        if not isinstance(document, dict):
            raise TypeError("response is not a JSON object")
        numbers = _version_numbers(document)
    except TypeError as exc:
        return None, f"unexpected response shape: {exc}"
    return numbers, ""


def resolve_category(community: str, explicit: str | None) -> str | None:
    """The community category to claim in the upload metadata.

    Only the default community's ``mods`` category is known to exist. For any
    other community the category must be chosen explicitly: guessing one can make
    a valid package fail server-side validation (OTU-21).
    """
    if explicit:
        return explicit
    if community == COMMUNITY_DEFAULT:
        return CATEGORY_DEFAULT
    return None


def build_metadata(namespace: str, community: str, category: str | None) -> dict:
    metadata = {
        "author_name": namespace,
        "categories": [],
        "communities": [community],
        "has_nsfw_content": False,
    }
    metadata["community_categories"] = {community: [category]} if category else {}
    return metadata


def quote_ps(value: str) -> str:
    """PowerShell single-quoted literal: embedded quotes are doubled."""
    return "'" + value.replace("'", "''") + "'"


def follow_up_command(*, namespace: str, community: str, package_file: Path | None,
                      token_env: str, token_file: Path | None,
                      category: str | None) -> str:
    """The exact --yes command for the dry run's effective options (OTU-16).

    Built from the options this run actually used, so running it cannot silently
    switch community, rebuild a different archive or use another token source.
    Credentials are never included, only the environment variable name or the
    token-file path.
    """
    parts = [
        "python", "tools/publish_thunderstore.py",
        "--namespace", quote_ps(namespace),
        "--community", quote_ps(community),
    ]
    if package_file is not None:
        parts += ["--file", quote_ps(str(package_file))]
    if token_file is not None:
        parts += ["--token-file", quote_ps(str(token_file))]
    else:
        parts += ["--token-env", quote_ps(token_env)]
    if category:
        parts += ["--category", quote_ps(category)]
    parts.append("--yes")
    return " ".join(parts)


def build_multipart(metadata: dict, filename: str, payload: bytes) -> tuple[bytes, str]:
    """Assemble the request body from the already-read package bytes."""
    boundary = f"----ObservationTimeUnlocker{uuid.uuid4().hex}"
    chunks: list[bytes] = [
        (f'--{boundary}\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n'
         f"{json.dumps(metadata)}\r\n").encode("utf-8"),
        (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; '
         f'filename="{filename}"\r\nContent-Type: application/zip\r\n\r\n').encode("utf-8"),
        payload,
        b"\r\n",
        f"--{boundary}--\r\n".encode("utf-8"),
    ]
    return b"".join(chunks), boundary


def upload(*, filename: str, payload: bytes, namespace: str, community: str,
           category: str | None, token: str) -> dict:
    metadata = build_metadata(namespace, community, category)
    body, boundary = build_multipart(metadata, filename, payload)
    req = urllib.request.Request(
        UPLOAD_URL,
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": f"multipart/form-data; boundary={boundary}",
            "User-Agent": USER_AGENT,
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=300) as response:
            text = response.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")
        raise RuntimeError(f"upload rejected: HTTP {exc.code}\n{detail[:1500]}")
    except urllib.error.URLError as exc:
        raise RuntimeError(f"upload failed: {exc.reason}")
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        raise RuntimeError(f"upload returned a non-JSON response: {text[:1200]}")


# ---------------------------------------------------------------------------
# Self-test: no network, no upload, no dist/ writes.
# ---------------------------------------------------------------------------

class _FakeResponse:
    def __init__(self, body: bytes) -> None:
        self._body = body

    def read(self, *_args) -> bytes:
        return self._body

    def __enter__(self) -> "_FakeResponse":
        return self

    def __exit__(self, *_exc) -> bool:
        return False


def _fake_request(result):
    """Build a ``request()`` replacement that returns ``result`` or raises it."""
    def fake(url: str, *, data: bytes | None = None, headers: dict | None = None,
             method: str = "GET"):
        if isinstance(result, Exception):
            raise result
        return _FakeResponse(result)
    return fake


@contextlib.contextmanager
def _stub_request(fake):
    original = globals()["request"]
    globals()["request"] = fake
    try:
        yield
    finally:
        globals()["request"] = original


def _http_error(code: int) -> urllib.error.HTTPError:
    return urllib.error.HTTPError(
        "https://thunderstore.io/stub", code, f"stub {code}", None, None)


def _capture(argv: list[str]) -> tuple[int, str]:
    buffer = io.StringIO()
    with contextlib.redirect_stdout(buffer):
        code = main(argv)
    return code, buffer.getvalue()


def run_self_test() -> int:
    """Offline regression checks for the publisher's lookup, plan and metadata."""
    passed = 0
    failed = 0

    def check(name: str, condition: bool, detail: str = "") -> None:
        nonlocal passed, failed
        if condition:
            passed += 1
            print(f"PASS {name}")
        else:
            failed += 1
            print(f"FAIL {name}" + (f": {detail}" if detail else ""))

    def lookup(result):
        with _stub_request(_fake_request(result)):
            return published_versions("GoodTeam")

    # 1. Authoritative lookup results.
    versions, reason = lookup(_http_error(404))
    check("404 means the package is not published", versions == [] and reason == "",
          f"got {versions!r}, {reason!r}")

    body = json.dumps({"versions": [{"version_number": "1.0.0"},
                                    {"version_number": "1.0.1"}]}).encode()
    versions, reason = lookup(body)
    check("200 versions are read from the authoritative lookup",
          versions == ["1.0.0", "1.0.1"] and reason == "", f"got {versions!r}, {reason!r}")

    latest_body = json.dumps({"namespace": "goodteam", "name": PACKAGE_NAME,
                              "latest": {"version_number": "1.0.0"}}).encode()
    versions, reason = lookup(latest_body)
    check("200 with the live endpoint's 'latest' shape is read too",
          versions == ["1.0.0"] and reason == "", f"got {versions!r}, {reason!r}")

    versions, reason = lookup(json.dumps({"versions": []}).encode())
    check("200 without any readable version is unknown", versions is None and bool(reason),
          f"got {versions!r}, {reason!r}")

    versions, reason = lookup(json.dumps({"results": []}).encode())
    check("unexpected shape is unknown, never 'first upload'",
          versions is None and bool(reason), f"got {versions!r}, {reason!r}")

    versions, reason = lookup(b"<html>not json</html>")
    check("invalid JSON is unknown", versions is None and bool(reason),
          f"got {versions!r}, {reason!r}")

    versions, reason = lookup(json.dumps([]).encode())
    check("non-object document is unknown", versions is None and bool(reason),
          f"got {versions!r}, {reason!r}")

    versions, reason = lookup(json.dumps({"versions": [{}]}).encode())
    check("version entry without version_number is unknown",
          versions is None and bool(reason), f"got {versions!r}, {reason!r}")

    versions, reason = lookup(urllib.error.URLError("network down"))
    check("network error is unknown", versions is None and bool(reason),
          f"got {versions!r}, {reason!r}")

    versions, reason = lookup(_http_error(500))
    check("HTTP 500 is unknown", versions is None and bool(reason),
          f"got {versions!r}, {reason!r}")

    # 2. Safe PowerShell quoting and the follow-up command.
    check("PowerShell quoting doubles embedded quotes",
          quote_ps("it's a dir") == "'it''s a dir'", quote_ps("it's a dir"))

    package_path = Path("C:/tmp dir/it's.zip")
    token_path = Path("C:/secret's token.txt")
    command = follow_up_command(
        namespace="GoodTeam",
        community="other-community",
        package_file=package_path,
        token_env="THUNDERSTORE_TOKEN",
        token_file=token_path,
        category=CATEGORY_DEFAULT,
    )
    check("follow-up command keeps the effective community",
          "--community 'other-community'" in command, command)
    check("follow-up command keeps the effective file",
          f"--file {quote_ps(str(package_path))}" in command, command)
    check("follow-up command keeps the token-file source",
          f"--token-file {quote_ps(str(token_path))}" in command, command)
    check("follow-up command keeps the category",
          "--category 'mods'" in command, command)
    check("follow-up command ends with --yes", command.endswith(" --yes"), command)

    env_command = follow_up_command(
        namespace="GoodTeam", community=COMMUNITY_DEFAULT, package_file=None,
        token_env="MY_TS_TOKEN", token_file=None, category=None)
    check("follow-up command keeps a custom token env name",
          "--token-env 'MY_TS_TOKEN'" in env_command, env_command)
    check("follow-up command never carries a token value",
          "<token>" not in env_command and "Bearer" not in env_command, env_command)

    # 3. Category handling.
    check("default community defaults to the mods category",
          resolve_category(COMMUNITY_DEFAULT, None) == "mods")
    check("arbitrary community claims no category unless asked",
          resolve_category("other-community", None) is None)
    check("explicit category is respected",
          resolve_category("other-community", "skins") == "skins")
    check("metadata claims the category only for the target community",
          build_metadata("GoodTeam", "other-community", "skins")["community_categories"]
          == {"other-community": ["skins"]})
    check("metadata claims nothing when no category is chosen",
          build_metadata("GoodTeam", "other-community", None)["community_categories"] == {})

    # 4. One-buffer validation.
    check("check_bytes rejects non-zip bytes",
          bool(build_thunderstore.check_bytes(b"not a zip")),
          "non-zip payload passed validation")

    # 5. End-to-end dry run against a real package built in a temp dir.
    try:
        with tempfile.TemporaryDirectory() as temporary:
            package = build_thunderstore.build(Path(temporary))
            payload = package.read_bytes()
            valid = build_thunderstore.check_bytes(payload) == []
            check("the built package passes check_bytes", valid,
                  "the package failed its own byte validation")
            if valid:
                with _stub_request(_fake_request(_http_error(404))):
                    code, output = _capture([
                        "--namespace", "GoodTeam",
                        "--community", "other-community",
                        "--category", "skins",
                        "--file", str(package),
                        "--token-env", "MY_TS_TOKEN",
                    ])
                check("dry run succeeds with a valid --file", code == 0, f"exit {code}")
                check("dry run reports a first upload for a 404",
                      "first upload" in output, output)
                check("dry run prints the effective follow-up command",
                      "--file " in output and "--community 'other-community'" in output
                      and "--category 'skins'" in output
                      and "--token-env 'MY_TS_TOKEN'" in output, output)
                check("dry run never prints a token value",
                      "$env:MY_TS_TOKEN = \"<token>\";" in output, output)

                with _stub_request(_fake_request(_http_error(404))):
                    code, output = _capture([
                        "--namespace", "GoodTeam", "--file", str(package)])
                check("dry run without --yes stops before upload",
                      code == 0 and "Dry run. Nothing was uploaded." in output, output)

                body = json.dumps({"versions": [{"version_number": build_thunderstore.build_release.read_version()}]}).encode()
                with _stub_request(_fake_request(body)):
                    code, output = _capture([
                        "--namespace", "GoodTeam", "--file", str(package)])
                check("already-published version aborts the plan", code == 1,
                      f"exit {code}")
                check("already-published version is named in the output",
                      "already published" in output, output)

                with _stub_request(_fake_request(json.dumps({"results": []}).encode())):
                    code, output = _capture([
                        "--namespace", "GoodTeam", "--file", str(package)])
                check("unknown pre-check keeps the dry run alive", code == 0,
                      f"exit {code}")
                check("unknown pre-check is not reported as a first upload",
                      "unknown" in output and "first upload" not in output, output)
    except (build_thunderstore.PackageError, build_thunderstore.build_release.BuildError) as exc:
        check("the package can be built for the self-test", False, str(exc))

    print(f"\nself-test: {passed} passed, {failed} failed")
    return 0 if failed == 0 else 1


# ---------------------------------------------------------------------------
# Command line.
# ---------------------------------------------------------------------------

def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Publish the package to Thunderstore.")
    parser.add_argument("--namespace",
                        help="your Thunderstore team name (the part before -ObservationTimeUnlocker)")
    parser.add_argument("--community", default=COMMUNITY_DEFAULT,
                        help=f"target community slug (default: {COMMUNITY_DEFAULT})")
    parser.add_argument("--category", help="community category (default: mods for the default "
                                           "community; required to claim one elsewhere)")
    parser.add_argument("--file", type=Path, help="package zip (default: build it)")
    parser.add_argument("--token-env", default="THUNDERSTORE_TOKEN")
    parser.add_argument("--token-file", type=Path,
                        help="file containing the token; read once, never printed")
    parser.add_argument("--yes", action="store_true", help="actually upload")
    parser.add_argument("--self-test", action="store_true",
                        help="run offline publisher checks (no network, no upload)")
    args = parser.parse_args(argv)

    if args.self_test:
        return run_self_test()
    if not args.namespace:
        parser.error("--namespace is required unless --self-test is used")

    version = build_thunderstore.build_release.read_version()
    package_name = f"{PACKAGE_NAME}-{version}.zip"
    try:
        if args.file:
            # --file uploads exactly this archive, so validate exactly this archive.
            expected_name = build_thunderstore.archive_path(version, args.file.parent).name
            if args.file.name != expected_name:
                print(f"FAIL --file must be named {expected_name} for version {version}, "
                      f"got {args.file.name!r}")
                return 1
            if not args.file.is_file():
                print(f"FAIL package not found: {args.file}")
                return 1
            package = args.file
        else:
            package = build_thunderstore.build()
    except (build_thunderstore.PackageError, build_thunderstore.build_release.BuildError) as exc:
        print(f"FAIL {exc}")
        return 1

    # One immutable snapshot: validate, hash and upload these exact bytes (OTU-21).
    payload = package.read_bytes()
    try:
        problems = build_thunderstore.check_bytes(payload)
    except (build_thunderstore.PackageError, build_thunderstore.build_release.BuildError) as exc:
        problems = [str(exc)]
    if problems:
        for problem in problems:
            print(f"FAIL {problem}")
        return 1
    digest = hashlib.sha256(payload).hexdigest()

    manifest = json.loads(
        (REPO_ROOT / "packaging" / "thunderstore" / "manifest.json").read_text(encoding="utf-8")
    )
    category = resolve_category(args.community, args.category)

    print(f"package   : {package.name} ({len(payload)} bytes)")
    print(f"sha256    : {digest}")
    print(f"name      : {manifest['name']}")
    print(f"version   : {manifest['version_number']}")
    print(f"namespace : {args.namespace}")
    print(f"community : {args.community}")
    print(f"category  : {category}" if category else
          f"category  : (none; pass --category to claim a category in {args.community!r})")
    print(f"endpoint  : {UPLOAD_URL}")

    published, precheck_error = published_versions(args.namespace)
    if published is None:
        print(f"published : unknown (pre-check failed: {precheck_error})")
        if args.yes:
            print("WARNING the published-version pre-check failed; uploading anyway because "
                  "--yes was passed. Thunderstore will reject the upload if this version "
                  "already exists.")
    elif published:
        print(f"published : {', '.join(sorted(published))}")
        if version in published:
            print(f"FAIL version {version} is already published for {args.namespace}-{PACKAGE_NAME}; "
                  "bump the version before uploading")
            return 1
    else:
        print("published : none detected (first upload)")

    command = follow_up_command(
        namespace=args.namespace,
        community=args.community,
        package_file=package if args.file else None,
        token_env=args.token_env,
        token_file=args.token_file,
        category=category if args.category else None,
    )
    if not args.yes:
        print("\nDry run. Nothing was uploaded. Add --yes to send the package.")
        if args.token_file:
            print(f"PowerShell: {command}")
        else:
            print(f'PowerShell: $env:{args.token_env} = "<token>"; {command}')
        return 0

    if args.token_file:
        try:
            token = args.token_file.read_text(encoding="utf-8").strip()
        except OSError as exc:
            print(f"FAIL cannot read token file {args.token_file}: {exc}")
            return 1
        if not token:
            print(f"FAIL token file {args.token_file} is empty")
            return 1
    else:
        token = os.environ.get(args.token_env, "").strip()
    if not token:
        print(f"FAIL no token: set {args.token_env} or pass --token-file. "
              "Create one at https://thunderstore.io/settings/tokens/")
        return 1

    try:
        result = upload(
            filename=package_name,
            payload=payload,
            namespace=args.namespace,
            community=args.community,
            category=category,
            token=token,
        )
    except RuntimeError as exc:
        print(f"FAIL {exc}")
        return 1

    print("HTTP      : ok")
    print(json.dumps(result, indent=1)[:1500])
    if result.get("full_name"):
        print(f"\nPublished: https://thunderstore.io/c/{args.community}/"
              f"p/{args.namespace}/{PACKAGE_NAME}/")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
