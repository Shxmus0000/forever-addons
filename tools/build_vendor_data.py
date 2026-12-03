"""Build a compact, standalone vendor-location reference from pinned QuestieDB facts.

Run with --fetch to download the public sources; otherwise builds offline.
Only literal fields are read. No upstream Lua functions are executed. The catalog
is a location reference, never a source of buy prices or guaranteed availability.
"""
import json
import re
import sys
from pathlib import Path
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "work/vendor-reference"
REVISION = "4dde6c43201b15c0b0f370cf85e7259e1922322a"
BASE = f"https://raw.githubusercontent.com/Questie/QuestieDB/{REVISION}/"
FILES = ["LICENSE.md", "gpl-3.0.md", "data/Forever/foreverItemDB.lua", "data/Forever/foreverNpcDB.lua",
         "support/Forever/Zones/areaIdToUiMapId.lua", "src/corrections/enum/zones.lua",
         "src/corrections/enum/phases.lua"]
CORRECTIONS = {
    "item": ["legacy/classicItemFixes.lua", "generated/foreverBaseItem.lua", "traces/foreverItemTraces.lua", "foreverItemFixes.lua"],
    "npc": ["legacy/classicNPCFixes.lua", "generated/foreverBaseNpc.lua", "traces/foreverNpcTraces.lua", "foreverNPCFixes.lua"],
}
FILES += ["src/corrections/Forever/" + p for paths in CORRECTIONS.values() for p in paths]
CACHE.mkdir(exist_ok=True)
if "--fetch" in sys.argv:
    for name in FILES:
        with urlopen(Request(BASE + name, headers={"User-Agent": "ForeverProfit-development"}), timeout=40) as response:
            (CACHE / name.replace("/", "__")).write_bytes(response.read())
        print("Fetched", name)

def read(name):
    return (CACHE / name.replace("/", "__")).read_text(encoding="utf-8")

