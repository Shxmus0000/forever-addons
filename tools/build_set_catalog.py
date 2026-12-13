"""Build the standalone Forever Set Builder catalog from local data snapshots.

Inputs and build instructions are in ForeverSetBuilder/README.md.
The game loads only the resulting Lua file.
"""
import argparse
import base64
import csv
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path
from set_item_effects import gear_attributes, set_bonus
from set_item_database import base_stats, equipment, raid_sources, read_items, read_table

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "work/set-builder-reference"
CURRENT = CACHE / "full-71346"
sys.path[:0] = [str(ROOT / "work/lua-test-runtime"), str(CACHE / "python")]
import cbor2
from lupa.lua51 import LuaRuntime

OUT = ROOT / "addons/ForeverSetBuilder"
CLASS_BITS = dict(WARRIOR=1, PALADIN=2, HUNTER=4, ROGUE=8, PRIEST=16, SHAMAN=64,
                  MAGE=128, WARLOCK=256, DRUID=1024)
STANDINGS = ["Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted"]
RAID_AREAS = {1977, 2159, 2677, 2717, 3428, 3429, 3456, 10040, 10041, *range(10062,10067)}


def read_questie(folder):
    keys = re.compile(r"## X-(Quest|Npc|Item)-(\d+)-(S|2|6|14)(-\d+)?: (\S+)")
    values = {}
    for line in (folder / "QuestieDB_Forever.toc").read_text("utf-8").splitlines():
        match = keys.fullmatch(line)
        if match:
            kind, entity, field, part, encoded = match.groups()
            values[kind, int(entity), field, part or ""] = encoded
    entities = defaultdict(dict)
    for (kind, entity, field, part), encoded in values.items():
        if part or (kind == "Npc" and field != "S"):
            continue
        if encoded.startswith("~"):
            encoded = "".join(values[kind, entity, field, f"-{n}"]
                              for n in range(1, int(encoded.strip("~")) + 1))
        value = cbor2.loads(base64.b64decode(encoded))
        if field == "S" and isinstance(value, list):
            value = dict(enumerate(value, 1))
        entities[kind, entity][field] = value
    zones = {int(area): key.replace("_", " ").title() for key, area in re.findall(
        r"^\s+(\w+)\s*=\s*(\d+),", (folder / "src/corrections/enum/zones.lua").read_text("utf-8"), re.M)}
    maps = (folder / "support/Forever/Zones/areaIdToUiMapId.lua").read_text("utf-8").split("areaIdToUiMapId =")[1]
    for area, label in re.findall(r"^\s+\[(\d+)\] = \d+, -- (.+)", maps, re.M):
        zones[int(area)] = label.split(" -> ")[0].strip()
    return entities, zones


def lua(value):
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, (list, tuple)):
        return "{" + ",".join(lua(v) for v in value) + "}"
    if isinstance(value, dict):
        return "{" + ",".join(f"{k}={lua(v)}" for k, v in sorted(value.items())) + "}"
    return str(value)


def name_of(row):
    return row.get(1, b"").decode("utf-8")


def record(keys, row):
    return lua({k: v for k, v in zip(keys.split(), row, strict=True) if k=="quality" or (v != 0 and v != "")})


