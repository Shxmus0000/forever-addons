"""Build the in-game route catalog from the checked Forever 1.60.1.71037 tables."""
import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPELLS = ROOT / "work/set-builder-reference"
PROFS = ROOT / "work/profession-profit-reference"
DEST = ROOT / "addons/ForeverProfessionPlans/Catalog.lua"

# Each terminal skill is exclusive. After a slash is a one-time teaching item.
# Routes are chosen once, independently of a character's market or recipe book.
ROUTES = {
    "Alchemy": (171, """
60 Elixir of Minor Defense
80 Elixir of Minor Fortitude
95 Blackmouth Oil
120 Elixir of Wisdom
130 Lesser Mana Potion
160 Fire Oil
175 Elixir of Fire Power
195 Great Rage Potion / Recipe: Great Rage Potion
230 Elixir of Defense
250 Dreamless Sleep Potion
260 Stonescale Oil
265 Elixir of Greater Agility
300 Elixir of Greater Defense / Recipe: Elixir of Superior Defense
"""),
    "Blacksmithing": (164, """
35 Rough Sharpening Stone
80 Rough Grinding Stone
100 Rough Bronze Leggings
110 Heavy Sharpening Stone
125 Rough Bronze Leggings
129 Iron Buckle
140 Patterned Bronze Bracers
175 Green Iron Bracers
185 Solid Sharpening Stone
210 Heavy Mithril Gauntlet
225 Mithril Spurs / Plans: Mithril Spurs
235 Dense Sharpening Stone
245 Mithril Spurs / Plans: Mithril Spurs
255 Thorium Bracers / Plans: Thorium Bracers
275 Thorium Helm / Plans: Thorium Helm
300 Thorium Leggings / Plans: Thorium Leggings
"""),
    "Cooking": (185, """
50 Brilliant Smallfish / Recipe: Brilliant Smallfish
100 Longjaw Mud Snapper / Recipe: Longjaw Mud Snapper
175 Bristle Whisker Catfish / Recipe: Bristle Whisker Catfish
225 Rockscale Cod / Recipe: Rockscale Cod
265 Spotted Yellowtail / Recipe: Spotted Yellowtail
300 Poached Sunscale Salmon / Recipe: Poached Sunscale Salmon
"""),
    "Enchanting": (333, """
25 Enchant Bracer - Inferior Stamina
80 Enchant Chest - Inferior Stamina
100 Enchant Chest - Minor Absorption
130 Enchant Cloak - Minor Protection
150 Enchant Boots - Minor Stamina
160 Enchant Bracer - Lesser Stamina
195 Enchant Boots - Lesser Agility
205 Enchant Bracer - Strength
210 Enchant Cloak - Greater Defense
250 Enchant Gloves - Agility
275 Lesser Mana Oil / Formula: Lesser Mana Oil
300 Wizard Oil / Formula: Wizard Oil
"""),
    "Engineering": (202, """
30 Rough Blasting Powder
50 Handful of Copper Bolts
60 Copper Tube
75 Crude Scope
95 Coarse Blasting Powder
105 Crude Scope
125 Bronze Tube
135 Heavy Blasting Powder
150 Whirring Bronze Gizmo
160 Bronze Framework
175 Iron Strut
190 Solid Blasting Powder
195 Iron Grenade
210 Mithril Tube
245 Hi-Impact Mithril Slugs
250 Mithril Gyro-Shot
260 Dense Blasting Powder
285 Thorium Widget / Schematic: Thorium Widget
300 Thorium Shells / Schematic: Thorium Shells
"""),
    "First Aid": (129, """
40 Linen Bandage
80 Heavy Linen Bandage
115 Wool Bandage
150 Heavy Wool Bandage
180 Silk Bandage
210 Heavy Silk Bandage / Manual: Heavy Silk Bandage
240 Mageweave Bandage / Manual: Mageweave Bandage
260 Heavy Mageweave Bandage
290 Runecloth Bandage
300 Heavy Runecloth Bandage
"""),
    "Leatherworking": (165, """
20 Light Leather
50 Light Armor Kit
80 Embossed Leather Gloves
100 Fine Leather Belt
125 Hillman's Belt / Pattern: Hillman's Belt
150 Heavy Armor Kit
165 Barbaric Shoulders
175 Guardian Gloves
185 Thick Armor Kit
210 Nightscape Headband
235 Nightscape Pants
265 Wicked Leather Gauntlets / Pattern: Wicked Leather Gauntlets
300 Runic Leather Headband / Pattern: Runic Leather Headband
"""),
    "Tailoring": (197, """
35 Bolt of Linen Cloth
60 Linen Belt
75 Reinforced Linen Cape
80 Bolt of Woolen Cloth
100 Woolen Cape
115 Bolt of Silk Cloth
120 Double-stitched Woolen Shoulders
135 Azure Silk Hood
150 Formal White Shirt
160 Crimson Silk Vest
175 Crimson Silk Pantaloons
190 Black Mageweave Vest #12048
205 Black Mageweave Gloves
215 Bolt of Runecloth
240 Runecloth Belt
265 Runecloth Gloves / Pattern: Runecloth Gloves
300 Runecloth Shoulders / Pattern: Runecloth Shoulders
"""),
}


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as handle:
        yield from csv.DictReader(handle)


