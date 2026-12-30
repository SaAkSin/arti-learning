"""Puts the archives of build/onnxruntime into the releases that arti.json names, when they are not there yet.

.github/workflows/libraries.yml runs this. It needs gh. What is there already never changes: this only checks that it
is what arti.json says.
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import tarfile
import tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
ARCHIVES = os.path.join(ROOT, "build", "onnxruntime")
NOTES = os.path.join(ROOT, "scripts", "onnxruntime-release.md")
REPOSITORY = os.environ["GITHUB_REPOSITORY"]


def gh(*options):
    return subprocess.run(["gh", *options, "--repo", REPOSITORY], check=True, capture_output=True, text=True).stdout


def hash_of(archive):
    """As arti counts it: the hash of a list with the hash of every file"""
    lines = []
    with tarfile.open(archive) as source:
        for item in source:
            if not item.isfile() or "/" in item.name:
                sys.exit(f"{archive}: {item.name} is no file.")
            lines.append((item.name.encode(), hashlib.sha256(source.extractfile(item).read()).hexdigest()))
    text = b"".join(digest.encode() + b"  " + name + b"\n" for name, digest in sorted(lines))
    return "sha256:" + hashlib.sha256(text).hexdigest()


def check(archive, expected):
    found = hash_of(archive)
    if found != expected:
        sys.exit(f"{archive} has the hash {found}, and arti.json says {expected}.")


def main():
    with open(os.path.join(ROOT, "arti.json"), encoding="utf-8") as source:
        libraries = json.load(source)["libraries"]
    wanted = {}
    for library in libraries:
        for entry in library["files"].values():
            address = re.fullmatch(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/([\w.-]+)", entry["url"])
            if not address or address[1].lower() != REPOSITORY.lower():
                sys.exit(f"{entry['url']} is no file of a release of {REPOSITORY}.")
            wanted.setdefault(address[2], {})[address[3]] = entry["hash"]

    releases = {item["tagName"] for item in json.loads(gh("release", "list", "--limit", "1000", "--json", "tagName"))}
    for tag, files in wanted.items():
        there = set()
        if tag in releases:
            there = {item["name"] for item in json.loads(gh("release", "view", tag, "--json", "assets"))["assets"]}
        for name in sorted(there & files.keys()):
            with tempfile.TemporaryDirectory() as target:
                gh("release", "download", tag, "--pattern", name, "--dir", target)
                check(os.path.join(target, name), files[name])
            print(f"{tag}/{name} is there and right.")
        missing = [os.path.join(ARCHIVES, name) for name in sorted(files.keys() - there)]
        if not missing:
            continue
        for archive in missing:
            check(archive, files[os.path.basename(archive)])
        if tag in releases:
            gh("release", "upload", tag, *missing)
        else:
            gh("release", "create", tag, *missing, "--target", os.environ["GITHUB_SHA"], "--latest=false",
               "--title", tag.replace("onnxruntime-", "ONNX Runtime "), "--notes-file", NOTES)
        for archive in missing:
            print(f"{tag}/{os.path.basename(archive)} is new.")


try:
    main()
except subprocess.CalledProcessError as error:
    sys.exit(f"gh: {error.stderr.strip()}")
