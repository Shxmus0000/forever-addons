"""Join client item identities to Forever tooltips, scaling data and raid sources."""
from collections import Counter
import csv
import json
import re

from set_item_effects import clean


def read_table(folder, table):
    with (folder/f"{table}.csv").open(encoding="utf-8-sig", newline="") as file:
        return {int(r["ID"]): r for r in csv.DictReader(file)}


def read_items(folder):
    tooltips=json.loads((folder/"spec.json").read_text("utf-8"))
    sim=json.loads((folder/"sim.json").read_text("utf-8"))["items"]
    return {r[0]:r for r in tooltips}, {r["id"]:r for r in sim}


def equipment(folder, tooltips, sim, audit):
    """The Item table is complete even for server-side items absent from ItemSparse."""
    slots={1,2,3,5,6,7,8,9,10,11,12,13,14,15,16,17,20,21,22,23,25,26,28}
    for item, raw in read_table(folder,"Item").items():
        cls,slot,sub=(int(raw[k]) for k in ("ClassID","InventoryType","SubclassID"))
        if not ((cls==11 and slot==18) or (cls in (2,4) and slot in slots)):
            audit["non-gear"]+=1
            continue
        facts=sim.get(item,{})
        row=tooltips.get(item)
        fallback=not row or any("Classic Era (" in line[0] for line in row[9])
        if fallback:
            base=facts.get("scalingOptions",{}).get("0")
            if facts.get("phase")!=1 or not base:
                audit["no Forever stats"]+=1
                continue
            row=[item,facts["name"],facts["quality"],base["ilvl"],facts.get("reqLvl",0),
                 cls,slot,int(raw["IconFileDataID"]),0,[]]
        # Inventory class/slot/subclass come from the same build as the tooltip.
        yield (*row[:5],cls,slot,*row[7:],sub,fallback)


def base_stats(facts):
    """Only baseline (upgrade 0) values. No extra damage for conditional effects."""
    base=facts["scalingOptions"]["0"]
    names=("str agi sta int heal spell arcane fire frost holy nature shadow pierce spi ap rangedAP "
           "feralAP hit crit haste armorPen expertise defense block blockValue dodge parry armor armor "
           "hp mana mp5 schoolResist schoolResist schoolResist schoolResist schoolResist").split()
    values=Counter()
    for key,value in base.get("stats",{}).items():
        index=int(key)
        if index<len(names):
            values[names[index]]+=value
        elif index==39:
            values["hp5"]+=value
    # The simulation stores the same shared stat in two columns.
    if values["spell"] and values["spell"]==values["heal"]:
        values["power"]=values.pop("spell")
        del values["heal"]
    if values["ap"] and values["rangedAP"]==values["ap"]:
        del values["rangedAP"]
    for stat,spell,rating in (("hit","spellHit",10),("crit","spellCrit",14)):
        if values[stat]:
            values[stat]=values[spell]=values[stat]/rating
    if base.get("weaponDamageMax") and facts.get("weaponSpeed"):
        values["dps"]=(base.get("weaponDamageMin",0)+base["weaponDamageMax"])/(2*facts["weaponSpeed"])
    elif base.get("unroundedDps"):
        values["dps"]=base["unroundedDps"]
    effects=[dict(text=effect.get("buffName") or "Conditional item effect",stats={},unmodeled=1)
             for effect in facts.get("itemEffects",[])]
    return clean(values), effects


def raid_sources(folder, add, bits):
    """Extract only item IDs, boss/zone names and token relationships from the local journal."""
    raids=(folder/"Systems/Raids.lua").read_text("utf-8")
    zones={boss:zone for zone,block in re.findall(r'page = "([^"]+)"[^\n]+?bosses = \{([^}]+)\}',raids)
           for boss in re.findall(r'"([^"]+)"',block)}
    drops={}
    for section in ("LOOT","RAID_TRASH"):
        data=raids.split("local "+section+" = {",1)[1].split("\n    }",1)[0]
        for name,rows in re.findall(r'\["([^"]+)"\]\s*=\s*\{(.*?)\n        \},',data,re.S):
            source=f"{name} • {zones[name]}" if section=="LOOT" else f"{name} • Raid trash"
            for item in re.findall(r"\{(\d+),",rows):
                drops[int(item)]=source
                add(int(item),"Drop: "+source,60)
    tiers=(folder/"Systems/TierSets.lua").read_text("utf-8")
    pieces=tiers.split("local SETS3 = {",1)[1].split("local T1_CHEST",1)[0]
    tokens=tiers.split("local T1_TOKENS = {",1)[1].split("\n}",1)[0]
    tokens=[list(map(int,re.findall(r"\d+",line))) for line in tokens.splitlines() if "{" in line]
    groups=dict(re.findall(r"([A-Z]+) = (\d)",tiers.split("local T1_GROUP = {",1)[1].split("}",1)[0]))
    for cls,block in re.findall(r"^    ([A-Z]+) = \{(.*?)\n    \},",pieces,re.M|re.S):
        for row in re.findall(r'\{ name = "[^"]+",[^}]+\}',block):
            for item,group in zip(re.findall(r"\b\d{6}\b",row),tokens,strict=True):
                token=group[int(groups[cls])-1]
                location=drops.get(token,"Raid boss unconfirmed")
                add(int(item),f"Exchange: Tier 1 token #{token} • {location}",60,classes=bits[cls])
