"""Bundle spell identities and mapped quest starts for the Set Builder UI."""
import argparse
import base64
from collections import defaultdict
import json
import re
from pathlib import Path

from build_set_catalog import CACHE, OUT, ROOT, cbor2, lua
from build_set_upgrades import read

SKILL_LINES = {
    "druid": (574, 134, 573), "hunter": (50, 163, 51), "mage": (237, 8, 6),
    "paladin": (594, 267, 184), "priest": (613, 56, 78), "rogue": (253, 38, 39),
    "shaman": (375, 373, 374), "warlock": (355, 354, 593), "warrior": (26, 256, 257),
}


def talent_spells():
    names, skills = defaultdict(list), defaultdict(set)
    for row in read("SpellName"):
        names[row["Name_lang"]].append(int(row["ID"]))
    for row in read("SkillLineAbility"):
        skills[int(row["Spell"])].add(int(row["SkillLine"]))
    spells = {}
    for cls, lines in SKILL_LINES.items():
        data = json.loads((ROOT / f"sites/forever-compendium/dist/data/{cls}.json").read_text("utf-8"))
        for code, name, tree, *_ in data["talents"]:
            ids = sorted(names[name])
            matches = [i for i in ids if lines[tree] in skills[i]]
            if matches or len(ids) == 1:
                spells[f"{cls.upper()}:{code}"] = (matches or ids)[0]
    return spells


def quest_starts(folder):
    # Only direct zone mappings. Never apply a child area's coordinates to its parent.
    maps = (folder / "support/Forever/Zones/areaIdToUiMapId.lua").read_text("utf-8").split("areaIdToUiMapId =")[1]
    areas = {int(a): (int(m), z.strip()) for a, m, z in re.findall(r"^\s+\[(\d+)\] = (\d+), -- (.+)$", maps, re.M)
             if " -> " not in z and int(m) > 0}
    fields = {}
    for m in re.finditer(r"^## X-(Quest|Npc|Object|Item)-(\d+)-(S|2|3|4|7)(-\d+)?: (\S+)",
                         (folder / "QuestieDB_Forever.toc").read_text("utf-8"), re.M):
        kind, entity, field, part, value = m.groups()
        fields[kind, int(entity), field, part or ""] = value

    def field(kind, entity, key):
        value = fields.get((kind, entity, key, ""))
        if not value:
            return {}
        if value.startswith("~"):
            value = "".join(fields[kind, entity, key, f"-{n}"] for n in range(1, int(value.strip("~")) + 1))
        data = cbor2.loads(base64.b64decode(value))
        return dict(enumerate(data, 1)) if isinstance(data, list) else data

    result = {}
    catalog = (OUT / "Catalog.lua").read_text("utf-8")
    sources = defaultdict(list)
    for line in catalog.splitlines():
        q = re.search(r"\bquest=(\d+)", line)
        if q:
            sources[int(q[1])].append(line)
    zone_maps = {z.lower(): m for m, z in areas.values()}
    quests = json.loads((CACHE / "quests.json").read_text("utf-8"))["q"]
    for q, labels in sources.items():
        points = []
        def add(name, zone, map_id, x, y, side):
            p = [name, zone, map_id, x, y, side]
            if map_id and 0 < x < 100 and 0 < y < 100 and p not in points:
                points.append(p)

        def entity_points(kind, entity, item=None):
            key = "7" if kind == "Npc" else "4"
            info = field(kind, entity, "S")
            name = info.get(1, b"").decode()
            side = info.get(13, b"").decode() if kind == "Npc" and not item else ""
            if item:
                name = f"{item} • {name}"
            for area, coords in field(kind, entity, key).items():
                if area not in areas:
                    continue
                m, z = areas[area]
                for coord in coords:
                    if len(coord) >= 2 and (len(coord) == 2 or not coord[2]) and all(0 < n < 100 for n in coord[:2]):
                        add(name, z, m, *coord[:2], side)
                        break

        starters = field("Quest", q, "2")
        for group, kind in ((1, "Npc"), (2, "Object")):
            for entity in starters.get(group) or []:
                entity_points(kind, entity)
        if not points:
            for item in starters.get(3) or []:
                name = field("Item", item, "S").get(1, b"").decode()
                for key, kind in (("2", "Npc"), ("3", "Object")):
                    for entity in field("Item", item, key).values():
                        entity_points(kind, entity, name)
                        if points:
                            break
                    if points:
                        break
        # Dungeon Journal records sometimes carry newer, explicitly labeled pickup coordinates.
        for line in labels:
            match = re.search(r' • ([^•",]+),[^"]*?,\s*([^",()]+) \(([\d.]+),\s*([\d.]+)\)', line)
            if match:
                name, z, x, y = match.groups()
                faction = re.search(r'faction="([AH])"', line)
                add(name, z, zone_maps.get(z.lower()), float(x), float(y), faction[1] if faction else "")
        if not points:
            for g in quests.get(str(q), {}).get("g", []):
                z = g.get("z", "").replace("-", " ")
                if g.get("k") in ("n", "o") and g.get("n") and z in zone_maps:
                    add(g["n"][0], z.title(), zone_maps[z], g.get("x", 0), g.get("y", 0), g.get("s", ""))
        if points:
            result[q] = points
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("questiedb", type=Path)
    args = parser.parse_args()
    lines = ["-- Generated by tools/build_set_guide_data.py.", "local _, B = ..."]
    for name, data in (("talentSpells", talent_spells()), ("questStarts", quest_starts(args.questiedb))):
        lines.append("B." + name + " = {")
        lines.extend(f"[{lua(key)}]={lua(value)}," for key, value in sorted(data.items()))
        lines.append("}")
        print(name, len(data))
    (OUT / "GuideData.lua").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
