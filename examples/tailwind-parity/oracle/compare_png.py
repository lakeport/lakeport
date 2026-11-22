"""Compare every frozen sample probe against original browser paint.

Native directory: light.png, hover.png, dark.png (640x640 at DPR1).
Browser directory: browser-light.png, browser-hover.png, browser-dark.png
(original 1280x1280 at DPR2). Capture metadata is a separate evidence requirement;
matching dimensions alone do not prove an original screenshot was not resized.
"""
import argparse
import hashlib
import json
from pathlib import Path

from PIL import Image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native-dir", required=True, type=Path)
    parser.add_argument("--browser-dir", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    fixture_path = Path(__file__).with_name("probes.json")
    fixture = json.loads(fixture_path.read_text())
    rows, images = [], []
    for state in fixture["states"]:
        paths = [args.native_dir / f"{state}.png", args.browser_dir / f"browser-{state}.png"]
        scales = [fixture["nativeDpr"], fixture["browserDpr"]]
        opened = []
        for path, scale in zip(paths, scales):
            with Image.open(path) as source:
                expected_size = tuple(size * scale for size in fixture["viewport"])
                if source.size != expected_size:
                    parser.error(f"{path}: expected original {expected_size}, got {source.size}")
                opened.append(source.convert("RGBA"))
                images.append({"path": str(path), "size": list(source.size),
                               "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
        for probe in fixture["probes"]:
            # Probe the centre texel of the specified CSS pixel at each actual DPR.
            samples = [list(image.getpixel(tuple(int((c + 0.5) * scale) for c in probe["css"])))
                       for image, scale in zip(opened, scales)]
            delta = max(abs(a - b) for a, b in zip(*samples))
            rows.append({"state": state, "probe": probe["name"], "css": probe["css"],
                         "nativeRGBA": samples[0], "browserRGBA": samples[1],
                         "maxChannelDelta": delta, "pass": delta <= fixture["maxChannelDelta"]})
    failed = sum(not row["pass"] for row in rows)
    report = {"scope": fixture["scope"], "fixtureSha256": hashlib.sha256(fixture_path.read_bytes()).hexdigest(),
              "fixedTolerance": fixture["maxChannelDelta"], "total": len(rows), "failed": failed,
              "images": images, "probes": rows}
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(f"TAILWIND_PAINT total={len(rows)} failed={failed} tolerance={fixture['maxChannelDelta']}")
    return int(failed != 0)


if __name__ == "__main__":
    raise SystemExit(main())
