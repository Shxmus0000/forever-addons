"""Regenerate item exclusions from a locally downloaded Forever ItemSparse CSV.

Usage: python addons/tools/update_disenchant_exclusions.py PATH --build 1.60.1.71037
The CSV comes from https://wago.tools/db2/ItemSparse/csv?build=BUILD.
Only Blizzard item IDs and restriction flags are used; no addon tables are imported.
"""
import argparse
import csv
import hashlib
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
START = "-- BEGIN GENERATED DISENCHANT EXCLUSIONS"
END = "-- END GENERATED DISENCHANT EXCLUSIONS"


def generate(path, build):
    if not re.fullmatch(r"1\.60\.\d+\.\d+", build):
        raise ValueError("Expected a Forever 1.60.x build, not another WoW client")
    raw = path.read_bytes()
    rows = list(csv.DictReader(raw.decode("utf-8-sig").splitlines()))
    required = {"ID", "Flags_0", "Flags_3"}
    if not rows or not required <= rows[0].keys():
        raise ValueError("Missing ItemSparse ID or restriction-flag columns")
    ids = sorted({int(r["ID"]) for r in rows
                  if int(r["Flags_0"]) & (0x8000 | 0x2) or int(r["Flags_3"]) & 0x10000})
    if not {4614, 11288, 19972, 20406, 20407, 20408} <= set(ids):
        raise ValueError("Expected Forever restriction records are missing; inspect the input")
    lines = [START, f"-- Forever {build}: {len(ids)} IDs with No Disenchant, Conjured or Cosmetic flags.",
             f"-- ItemSparse CSV SHA256: {hashlib.sha256(raw).hexdigest()}",
             "-- Rebuild with addons/tools/update_disenchant_exclusions.py; see the guide for provenance.",
             "for _, itemID in ipairs({"]
    for offset in range(0, len(ids), 14):
        lines.append("    " + ", ".join(map(str, ids[offset:offset + 14])) + ",")
    lines += ["}) do excludedItems[itemID] = true end", END]
    source = ROOT / "addons/ForeverProfit/Disenchant.lua"
    original = source.read_text(encoding="utf-8")
    begin, end = original.index(START), original.index(END) + len(END)
    source.write_text(original[:begin] + "\n".join(lines) + original[end:], encoding="utf-8")
    print(f"Generated {len(ids)} client-flag exclusions from {len(rows)} items ({build})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    parser.add_argument("--build", required=True)
    args = parser.parse_args()
    generate(args.csv, args.build)