def journal_sources(folder):
    runtime = LuaRuntime()
    ns = runtime.eval('{Constants={ALBA_FAIRMOON_LOCATION="Mount Hyjal"}}')
    load = runtime.eval("function(code, ns) local f=assert(loadstring(code)); setfenv(f,{}); f('FDJ',ns) end")
    for name in ("Dungeons", "PvPRewards"):
        load((folder / f"Data/{name}.lua").read_text("utf-8"), ns)
    sources = defaultdict(list)
    def add(item, label, level=1, faction="", quest=0, classes=0, races=0, choice=0):
        if item:
            sources[item].append((label, level, faction, quest, classes, races, choice))
    for dungeon, info in sorted(ns.DB.items()):
        for boss in (info.bosses or {}).values():
            for loot in (boss.loot or {}).values():
                add(loot[1], f"Drop: {boss.name} • {dungeon}")
        for q in (info.quests or {}).values():
            for item in (q.rewardItems or {}).values():
                add(item[1], f"Quest: {q.name} • {q.pickup or dungeon}", q.requires or 1,
                    {"Alliance": "A", "Horde": "H"}.get(q.faction, ""), q.id or 0,
                    choice=q.id if q.rewardChoice else 0)
    for battleground, group in ns.PVP_REWARDS.items():
        for side, bg in group.items():
            if side not in ("Alliance", "Horde"):
                continue
            for standing in (5, 6, 7, 8):
                for row in (bg[standing] or {}).values():
                    for index in range(3, len(row) + 1, 2):
                        add(row[index], f"PvP: {bg.vendor.label} • {bg.factionName}, {STANDINGS[standing-1]}",
                            max(row[index+1] or 1, {"DI":30,"AV":51,"AB":20}.get(battleground,10)), side[0])
    honor = ns.PVP_HONOR
    for side in ("Alliance", "Horde"):
        vendor = honor.vendors[side].label
        for rank, rewards in honor.ranks[side].items():
            for reward in rewards.values():
                add(reward[1], f"PvP: {vendor} • Honor rank {rank}", 10, side[0])
        for weapon in honor.weapons[side].values():
            add(weapon[1], f"PvP: {vendor} • Rank 14, Honor and battleground marks", 60, side[0])
        for cls, variants in honor.sets[side].items():
            for variant in variants.values():
                for i in range(2, len(variant) + 1):
                    slot, rare, epic = (variant[i][k] for k in (1, 2, 3))
                    add(rare, f"PvP: {vendor} • Honor and battleground marks", 1, side[0], classes=CLASS_BITS[cls])
                    seal = honor.seals[slot]
                    add(epic, f"PvP: {vendor} • Upgrade with rank {seal[2]} seal" if seal else
                        f"PvP: {vendor} • Armor upgrade", 60, side[0], classes=CLASS_BITS[cls])
    raid_sources(folder,add,CLASS_BITS)
    return sources


def suffix_options(tree, budget, data, text):
    stat_codes = {3:"agi",4:"str",5:"int",6:"spi",7:"sta",12:"defense",38:"ap",39:"rangedAP",
                  41:"heal",42:"spell",43:"mp5",45:"power",46:"hp5",51:"schoolResist",
                  52:"schoolResist",54:"schoolResist",55:"schoolResist",56:"schoolResist",
                  84:"holy",85:"fire",86:"nature",87:"frost",88:"shadow",89:"arcane"}
    options = []
    for enchant in data["trees"][tree]:
        key = str(enchant)
        stats = {}
        for stat, fraction in data["sfx"].get(key, []):
            value = (budget * fraction + 5000) // 10000
            if stat in stat_codes and value:
                stats[stat_codes[stat]] = value
        if stats and key in text["sfx"]:
            options.append([text["sfx"][key], stats, enchant])
    return options


