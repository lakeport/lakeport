#!/usr/bin/env python3
"""Capture primary-source package candidates; never equate downloads with users."""
import argparse
import datetime
import hashlib
import json
from pathlib import Path
import urllib.request

SOURCES = {
    "rn-native": "https://reactnative.directory/api/libraries?order=downloads&direction=descending&hasNativeCode=true&limit=100",
    "capacitor": "https://registry.npmjs.org/-/v1/search?text=keywords:capacitor&size=250",
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--cached-input", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    records, sources = [], []
    for source, url in SOURCES.items():
        if args.cached_input:
            raw = (args.cached_input / (source + ".json")).read_bytes()
        else:
            with urllib.request.urlopen(url, timeout=60) as response:
                raw = response.read()
        data = json.loads(raw)
        (args.output / (source + ".json")).write_bytes(raw)
        sources.append({"id": source, "url": url, "sha256": hashlib.sha256(raw).hexdigest(),
                        "reported_total": data["total"], "cached_input": bool(args.cached_input)})
        if source == "rn-native":
            for item in data["libraries"]:
                records.append({"ecosystem": "React Native/Expo", "name": item["npmPkg"],
                    "weekly_downloads": item.get("npm", {}).get("weekDownloads"),
                    "version": item.get("npm", {}).get("latestRelease"),
                    "source": source, "url": item["githubUrl"],
                    "description": item.get("github", {}).get("description", ""),
                    "platforms_reported_by_directory": [p for p in ("android", "ios", "web", "macos", "windows") if item.get(p)],
                    "license": item.get("github", {}).get("license", {}).get("spdxId")})
        else:
            for item in data["objects"]:
                package = item["package"]
                records.append({"ecosystem": "Capacitor search candidates", "name": package["name"],
                    "weekly_downloads": item.get("downloads", {}).get("weekly"),
                    "version": package["version"], "source": source,
                    "url": package.get("links", {}).get("repository", package["links"]["npm"]),
                    "description": package.get("description", ""), "license": package.get("license")})
    identities = [(r["ecosystem"], r["name"]) for r in records]
    if len(set(identities)) != len(identities):
        raise ValueError("Duplicate package identities within a source")
    if any(r["weekly_downloads"] is not None and
           (not isinstance(r["weekly_downloads"], int) or r["weekly_downloads"] < 0) for r in records):
        raise ValueError("Invalid download count")
    payload = {"schema": "lakeport.package-catalog/v1",
        "normalized_at_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "limitations": ["Candidate set, not an exhaustive global ranking.",
            "RN candidate selection is first 100 native-code entries sorted by source downloads.",
            "Capacitor candidate selection is first 250 keyword search results, ranked by relevance upstream.",
            "Weekly counts are source-reported snapshots, not unique users or confirmed identical time windows.",
            "Includes transitive dependencies, framework internals and tooling; relevance requires review.",
            "Directory platform flags and package metadata are upstream claims, not Lakeport verification."],
        "sources": sources, "packages": records}
    (args.output / "catalog.json").write_text(json.dumps(payload, indent=2) + "\n")
    lines = ["# Package popularity snapshot", "", "Generated from `catalog.json`; see its scope and limitations.", ""]
    for ecosystem in ("React Native/Expo", "Capacitor search candidates"):
        lines += ["## " + ecosystem, "", "| Package | Source-reported weekly downloads | Version |", "| --- | ---: | --- |"]
        for r in sorted((r for r in records if r["ecosystem"] == ecosystem),
                        key=lambda r: r["weekly_downloads"] if r["weekly_downloads"] is not None else -1, reverse=True):
            count = f'{r["weekly_downloads"]:,}' if r["weekly_downloads"] is not None else "unknown"
            lines.append(f'| [{r["name"]}]({r["url"]}) | {count} | {r["version"]} |')
        lines.append("")
    (args.output / "rankings.md").write_text("\n".join(lines))
    print(f"Captured {len(records)} candidates across {len(sources)} sources in {args.output}")


if __name__ == "__main__":
    main()
