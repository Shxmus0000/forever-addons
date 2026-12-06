"""Generate the read-only profession index from one Forever client's DB2 CSV exports."""
import argparse
from collections import defaultdict
import csv
import json
from pathlib import Path


def generate(source, output):
    def table(name):
        with (source / (name + ".csv")).open(encoding="utf-8-sig", newline="") as handle:
            yield from csv.DictReader(handle)

    def names(table_name, field):
        return {int(row["ID"]): row[field] for row in table(table_name) if row[field]}

    professions = {int(row["ID"]): (row["DisplayName_lang"], int(row["SpellIconFileID"])) for row in table("SkillLine")
                   if row["CategoryID"] in {"9", "11"} and row["ParentSkillLineID"] == "0"
                   and "[DNT]" not in row["DisplayName_lang"]}
    spells = names("SpellName", "Name_lang")
    categories = names("TradeSkillCategory", "Name_lang")
    items = names("ItemSparse", "Display_lang")
    made = {int(row["SpellID"]): int(row["EffectItemType"]) for row in table("SpellEffect")
            if row["DifficultyID"] == "0" and row["Effect"] == "24" and int(row["EffectItemType"]) > 0}
    materials = {}
    for row in table("SpellReagents"):
        amounts = defaultdict(int)
        for slot in range(8):
            item = int(row[f"Reagent_{slot}"])
            count = int(row[f"ReagentCount_{slot}"])
            if item > 0 and count > 0:
                amounts[item] += count
        if amounts:
            materials[int(row["SpellID"])] = amounts

    books = defaultdict(dict)
    used_items, used_categories = set(), set()
    for row in table("SkillLineAbility"):
        prof, spell, category = (int(row[k]) for k in ("SkillLine", "Spell", "TradeSkillCategoryID"))
        if prof not in professions or spell not in spells:
            continue
        if not category and spell not in materials and spell not in made:
            continue
        if spell in books[prof] and not category:
            continue
        mats = materials.get(spell, {})
        product = made.get(spell, 0)
        used_items.update(mats)
        if product:
            used_items.add(product)
        used_categories.add(category)
        books[prof][spell] = (spells[spell], category, product, mats)

    def quote(value):
        return json.dumps(value, ensure_ascii=False)

    lines = [f"-- Generated from WoW Forever {source.name}. See tools/build_profession_browser.py.",
             "local _, B = ...", "B.items = {"]
    for item in sorted(used_items):
        if item in items:
            lines.append(f"    [{item}] = {quote(items[item])},")
    lines += ["}", "B.categories = {"]
    for category in sorted(used_categories):
        if category in categories:
            lines.append(f"    [{category}] = {quote(categories[category])},")
    lines += ["}", "B.books = {"]
    for prof in sorted(books, key=professions.get):
        name, icon = professions[prof]
        lines.append(f"    {{id={prof}, name={quote(name)}, icon={icon}, recipes={{")
        for spell, (name, category, product, mats) in sorted(books[prof].items(), key=lambda x: (x[1][0].casefold(), x[0])):
            pairs = ", ".join(f"{item}, {amount}" for item, amount in mats.items())
            lines.append(f"        {{id={spell}, name={quote(name)}, category={category}, output={product}, mats={{{pairs}}}}},")
        lines.append("    }},")
    lines.append("}")
    output.write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    print(f"{sum(map(len, books.values()))} recipes across {len(books)} skill lines")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Build-number directory containing the seven DB2 CSVs")
    args = parser.parse_args()
    generate(args.source, Path(__file__).resolve().parents[1] / "ForeverProfessionBrowser/Catalog.lua")
