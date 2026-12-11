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
    python tools/publish_thunderstore.py --namespace <TeamName> --yes

Without --yes the script validates the package, checks for an existing version and
prints exactly what it would send.

Token: https://thunderstore.io/settings/tokens/
Community: https://thunderstore.io/c/meccha-chameleon/
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request
import uuid
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))

import build_thunderstore  # noqa: E402

UPLOAD_URL = "https://thunderstore.io/api/experimental/submission/upload/"
COMMUNITY_DEFAULT = "meccha-chameleon"
PACKAGE_NAME = "ObservationTimeUnlocker"
USER_AGENT = ("ObservationTimeUnlocker-publisher/1.1 "
              "(+https://github.com/Nirok85/ObservationTimeUnlocker)")


def request(url: str, *, data: bytes | None = None, headers: dict | None = None,
            method: str = "GET"):
    req = urllib.request.Request(url, data=data, method=method, headers=headers or {})
    return urllib.request.urlopen(req, timeout=300)


def existing_versions(community: str, namespace: str) -> list[str]:
    """Versions already published for this package namespace, or [] when unknown."""
    url = f"https://thunderstore.io/c/{community}/api/v1/package/"
    try:
        with request(url, headers={"User-Agent": USER_AGENT}) as response:
            packages = json.loads(response.read())
    except Exception:  # noqa: BLE001 - a failed pre-check must not block the dry run
        return []

    full_name = f"{namespace}-{PACKAGE_NAME}"
    for package in packages:
        if str(package.get("full_name", "")).lower() == full_name.lower():
            return [version["version_number"] for version in package.get("versions", [])]
    return []


def build_multipart(metadata: dict, package: Path) -> tuple[bytes, str]:
    boundary = f"----ObservationTimeUnlocker{uuid.uuid4().hex}"
    chunks: list[bytes] = [
        (f'--{boundary}\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n'
         f"{json.dumps(metadata)}\r\n").encode("utf-8"),
        (f'--{boundary}\r\nContent-Disposition: form-data; name="file"; '
         f'filename="{package.name}"\r\nContent-Type: application/zip\r\n\r\n').encode("utf-8"),
        package.read_bytes(),
        b"\r\n",
        f"--{boundary}--\r\n".encode("utf-8"),
    ]
    return b"".join(chunks), boundary


def upload(package: Path, namespace: str, community: str, token: str) -> dict:
    metadata = {
        "author_name": namespace,
        "categories": [],
        "communities": [community],
        "has_nsfw_content": False,
        "community_categories": {community: ["mods"]},
    }
    body, boundary = build_multipart(metadata, package)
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


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Publish the package to Thunderstore.")
    parser.add_argument("--namespace", required=True,
                        help="your Thunderstore team name (the part before -ObservationTimeUnlocker)")
    parser.add_argument("--community", default=COMMUNITY_DEFAULT)
    parser.add_argument("--file", type=Path, help="package zip (default: build it)")
    parser.add_argument("--token-env", default="THUNDERSTORE_TOKEN")
    parser.add_argument("--token-file", type=Path,
                        help="file containing the token; read once, never printed")
    parser.add_argument("--yes", action="store_true", help="actually upload")
    args = parser.parse_args(argv)

    version = build_thunderstore.build_release.read_version()
    try:
        if args.file:
            package = args.file
            problems = build_thunderstore.check(package.parent) if package.parent.name == "thunderstore" else []
            if problems:
                for problem in problems:
                    print(f"FAIL {problem}")
                return 1
        else:
            package = build_thunderstore.build()
    except (build_thunderstore.PackageError, build_thunderstore.build_release.BuildError) as exc:
        print(f"FAIL {exc}")
        return 1

    payload = package.read_bytes()
    digest = hashlib.sha256(payload).hexdigest()
    manifest = json.loads((REPO_ROOT / "packaging" / "thunderstore" / "manifest.json").read_text(encoding="utf-8"))

    print(f"package   : {package.name} ({len(payload)} bytes)")
    print(f"sha256    : {digest}")
    print(f"name      : {manifest['name']}")
    print(f"version   : {manifest['version_number']}")
    print(f"namespace : {args.namespace}")
    print(f"community : {args.community}")
    print(f"endpoint  : {UPLOAD_URL}")

    published = existing_versions(args.community, args.namespace)
    if published:
        print(f"published : {', '.join(sorted(published))}")
        if version in published:
            print(f"FAIL version {version} is already published for {args.namespace}-{PACKAGE_NAME}; "
                  "bump the version before uploading")
            return 1
    else:
        print("published : none detected (first upload)")

    if not args.yes:
        print("\nDry run. Nothing was uploaded. Add --yes to send the package.")
        print(f'PowerShell: $env:{args.token_env} = "<token>"; '
              f'python tools/publish_thunderstore.py --namespace {args.namespace} --yes')
        return 0

    token = ""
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
        result = upload(package, args.namespace, args.community, token)
    except RuntimeError as exc:
        print(f"FAIL {exc}")
        return 1

    print(f"HTTP      : ok")
    print(json.dumps(result, indent=1)[:1500])
    if result.get("full_name"):
        print(f"\nPublished: https://thunderstore.io/c/{args.community}/"
              f"p/{args.namespace}/{PACKAGE_NAME}/")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
