"""Update the UI embedded in each independently installable Forever addon."""
from pathlib import Path
import argparse

root = Path(__file__).resolve().parents[1]
source = root / "ForeverProfit" / "SuiteUI.lua"

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    check = parser.parse_args().check
    content = source.read_text(encoding="utf-8")
    for toc in sorted(root.glob("Forever*/*.toc")):
        target = toc.parent / source.name
        if target.is_file() and target.read_text(encoding="utf-8") == content:
            continue
        if check:
            raise SystemExit(f"Run tools/sync_suite_ui.py to refresh {target}")
        target.write_text(content, encoding="utf-8")
