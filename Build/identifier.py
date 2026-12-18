#!/usr/bin/env python3
"""Set a unique identifier before signing a fresh checkout with your own team."""
import argparse
from pathlib import Path
import re

base = Path(__file__).resolve().parents[1]
initial = "org.example.voltlane"
paths = [
    "Build/check-signature.py", "Build/macos", "Build/project.py", "Build/renderer-test",
    "Support/Info.plist", "Support/Web/snowflake/return.html",
    "Tests/Callback.mjs", "Tests/Direct.swift", "Tests/UIFleet.swift",
    "VoltLane/Network/Transport.swift", "VoltLane/Panels/Board.swift",
    "VoltLane.xcodeproj/project.pbxproj", "iPhone-aktualisieren.command",
]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("bundle_id", help="Unique, lowercase reverse-DNS identifier. Use the same one on your own devices.")
args = parser.parse_args()
value = args.bundle_id
if not re.fullmatch(r"[a-z][a-z0-9]*(?:\.[a-z][a-z0-9]*){2,5}", value) or len(value) > 90 or "example" in value.split("."):
    parser.error("Use a unique, lowercase reverse-DNS identifier with 3 to 6 components.")
updated = {}
for name in paths:
    f = base / name
    if not f.is_file() or f.is_symlink() or base not in f.resolve().parents:
        parser.error("Expected an unmodified local file at " + name)
    text = f.read_text(encoding="utf-8")
    if initial not in text:
        parser.error("Start from an unmodified checkout. No files updated. Check " + name)
    updated[f] = text.replace(initial, value)
for f, new_text in updated.items():
    f.write_text(new_text, encoding="utf-8")
print("Local identifier and sign-in scheme updated. Keep these changes local.")
