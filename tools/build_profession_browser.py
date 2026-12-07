"""Generate the read-only profession index from one Forever client's DB2 CSV exports."""
import argparse
from collections import defaultdict
import csv
import json
import re
from pathlib import Path


# InventoryType values shared by crafted items and enchant equipment masks.
SLOTS = {
    1: "Head", 2: "Neck", 3: "Shoulders", 4: "Shirt", 5: "Chest", 6: "Waist", 7: "Legs",
    8: "Feet", 9: "Wrist", 10: "Hands", 11: "Finger", 12: "Trinket", 13: "One-hand",
    14: "Shield", 15: "Ranged", 16: "Back", 17: "Two-hand", 18: "Bag", 19: "Tabard",
    20: "Chest", 21: "Main hand", 22: "Off hand", 23: "Held in off-hand", 24: "Ammo",
    25: "Thrown", 26: "Ranged", 28: "Relic",
}

ITEM_STATS = {0: "Mana", 1: "Health", 3: "Agility", 4: "Strength", 5: "Intellect", 6: "Spirit",
              7: "Stamina", 12: "Defense", 13: "Dodge", 14: "Parry", 15: "Block", 31: "Hit",
              32: "Critical strike", 36: "Haste", 37: "Expertise", 38: "Attack power",
              39: "Ranged attack power", 41: "Healing", 42: "Spell damage", 43: "Mana regeneration",
              45: "Spell power", 48: "Block value"}
PRIMARY = ("Strength", "Agility", "Stamina", "Intellect", "Spirit")
SCHOOLS = ("Armor", "Holy", "Fire", "Nature", "Frost", "Shadow", "Arcane")


def aura_bonuses(row):
    aura, arg = int(row["EffectAura"]), int(row["EffectMiscValue_0"])
    if aura == 29:
        if arg == -1:
            return PRIMARY
        if 0 <= arg < len(PRIMARY):
            return [PRIMARY[arg]]
    if aura == 22:
        return [name if i == 0 else name + " resistance" for i, name in enumerate(SCHOOLS) if arg & (1 << i)]
    if aura == 13 and arg & 126:
        return ["Spell damage"]
    if aura == 30 and arg == 95:
        return ["Defense"]
    name = {31: "Movement speed", 34: "Health", 35: "Mana" if arg == 0 else None,
            47: "Parry", 49: "Dodge", 51: "Block", 52: "Critical strike", 57: "Spell critical strike",
            85: "Mana regeneration" if arg == 0 else None, 99: "Attack power", 124: "Ranged attack power",
            135: "Healing"}.get(aura)
    return [name] if name else []