sys.path.insert(0, str(ROOT / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime
lua = LuaRuntime(unpack_returned_tuples=True)
literal = lua.eval("function(s) local f=assert(loadstring('return '..s)); setfenv(f,{}); return f() end")
tokens = re.compile(r"'(?:\\.|[^'\\])*'|\"(?:\\.|[^\"\\])*\"|--[^\n]*|[A-Za-z_][A-Za-z_0-9]*", re.S)

def parse(expr):
    # Accept literal data only, even if the upstream file changes.
    for match in tokens.finditer(expr):
        token = match[0]
        if token[0] in "'\"" or token.startswith("--"):
            continue
        assert token in ("nil", "true", "false"), f"Non-literal source: {token}"
    return literal(expr)

def raw_table(name):
    return parse(re.search(r"\[\[return (\{.*?\})\]\]", read(name), re.S)[1])

enums = {}
for name, prefix in (("zones", "zoneIDs"), ("phases", "phases")):
    enums.update({prefix + "." + key: value for key, value in re.findall(r"^\s+(\w+)\s*=\s*(\d+)", read("src/corrections/enum/" + name + ".lua"), re.M)})

def correct(data, kind, fields):
    for filename in CORRECTIONS[kind]:
        source = read("src/corrections/Forever/" + filename)
        # Dynamic faction corrections concern quests/event NPCs; omit these from
        # the static location reference rather than pretending to resolve them.
        source = source.split(":LoadFactionFixes()")[0].split(":LoadDynamic()")[0]
        for row in re.finditer(r"^        \[(\d+)\] = \{.*?^        \},?", source, re.M | re.S):
            entity = int(row[1])
            body = row[0]
            matches = list(re.finditer(r"^            \[(?:npcKeys|itemKeys)\.(\w+)\]\s*=\s*", body, re.M))
            for i, match in enumerate(matches):
                field = match[1]
                base = re.sub(r"_(add|remove)$", "", field)
                if base not in fields:
                    continue
                end = matches[i+1].start() if i+1 < len(matches) else body.rfind("        }")
                expr = body[match.end():end].strip()
                # A synthetic waypoint-preset reference only marks movement; do
                # not import preset routes into the vendor catalog.
                if base == "waypoints":
                    value = None if re.match(r"^\{\s*\}", expr) else lua.table_from([True])
                else:
                    expr = re.sub(r"\b(?:zoneIDs|phases)\.\w+", lambda m: enums[m[0]], expr)
                    value = parse("{" + expr + "\n}")[1]
                if data[entity] is None:
                    data[entity] = lua.table()
                key = fields[base]
                if field.endswith(("_add", "_remove")):
                    if base == "spawns":
                        data[entity][key] = data[entity][key] or lua.table()
                        for zone, coords in value.items():
                            old = data[entity][key][zone]
                            existing = {tuple(p.values()) for p in old.values()} if old else set()
                            delta = {tuple(p.values()) for p in coords.values()}
                            existing = existing | delta if field.endswith("_add") else existing - delta
                            data[entity][key][zone] = lua.table_from([lua.table_from(p) for p in sorted(existing)])
                        continue
                    existing = set(data[entity][key].values()) if data[entity][key] else set()
                    delta = set(value.values()) if value else set()
                    existing = existing | delta if field.endswith("_add") else existing - delta
                    data[entity][key] = lua.table_from(sorted(existing))
                else:
                    data[entity][key] = value

items = raw_table("data/Forever/foreverItemDB.lua")
npcs = raw_table("data/Forever/foreverNpcDB.lua")
correct(items, "item", {"vendors": 14})
correct(npcs, "npc", {"name": 1, "spawns": 7, "waypoints": 8, "friendlyToFaction": 13})
# Only direct mapped areas: child-area coordinates must not be silently treated
# as their parent's normalized coordinates. No synthetic dungeon/instance maps.
maps = {int(area): int(ui) for area, ui, comment in re.findall(r"^\s+\[(\d+)\] = (\d+), -- (.+)$",
        read("support/Forever/Zones/areaIdToUiMapId.lua").split("areaIdToUiMapId =", 1)[1], re.M) if " -> " not in comment}
stock = {}
for item, data in items.items():
    for npc in data[14].values() if data[14] else []:
        stock.setdefault(npc, set()).add(item)

rows = []
for npc, ids in sorted(stock.items()):
    data = npcs[npc]
    if not data or data[13] not in ("A", "H", "AH") or not data[7]:
        continue
    locations = []
    for area, spawns in sorted(data[7].items()):
        if area not in maps:
            continue
        for spawn in spawns.values():
            x, y, phase = spawn[1], spawn[2], spawn[3]
            if x is not None and y is not None and 0 < x < 100 and 0 < y < 100 and phase is None:
                point = (maps[area], round(x / 100, 6), round(y / 100, 6))
                if point not in locations:
                    locations.append(point)
    if locations:
        rows.append((npc, data[1], data[13], locations, sorted(ids), bool(data[8] and list(data[8].items()))))

out = ["--[=[\nVendor location reference extracted for Forever Profit.\n",
       f"Source: https://github.com/Questie/QuestieDB/tree/{REVISION}\n",
       "Generated by addons/tools/build_vendor_data.py on 2026-11-13.\n",
       "Modified: only vendor/item relationships, names, factions and unphased mapped locations;\n",
       "static legacy, Forever base, trace and authored location/stock corrections applied.\n",
       "No price, stock guarantee, reputation/event access, quest or localization code.\n",
       "Questie contributors' data notices and GPL terms for this data file follow.\n\n",
       read("LICENSE.md"), "\n", read("gpl-3.0.md"), "\n]=]\nlocal _, FP = ...\n",
       f'FP.vendorCatalogRevision = "{REVISION}"\n',
       "-- NPC id => {name, friendly factions, {{uiMapID,x,y},...}, {itemIDs...}, moving}\n",
       "FP.vendorCatalog = {\n"]
for npc, name, faction, locs, ids, moving in rows:
    locations = ",".join("{" + ",".join(map(str, p)) + "}" for p in locs)
    out.append(f'    [{npc}]={{{json.dumps(name, ensure_ascii=False)},{json.dumps(faction)},{{{locations}}},{{{",".join(map(str, ids))}}},{str(moving).lower()}}},\n')
out.append("}\n")
target = ROOT / "addons/ForeverProfit/VendorData.lua"
target.write_text("".join(out), encoding="utf-8", newline="\n")
print(f"Built {len(rows)} vendors, {sum(len(r[3]) for r in rows)} locations, {len(set(i for r in rows for i in r[4]))} items: {target}")