def build(addons):
    entities, zones = read_questie(addons / "QuestieDB")
    journal = journal_sources(addons / "ForeverDungeonJournal")
    source_index = json.loads((CACHE / "sources.json").read_text("utf-8"))
    quests = json.loads((CACHE / "quests.json").read_text("utf-8"))["q"]
    gear_data = json.loads((CACHE / "codex-gear-audit.json").read_text("utf-8"))
    gear = {r[0]: r for r in gear_data["items"]}
    everlook = {r["id"]:r for r in json.loads((CACHE / "everlook-items-audit.json").read_text("utf-8"))["data"]}
    text = json.loads((CACHE / "text.en.json").read_text("utf-8"))
    tooltips, sim = read_items(CURRENT)
    audit = Counter()
    current = equipment(CURRENT,tooltips,sim,audit)
    updates = json.loads(Path(__file__).with_name("set_item_updates_71309.json").read_text("utf-8"))
    item_effects = read_table(CURRENT,"ItemEffect")
    use_meta = {}
    with (CURRENT / "ItemXItemEffect.csv").open(encoding="utf-8-sig", newline="") as f:
        for r in csv.DictReader(f):
            e = item_effects.get(int(r["ItemEffectID"]))
            if e and e["TriggerType"] == "0":
                use_meta[int(r["ItemID"])] = (max(0, int(e["CoolDownMSec"]), int(e["CategoryCoolDownMSec"]))/1000, abs(int(e["Charges"])))
    membership = {item: int(k) for k, s in gear_data["sets"].items() for item in s["p"]}
    sparse = read_table(CURRENT,"ItemSparse")
    registry, rows, roll_groups = {}, [], {}
    for item, name, quality, ilvl, level, cls, slot, icon, binding, lines, sub, fallback in sorted(current, key=lambda row: (row[5]==11,row[0])):
        ammo_bag = cls == 11 and slot == 18
        facts = sim.get(item,{})
        evidence = everlook.get(item,{})
        if not 0 <= quality <= 5 or not 0 <= level <= 60 or evidence.get("internal") or (
                re.search(r"\b(test|deprecated|dep|unused|monster|oldmonster|pvp test)\b",name,re.I)) or (
                cls==2 and sub in (14,20)):
            audit["internal or unsupported"]+=1
            continue
        if not journal[item] and (facts.get("phase",1)>1 or
                (quality>=4 and ilvl>=20 and level<=1 and not (binding==1 and evidence.get("source")=="quest"))):
            audit["later phase or test copy"]+=1
            continue
        raw = sparse.get(item, {})
        old = gear.get(item, [])
        old = (old + [0] * 19)[:19]
        flags = old[15]
        extra = old[18] or {}
        binding=int(raw.get("Bonding",binding or old[16]))
        db = entities.get(("Item", item), {})
        meta = db.get("S", {})
        update = updates.get(str(item), {})
        lines = lines + [[line] for line in update.get("equip", []) if line not in {p[0] for p in lines}]
        stats, effects = base_stats(facts) if fallback else gear_attributes(lines, old[12], old[9], use_meta.get(item))
        capacity = 0
        if ammo_bag:
            speed = next((m for line in lines if (m := re.fullmatch(r"Equip: Increases ranged attack speed by (\d+)%\.", line[0]))), None)
            capacity = int(raw.get("ContainerSlots", 0)) or update.get("capacity", 0) or evidence.get("slots",0)
            if not speed or not capacity or sub not in (2, 3):
                audit["unsupported bag"]+=1
                continue
            stats, effects = {"rangedHaste": int(speed[1])}, []
        stats.update(update.get("stats", {}))
        # A few live tooltips omit the physical damage line on mixed-damage items.
        # Use the recorded base range only, leaving triggered damage to the effect model.
        if cls==2 and "dps" not in stats and evidence.get("speed") and evidence.get("maxdmg"):
            stats["dps"]=round(500*(evidence["mindmg"]+evidence["maxdmg"])/evidence["speed"],4)
        suffix = (extra["sx"], extra["b"]) if "sx" in extra and extra.get("b") else None
        limit = int(raw.get("LimitCategory", extra.get("lc", facts.get("limitCategory",0))))
        if int(raw.get("MaxCount", 0)) == 1 or flags & 96 or int(raw.get("Flags_0", 0)) & 524288 or facts.get("unique"):
            limit = limit or -item
        classmask = int(raw.get("AllowableClass", extra.get("ac", 0)))
        if classmask in (-1,0,32767) and facts.get("classAllowlist"):
            classmask=sum(1<<(c-1) for c in facts["classAllowlist"])
        racelo = int(raw.get("AllowableRace_0", -1)) & 0xffffffff
        racehi = int(raw.get("AllowableRace_1", -1)) & 0xffffffff
        races = 0 if racelo == racehi == 0xffffffff else racelo + (racehi & 3) * 2**32
        faction = int(raw.get("Flags_1", 0)) & 3
        side = "H" if flags & 16 or faction == 1 else "A" if flags & 8 or faction == 2 else ""
        gated = []
        skill = rank = 0
        ability = int(raw.get("RequiredAbility", 0))
        if raw.get("RequiredSkill", "0") != "0" or "rs" in extra:
            skill, rank = extra.get("rs", [0, 0])
            skill, rank = int(raw.get("RequiredSkill", 0)) or skill, int(raw.get("RequiredSkillRank", 0)) or rank
            gated.append(f"{text['sk'].get(str(skill), 'Skill '+str(skill))} {rank}")
        rep = int(raw.get("MinFactionID", 0))
        if rep and 0 <= int(raw["MinReputation"]) < 8:
            gated.append(f"{text['fac'].get(str(rep), 'Faction '+str(rep))} ({STANDINGS[int(raw['MinReputation'])]})")
        sources = []
        def append(label, minimum=1, f="", q=0, c=0, r=0, choice=0, turn_in=0):
            src = (label, max(1, minimum), f, q, max(0, c), max(0, r), choice, turn_in)
            if src not in sources:
                sources.append(src)
        def quest(qid):
            q = entities.get(("Quest", qid), {})
            return q, q.get("S", {})
        if item == 16768:
            append("Vendor: Gorn One Eye • Timbermaw Hold (Felwood)")
            gated.append("Timbermaw Hold (Honored)")
        if item == 282283:
            # Rethiel offers this dialogue reward once per character, independent of the quest log.
            append("Exchange: Rotheap Innards • Rethiel the Greenwarden (Wetlands)", f="A", turn_in=279537)
            limit = -item
        for label, minimum, f, qid, c, r, choice in journal[item]:
            q = quest(qid)[1]
            append(label, max(minimum, q.get(4, 0)), f, qid, q.get(7, c), q.get(6, r), choice or 0)
        if not sources:
            # Prefer a Forever profession, quest or named drop. Classic-only drop leads are omitted.
            src = source_index["s"].get(str(item))
            if src and src[0] == "c" and src[1] >= 0:
                prof = source_index["t"][src[1]][0]
                if prof in ("Blacksmithing", "Leatherworking", "Tailoring", "Engineering", "Enchanting", "Alchemy", "Jewelcrafting"):
                    append(f"Craft: {prof} • {name}")
            def extra_ids(kind):
                if not evidence.get("obtainable"):
                    return []
                return [int(x) for x in re.findall(r"\b"+kind+r":(\d+)",evidence.get("source_ids",""))]
            if not sources and extra_ids("crafted") and evidence.get("profession"):
                append(f"Craft: {evidence['profession']} • {name}")
            for qid in db.get("6") or extra_ids("quest"):
                q, fields = quest(qid)
                catalog_q = quests.get(str(qid), {})
                area = fields.get(17)
                if (area in RAID_AREAS or not fields or not name_of(fields) or (qid<70000 and not catalog_q and qid not in (8221,8225))
                        or fields.get(23, 0) & 64):
                    continue
                giver_ids = q.get("2", [])
                npc_ids = giver_ids.get(1) if isinstance(giver_ids, dict) else (giver_ids[0] if giver_ids else [])
                for npc in (npc_ids or [0]):
                    giver = entities.get(("Npc", npc), {}).get("S", {})
                    place = zones.get(giver.get(9)) or zones.get(area)
                    label = "Quest: " + name_of(fields)
                    if giver:
                        label += " • " + name_of(giver)
                    if place:
                        label += " (" + place + ")"
                    if not giver and not place:
                        start = next((g for g in catalog_q.get("g", []) if g.get("n")), {})
                        if start:
                            label += " • " + start["n"][0]
                            if start.get("z"):
                                label += " (" + start["z"].replace("-", " ").title() + ")"
                    faction = catalog_q.get("s") or giver.get(13, b"").decode()
                    minimum = max(fields.get(4, 1), catalog_q.get("ml", 1))
                    quest_level = fields.get(5, 0)
                    if quest_level > minimum + 5:
                        label += f" • Level {quest_level} quest"
                    choice = 0 if any(r[0]==item for r in catalog_q.get("ri", [])) else qid
                    append(label, minimum, faction if faction in ("A","H") else "", qid,
                           fields.get(7, 0) or catalog_q.get("cl", 0), fields.get(6, 0), choice)
            if not sources and src and src[-1]=="w" and binding==2:
                append("Buy: Auction House / player trade • World drop; supply varies")
            for field, prefix in (("14", "Vendor"), ("2", "Drop")):
                counts = Counter()
                if field == "2" and level<=1 and ilvl>10:
                    continue
                def drop_order(npc):
                    data = entities.get(("Npc", npc), {}).get("S", {})
                    return abs(ilvl - (data.get(5) or data.get(4) or -100)), npc
                for npc in sorted(db.get(field) or extra_ids(prefix.lower()), key=drop_order if field=="2" else None):
                    info = entities.get(("Npc", npc), {}).get("S", {})
                    area = info.get(9)
                    place = zones.get(area)
                    friendly = info.get(13, b"").decode()
                    if not place or not name_of(info) or area in RAID_AREAS or (field == "14" and friendly not in ("A","H","AH")):
                        continue
                    f = friendly if field == "14" and friendly != "AH" else ""
                    if counts[f] < 2:
                        minimum = 1
                        if field=="2" and level<=1 and "Binds when picked up" in {line[0] for line in lines}:
                            minimum = max(1,(info.get(4) or info.get(5) or ilvl)-5)
                        append(f"{prefix}: {name_of(info)} • {place}", minimum, f)
                        counts[f] += 1
        review = 0
        if not sources:
            # A tradeable world drop need not have a named low-level farming route.
            # Its drop-level range is not the buyer's equip-level requirement.
            if binding==2 and evidence.get("obtainable") and evidence.get("source") in ("drop","world drop","container","drop, container"):
                append("Buy: Auction House / player trade • World drop; supply varies")
            elif evidence.get("obtainable") or facts.get("phase")==1:
                review=1
                append("Unverified: Acquisition not confirmed")
            else:
                audit["no availability evidence"]+=1
                continue
        # The client still contains older honor rewards and raid prototypes. Keep
        # ranked honor pieces only when the Forever PvP tables list the reward.
        if int(raw.get("RequiredPVPRank", extra.get("pr", 0))) > 0 and not journal[item]:
            audit["unlisted honor gear"]+=1
            continue
        level = max(1, level, meta.get(10, 0))
        if level <= 1 and ilvl > 10 and not all(s[3] or s[1] > 1 or s[7] for s in sources):
            # Unknown source floor on high-ilvl BoP gear is unsafe for leveling recommendations.
            if binding == 1 and item != 16768:
                level = min(60, max(1, ilvl - 5))
        if not stats and not suffix and not effects and not facts.get("setId"):
            review=1
        if not journal[item] and not evidence.get("obtainable") and not facts and (flags & 2 or 200000<=item<250000):
            review=1
        audit["browse only" if review else "eligible"]+=1
        ids = [registry.setdefault(s, len(registry)+1) for s in sources]
        roll = roll_groups.setdefault(suffix,len(roll_groups)+1) if suffix else 0
        set_id = membership.get(item,facts.get("setId",0))
        rows.append((item, name, level, ilvl, quality, slot, cls, sub, max(0,classmask), races, side,
                     limit, icon, stats, ids, ", ".join(gated), 1 if effects else 0, skill, rank, ability, roll,
                     effects, capacity, review, set_id if str(set_id) in gear_data["sets"] else 0))
    OUT.mkdir(exist_ok=True)
    with (OUT / "Catalog.lua").open("w", encoding="utf-8", newline="\n") as f:
        f.write("-- Generated by addons/tools/build_set_catalog.py. See README.md and DataNotices.txt.\nlocal _, B = ...\n")
        f.write("B.rolls = {\n")
        for tree, budget in roll_groups:
            f.write(lua(suffix_options(tree,budget,gear_data,text)) + ",\n")
        f.write("}\nB.sources = {\n")
        for source in registry:
            f.write(record("label level faction quest classes races choice turnIn", source) + ",\n")
        f.write("}\nB.items = {\n")
        for row in sorted(rows):
            f.write(record("id name level ilvl quality slot cls sub classes races faction limit icon stats sources gate effect skill rank ability roll effects capacity review setID", row) + ",\n")
        f.write("}\n")
        f.write("B.itemSets = {\n")
        present = {r[-1] for r in rows}
        for key, s in sorted(gear_data["sets"].items(), key=lambda kv: int(kv[0])):
            if int(key) not in present:
                continue
            bonuses = []
            for count, spell, *_ in s["b"]:
                bonus = set_bonus(spell, text["fx"].get(str(spell), f"Unrecorded set effect {spell}"))
                bonus["count"] = count
                bonuses.append(bonus)
            f.write(f"[{key}]=" + lua({"name": text["set"].get(key, "Set " + key), "bonuses": bonuses}) + ",\n")
        f.write("}\n")
    print(f"{len(rows)} items, {len(registry)} acquisition records")
    print(f"All {sum(audit.values())} client IDs: {dict(audit)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("addons", type=Path, help="Forever Interface/AddOns directory")
    build(parser.parse_args().addons)