def filter_data(table, products, enchant_spells, aura_stats):
    subclasses = {(int(r["ClassID"]), int(r["SubClassID"])): r["VerboseName_lang"] or r["DisplayName_lang"]
                  for r in table("ItemSubClass")}
    equipment = set()
    outputs = {}
    for r in table("Item"):
        item, cls, sub, slot = (int(r[k]) for k in ("ID", "ClassID", "SubclassID", "InventoryType"))
        if cls in (2, 4) and slot in SLOTS:
            equipment.add((cls, sub, slot))
        if item in products:
            info = {}
            if slot in SLOTS:
                info["slot"] = SLOTS[slot]
                kind = subclasses.get((cls, sub))
                if kind and kind != "Miscellaneous":
                    info["kind"] = kind
            outputs[item] = info
    item_stats = defaultdict(set)
    for r in table("ItemSparse"):
        item = int(r["ID"])
        if item in outputs:
            outputs[item].update(quality=int(r["OverallQualityID"]), requiredLevel=int(r["RequiredLevel"]),
                                 itemLevel=int(r["ItemLevel"]))
            if int(r["ContainerSlots"]) > 0:
                outputs[item]["bagSlots"] = int(r["ContainerSlots"])
            for i in range(10):
                stat = ITEM_STATS.get(int(r[f"StatModifier_bonusStat_{i}"]))
                if stat and int(r[f"StatPercentEditor_{i}"]) > 0:
                    item_stats[item].add(stat)

    # The enchant's own equipment restrictions also apply to on-use items such as kits and scopes.
    targets, rules = {}, {}
    descriptions = {int(r["ID"]): r["Description_lang"] for r in table("Spell") if int(r["ID"]) in enchant_spells}
    enchants = {int(r["ID"]): r for r in table("SpellItemEnchantment")}
    for r in table("SpellEquippedItems"):
        spell, cls, slots, subs = (int(r[k]) for k in
                                   ("SpellID", "EquippedItemClass", "EquippedItemInvTypes", "EquippedItemSubclass"))
        if spell not in enchant_spells:
            continue
        labels = set()
        for item_class, sub, slot in equipment:
            if item_class != cls or (slots and not slots & (1 << slot)) or (subs and not subs & (1 << sub)):
                continue
            if cls == 4:
                labels.add(SLOTS[slot])
            elif cls == 2:
                labels.add("Weapons")
                if sub in (0, 4, 7, 9, 11, 13, 15):
                    labels.add("One-hand weapons")
                elif sub in (1, 5, 6, 8, 10, 12, 17):
                    labels.add("Two-hand weapons")
                elif sub in (2, 3, 16, 18, 19):
                    labels.add("Ranged weapons")
                kind = subclasses.get((cls, sub))
                if kind and kind != "Miscellaneous":
                    labels.add(kind)
        if labels:
            targets[spell] = labels
            enchant = enchants[enchant_spells[spell]]
            rule = {"cls": cls, "slots": slots, "subs": subs}
            for key, field in (("minLevel", "MinLevel"), ("maxLevel", "MaxLevel"), ("minItem", "ItemLevelMin"),
                               ("maxItem", "ItemLevelMax"), ("skill", "RequiredSkillID"), ("rank", "RequiredSkillRank")):
                if int(enchant[field]):
                    rule[key] = int(enchant[field])
            threshold = re.search(r"only usable on items level (\d+) and above", descriptions.get(spell, ""), re.I)
            if threshold:
                rule["minItem"] = max(rule.get("minItem", 0), int(threshold[1]))
            # Forever's four personal Grand formulas require the wearer's own Enchanting 280.
            if spell in (1231128, 1231139, 1232172, 1231164):
                rule.update(skill=333, rank=280)
            if spell in (1249019, 1249057, 1249058, 1249059, 1249060):
                rule["neck"] = True
            rules[spell] = rule
    enchant_stats = defaultdict(set)
    for r in enchants.values():
        stats = enchant_stats[int(r["ID"])]
        for i in range(3):
            effect, arg = int(r[f"Effect_{i}"]), int(r[f"EffectArg_{i}"])
            if effect == 3:  # Permanent equip spell, as distinct from a chance-on-hit proc.
                stats.update(aura_stats.get(arg, ()))
            elif effect == 5 and arg in ITEM_STATS:
                stats.add(ITEM_STATS[arg])
            elif effect == 4 and 0 <= arg < len(SCHOOLS):
                stats.add(SCHOOLS[arg] if arg == 0 else SCHOOLS[arg] + " resistance")
            elif effect == 2:
                stats.add("Weapon damage")
    spell_stats = {spell: enchant_stats[enchant] for spell, enchant in enchant_spells.items()}
    use_spells = {int(r["ID"]): int(r["SpellID"]) for r in table("ItemEffect")
                  if r["TriggerType"] == "0" and int(r["SpellID"]) in targets}
    item_targets = defaultdict(set)
    item_rules = {}
    for r in table("ItemXItemEffect"):
        item = int(r["ItemID"])
        spell = use_spells.get(int(r["ItemEffectID"]))
        if item in products and spell:
            item_targets[item].update(targets[spell])
            item_stats[item].update(spell_stats.get(spell, ()))
            if item in item_rules and item_rules[item] != rules[spell]:
                raise ValueError(f"Multiple enchant restrictions for item {item}")
            item_rules[item] = rules[spell]
    return outputs, targets, item_targets, spell_stats, item_stats, rules, item_rules