def lookup():
    spells = {r["ID"]: r["Name_lang"] for r in rows(SPELLS / "SpellName-71037.csv")}
    skill = {}
    for r in rows(PROFS / "SkillLineAbility-1.60.1.71037.csv"):
        if int(r["TrivialSkillLineRankHigh"]) > 0 and r["Spell"] in spells:
            key = int(r["SkillLine"]), spells[r["Spell"]].casefold()
            skill.setdefault(key, []).append(r)
    reagents = {r["SpellID"]: r for r in rows(SPELLS / "SpellReagents-71037.csv")}
    items = {int(r["ID"]): r for r in rows(PROFS / "ItemSparse-1.60.1.71037.csv")}
    created = {}
    for r in rows(SPELLS / "SpellEffect-71037.csv"):
        if r["Effect"] == "24" and r["DifficultyID"] == "0" and int(r["EffectItemType"]) > 0:
            created[r["SpellID"]] = int(r["EffectItemType"]), max(1, int(float(r["EffectBasePointsF"])))
    return spells, skill, reagents, items, created


def build():
    spells, skill, reagents, items, created = lookup()
    item_by_name = {v["Display_lang"].casefold(): k for k, v in items.items()}
    # Include rank books, quest turn-ins and reusable tools from the field routes.
    used = {5956, 2901, 7005, 6256, 16072, 16083, 16084, 7974, 12207, 8932, 16243, 9303}
    out = ["-- Generated from Forever 1.60.1.71037. See tools/build_profession_plans.py.",
           "local _, P = ...", "P.routes = {"]
    for profession, (line, route) in ROUTES.items():
        out += [f'    [{json.dumps(profession)}] = {{id = {line}, steps = {{']
        start = 1
        for entry in route.strip().splitlines():
            end_text, description = entry.split(" ", 1)
            end = int(end_text)
            name, _, pattern = description.partition(" / ")
            name, _, explicit_spell = name.partition(" #")
            matches = skill.get((line, name.casefold()), [])
            if explicit_spell:
                matches = [r for r in matches if r["Spell"] == explicit_spell]
            if len(matches) != 1:
                raise ValueError((profession, name, [r["Spell"] for r in matches],
                                  [n for (key, n) in skill if key == line and name.split()[-1].lower() in n][:20]))
            row, = matches
            spell = row["Spell"]
            yellow, grey = (int(row[k]) for k in ("TrivialSkillLineRankLow", "TrivialSkillLineRankHigh"))
            assert start < end <= grey, (profession, name, start, end, yellow, grey)
            raw = reagents[spell]
            parts = []
            for i in range(8):
                item = int(raw[f"Reagent_{i}"])
                if item:
                    count = int(raw[f"ReagentCount_{i}"])
                    assert item > 0 and count > 0
                    used.add(item)
                    parts.append(f"[{item}] = {count}")
            output, count = created.get(spell, (0, 0))
            flags = ""
            if pattern:
                book = item_by_name[pattern.casefold()]
                flags += f", book = {book}"
                used.add(book)
            if output:
                flags += f", output = {output}, yield = {count}"
                used.add(output)
            out.append(f'        {{stop = {end}, spell = {spell}, name = {json.dumps(spells[spell])}, '
                       f'yellow = {yellow}, grey = {grey}, mats = {{{", ".join(parts)}}}{flags}}},')
            start = end
        assert start == 300
        out.append("    }},")
    out.extend(["}", "P.toolRecipes = {"])
    for spell in ["7421", "7795", "13628", "13702", "7430", "20051", "12590", "11459"]:
        item, count = created[spell]
        assert count == 1
        raw = reagents[spell]
        parts = []
        for i in range(8):
            mat, amount = int(raw[f"Reagent_{i}"]), int(raw[f"ReagentCount_{i}"])
            if mat:
                used.add(mat)
                parts.append(f"[{mat}] = {amount}")
        used.add(item)
        out.append(f"    [{item}] = {{{', '.join(parts)}}}, -- {spells[spell]}")
    out.extend(["}", "P.alternatives = {"])
    # Use the Forever export for tool names and learning requirements, and the
    # client skill/reagent tables for quantities and difficulty in this build.
    reference = json.loads((ROOT / "work/craft-orders-reference/recipes.json").read_text(encoding="utf-8"))
    for profession, (line, _) in ROUTES.items():
        out.append(f"    [{json.dumps(profession)}] = {{")
        for recipe in sorted(reference["recipes"], key=lambda r: r["spell"]):
            if recipe["profession"] != profession:
                continue
            spell = str(recipe["spell"])
            matches = [r for r in skill.get((line, spells.get(spell, "").casefold()), []) if r["Spell"] == spell]
            raw = reagents.get(spell)
            if not matches or not raw or any(r["NumSkillUps"] != "1" for r in matches):
                continue
            row = matches[0]
            minimum = max(int(row["MinSkillLineRank"]), recipe["skill"]["learn"] or 1, recipe["skill"]["trainer"] or 1)
            yellow, grey = int(row["TrivialSkillLineRankLow"]), int(row["TrivialSkillLineRankHigh"])
            amounts = {}
            for i in range(8):
                item, count = int(raw[f"Reagent_{i}"]), int(raw[f"ReagentCount_{i}"])
                if item:
                    amounts[item] = amounts.get(item, 0) + count
            if (minimum > 299 or grey <= minimum or not 0 < yellow <= grey or not amounts
                    or any(i not in items or q <= 0 for i, q in amounts.items())):
                continue
            used.update(amounts)
            fields = [f"spell = {spell}", f"name = {json.dumps(spells[spell], ensure_ascii=False)}",
                      f"min = {minimum}", f"yellow = {yellow}", f"grey = {grey}",
                      "mats = {" + ", ".join(f"[{i}] = {q}" for i, q in amounts.items()) + "}"]
            if spell in created:
                item, count = created[spell]
                if item not in items:
                    continue
                used.add(item)
                fields.extend([f"output = {item}", f"yield = {count}"])
            tools = [item_by_name[t.casefold()] for t in recipe["tools"]]
            if tools:
                used.update(tools)
                fields.append("tools = {" + ", ".join(map(str, tools)) + "}")
            out.append(f"        [{spell}] = {{" + ", ".join(fields) + "},")
        out.append("    },")
    out.extend(["}", "P.items = {"])
    for item in sorted(used):
        out.append(f"    [{item}] = {json.dumps(items[item]['Display_lang'], ensure_ascii=False)},")
    out.append("}")
    DEST.parent.mkdir(exist_ok=True)
    DEST.write_text("\n".join(out) + "\n", encoding="utf-8")


if __name__ == "__main__":
    build()
