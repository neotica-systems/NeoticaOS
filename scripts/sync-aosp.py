#!/usr/bin/env python3
"""
Shallow, deterministic AOSP source tree syncer.

Clones a pinned AOSP manifest tag from android.googlesource.com and fetches
each project at --depth=1 in parallel with automatic retries, avoiding legacy
`repo` / Python 2 compatibility issues on modern CI runners.
"""
import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

DEFAULT_MANIFEST_URL = "https://android.googlesource.com/platform/manifest"
DEFAULT_MANIFEST_TAG = "android-1.6_r2_"
DEFAULT_AOSP_BASE = "https://android.googlesource.com"


def run_cmd(cmd, cwd=None):
    return subprocess.run(
        cmd,
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )


def fetch_manifest(manifest_dir: str, url: str, tag: str) -> str:
    tag_marker = os.path.join(manifest_dir, ".manifest-tag")
    xml_path = os.path.join(manifest_dir, "default.xml")
    if os.path.isdir(os.path.join(manifest_dir, ".git")) and os.path.isfile(xml_path):
        if os.path.isfile(tag_marker):
            with open(tag_marker, "r", encoding="utf-8") as f:
                if f.read().strip() == f"{url}@{tag}":
                    return xml_path
        shutil.rmtree(manifest_dir, ignore_errors=True)

    os.makedirs(os.path.dirname(manifest_dir), exist_ok=True)
    for attempt in range(1, 5):
        shutil.rmtree(manifest_dir, ignore_errors=True)
        res = run_cmd([
            "git", "clone", "--depth=1", "--branch", tag, "--single-branch",
            "--no-tags", "-q", url, manifest_dir,
        ])
        if res.returncode == 0:
            with open(tag_marker, "w", encoding="utf-8") as f:
                f.write(f"{url}@{tag}\n")
            return xml_path
        print(f"Manifest clone attempt {attempt} failed: {res.stderr.strip()}", file=sys.stderr, flush=True)
        time.sleep(2 * attempt)
    raise RuntimeError(f"Failed to fetch AOSP manifest {url}@{tag}")


def main() -> int:
    ap = argparse.ArgumentParser(description="Sync shallow AOSP tree from manifest tag")
    ap.add_argument("target_dir", help="Destination directory for the AOSP source tree")
    ap.add_argument("--manifest-url", default=DEFAULT_MANIFEST_URL)
    ap.add_argument("--manifest-tag", default=DEFAULT_MANIFEST_TAG)
    ap.add_argument("--aosp-base", default=DEFAULT_AOSP_BASE)
    ap.add_argument("--jobs", "-j", type=int, default=8, help="Parallel git clone workers")
    args = ap.parse_args()

    out_dir = os.path.abspath(args.target_dir)
    os.makedirs(out_dir, exist_ok=True)
    manifest_dir = os.path.join(out_dir, ".neotica-manifest")

    print(f"=== Fetching manifest {args.manifest_url} ({args.manifest_tag}) ===", flush=True)
    xml_path = fetch_manifest(manifest_dir, args.manifest_url, args.manifest_tag)

    tree = ET.parse(xml_path)
    root = tree.getroot()
    default_rev = root.find("default").attrib["revision"].replace("refs/tags/", "")
    projects = root.findall("project")
    print(f"=== Syncing {len(projects)} AOSP projects at {default_rev} into {out_dir} (jobs={args.jobs}) ===", flush=True)

    def sync_project(proj):
        rel_path = proj.attrib["path"]
        repo_name = proj.attrib["name"]
        rev = proj.attrib.get("revision", default_rev).replace("refs/tags/", "")
        dest = os.path.join(out_dir, rel_path)

        if os.path.isdir(os.path.join(dest, ".git")):
            for cf in proj.findall("copyfile"):
                shutil.copy2(os.path.join(dest, cf.attrib["src"]), os.path.join(out_dir, cf.attrib["dest"]))
            return rel_path, "cached"

        os.makedirs(os.path.dirname(dest), exist_ok=True)
        repo_url = f"{args.aosp_base.rstrip('/')}/{repo_name}"
        last_err = ""
        for attempt in range(1, 6):
            if os.path.exists(dest):
                shutil.rmtree(dest, ignore_errors=True)
            res = run_cmd([
                "git", "clone", "--depth=1", "--branch", rev, "--single-branch",
                "--no-tags", "-q", repo_url, dest,
            ])
            if res.returncode == 0:
                for cf in proj.findall("copyfile"):
                    shutil.copy2(os.path.join(dest, cf.attrib["src"]), os.path.join(out_dir, cf.attrib["dest"]))
                return rel_path, "ok"
            last_err = res.stderr.strip()
            time.sleep(2 * attempt)
        return rel_path, f"FAIL: {last_err}"

    t0 = time.time()
    failed = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        for idx, (rel_path, status) in enumerate(pool.map(sync_project, projects), 1):
            if status.startswith("FAIL"):
                failed.append((rel_path, status))
                print(f"[{idx}/{len(projects)}] {rel_path}: {status}", file=sys.stderr, flush=True)
            elif idx % 20 == 0 or idx == len(projects):
                print(f"[{idx}/{len(projects)}] synced ({time.time() - t0:.1f}s)", flush=True)

    if failed:
        print(f"Sync failed for {len(failed)} project(s).", file=sys.stderr)
        return 1

    print(f"=== Sync complete in {time.time() - t0:.1f}s ===", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