def generate(source, output, order_output=None):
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
    made, output_counts, enchant_spells, aura_stats = {}, {}, {}, defaultdict(set)
    for row in table("SpellEffect"):
        if row["DifficultyID"] == "0":
            spell = int(row["SpellID"])
            if row["Effect"] == "24" and int(row["EffectItemType"]) > 0:
                count = float(row["EffectBasePointsF"])
                fixed = (spell not in made and count.is_integer() and count > 0
                         and not any(float(row[key]) for key in ("Variance", "EffectRealPointsPerLevel", "EffectPointsPerResource")))
                output_counts[spell] = int(count) if fixed else 0
                made[spell] = int(row["EffectItemType"])
            elif row["Effect"] in ("53", "54"):
                enchant_spells[spell] = int(row["EffectMiscValue_0"])
            elif row["Effect"] == "6" and float(row["EffectBasePointsF"]) > 0:
                aura_stats[spell].update(aura_bonuses(row))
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
    recipes = {spell: recipe for book in books.values() for spell, recipe in book.items()}
    products = {r[2] for r in recipes.values() if r[2]}
    outputs, targets, item_targets, spell_stats, item_stats, rules, item_rules = filter_data(table, products, enchant_spells, aura_stats)
    lines += ["}", "B.outputInfo = {"]
    for item, info in sorted(outputs.items()):
        fields = ", ".join(f"{k}={quote(v)}" for k, v in info.items())
        lines.append(f"    [{item}] = {{{fields}}},")
    lines += ["}", "B.enchantRules = {"]
    for spell, (name, category, product, _) in sorted(recipes.items()):
        rule = rules.get(spell) or item_rules.get(product)
        if rule:
            rule = rule.copy()
            # Oils and scopes use the applicator's required level as a floor on the target weapon.
            if product and ("Scope" in name or "Oil" in name) and rule["cls"] == 2:
                rule["weaponLevelFromOutput"] = True
            fields = ", ".join(f"{k}={quote(v)}" for k, v in rule.items() if v)
            lines.append(f"    [{spell}] = {{{fields}}},")
    for key, spells_table, items_table in (("enchantTargets", targets, item_targets), ("recipeStats", spell_stats, item_stats)):
        lines += ["}", f"B.{key} = {{"]
        for spell, (_, _, product, _) in sorted(recipes.items()):
            labels = spells_table.get(spell, set()) | items_table.get(product, set())
            if labels:
                lines.append(f"    [{spell}] = {{{', '.join(map(quote, sorted(labels)))}}},")
    lines += ["}", "B.books = {"]
    for prof in sorted(books, key=professions.get):
        name, icon = professions[prof]
        lines.append(f"    {{id={prof}, name={quote(name)}, icon={icon}, recipes={{")
        for spell, (name, category, product, mats) in sorted(books[prof].items(), key=lambda x: (x[1][0].casefold(), x[0])):
            pairs = ", ".join(f"{item}, {amount}" for item, amount in mats.items())
            count = output_counts.get(spell, 1)
            yield_field = f", outputCount={count}" if count != 1 else ""
            lines.append(f"        {{id={spell}, name={quote(name)}, category={category}, output={product}{yield_field}, mats={{{pairs}}}}},")
        lines.append("    }},")
    lines.append("}")
    output.write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    if order_output:
        # Ship the same categories, equipment types, levels and fixed recipe yields
        # with Craft Orders so shopping and pricing also work without the browser.
        order_items = {int(item) for item in re.findall(r'^\s*\{(\d+), "',
                       (order_output.parent / "Catalog.lua").read_text(encoding="utf-8"), re.M)}
        data = [f"-- Generated from WoW Forever {source.name} by tools/build_profession_browser.py.",
                "local _, O = ...", "O.needFacts = {"]
        for item in sorted(order_items & outputs.keys()):
            info = outputs[item]
            fields = ", ".join(f"{k}={quote(info[k])}" for k in ("kind", "slot", "requiredLevel", "bagSlots") if k in info)
            data.append(f"    [{item}] = {{{fields}}},")
        data += ["}", "O.orderRecipes = {"]
        for prof, recipes in sorted(books.items()):
            for spell, (_, category, item, mats) in sorted(recipes.items()):
                if item in order_items:
                    parts = ", ".join(f"[{mat}]={amount}" for mat, amount in sorted(mats.items()))
                    data.append(f"    {{{prof}, {item}, {quote(categories.get(category, 'Uncategorized'))}, "
                                f"{output_counts.get(spell, 0)}, {{{parts}}}, {spell}}},")
        data.append("}")
        order_output.write_bytes(("\n".join(data) + "\n").encode("utf-8"))
    print(f"{sum(map(len, books.values()))} recipes across {len(books)} skill lines")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Build-number directory containing the client DB2 CSV exports")
    parser.add_argument("--orders", action="store_true", help="Also rebuild the standalone Craft Orders item and material index")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    generate(args.source, root / "ForeverProfessionBrowser/Catalog.lua",
             root / "ForeverCraftOrders/OrderData.lua" if args.orders else None)
