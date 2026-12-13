"""Build enchant, recipe and purchase facts for the shipped Forever gear catalogue."""
import argparse
from collections import Counter, defaultdict
import csv
import re
from pathlib import Path
from build_set_catalog import ROOT, CACHE, CURRENT, OUT, LuaRuntime, lua, read_questie, name_of
from set_item_database import read_items

PROF = {164:"Blacksmithing", 165:"Leatherworking", 171:"Alchemy", 197:"Tailoring",
        202:"Engineering", 333:"Enchanting", 755:"Jewelcrafting"}
STATS = {3:"agi",4:"str",5:"int",6:"spi",7:"sta",12:"defense",13:"dodge",14:"parry",
         15:"block",31:"hit",32:"crit",36:"haste",37:"expertise",38:"ap",39:"rangedAP",
         41:"heal",42:"spell",43:"mp5",45:"power",48:"blockValue",84:"holy",85:"fire",
         86:"nature",87:"frost",88:"shadow",89:"arcane"}
PRIMARY = {0:"str",1:"agi",2:"sta",3:"int",4:"spi"}
SCHOOLS = {2:"holy",4:"fire",8:"nature",16:"frost",32:"shadow",64:"arcane",126:"spell"}
# Repeatable Burning Steppes libram turn-ins. A helper may apply the reward in trade.
LIBRAM = {4484:[11737,1,11754,1,11951,4,11567,4], 4481:[11733,1,11754,1,11952,4,8411,1],
          4482:[11734,1,11754,1,11564,4,11753,1],4463:[11732,1,11754,1,11752,1,8424,1]}

def read(table):
    files = list(CURRENT.glob(f"{table}.csv")) or list(CACHE.glob(f"{table}-71037.csv")) or list(
        (ROOT/"work/profession-profit-reference").glob(f"{table}-1.60.1.71037.csv"))
    with files[0].open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))

def index(table, key="ID"):
    return {int(r[key]):r for r in read(table)}

def extract(aura, stat, value, out):
    if aura == 29:
        for key in (PRIMARY.values() if stat == -1 else [PRIMARY.get(stat)]):
            if key: out[key] += value
    elif aura == 13 and stat in SCHOOLS: out[SCHOOLS[stat]] += value
    elif aura == 135: out["heal"] += value
    elif aura == 22: out["armor" if stat == 1 else "resist"] += value
    elif aura in (31,26,35,116,85,124,49,52,57):
        key = {31:"speed",26:"unused",35:"mana" if stat==0 else "unused",116:"unused",
               85:"mp5" if stat==0 else "unused",124:"rangedAP",49:"dodgePct",52:"crit",57:"spellCrit"}[aura]
        if key != "unused": out[key] += value
    elif aura == 34: out["hp"] += value
    elif aura == 99: out["ap"] += value

def build(folder):
    game = LuaRuntime()
    namespace = game.table()
    game.execute((OUT/"Catalog.lua").read_text("utf-8"),"FSB",namespace)
    items = {r.id:r for r in namespace["items"].values()}
    sparse = index("ItemSparse")
    skills = index("SkillLineAbility","Spell")
    spellnames = index("SpellName")
    enchantments = index("SpellItemEnchantment")
    equip = index("SpellEquippedItems","SpellID")
    reagents = index("SpellReagents","SpellID")
    effects = defaultdict(list)
    for r in read("SpellEffect"):
        if r["DifficultyID"]=="0": effects[int(r["SpellID"])].append(r)
    item_effects = index("ItemEffect")
    applicators = defaultdict(list)
    for r in read("ItemXItemEffect"):
        effect = item_effects.get(int(r["ItemEffectID"]))
        if effect and effect["TriggerType"]=="0":
            applicators[int(effect["SpellID"])].append(int(r["ItemID"]))
    def mats(spell):
        r = reagents.get(spell,{})
        return [x for i in range(8) if int(r.get(f"Reagent_{i}",0))>0
                for x in (int(r[f"Reagent_{i}"]),int(r[f"ReagentCount_{i}"]))]
    craft = {}
    for s,rows in sorted(effects.items()):
        prof = PROF.get(int(skills.get(s,{}).get("SkillLine",0)))
        if not prof: continue
        for r in rows:
            product=int(r["EffectItemType"])
            if r["Effect"]=="24" and product in sparse and mats(s):
                craft.setdefault(product,dict(spell=s,prof=prof,mats=mats(s),
                                              yieldCount=max(1,int(float(r["EffectBasePointsF"])))))
    entities,zones=read_questie(folder/"QuestieDB")
    upgrades=[]
    used=set()
    for s,rows in sorted(effects.items()):
        r=next((x for x in rows if x["Effect"]=="53"),None)
        if not r or s not in equip: continue
        e=enchantments[int(r["EffectMiscValue_0"])]
        name=spellnames[s]["Name_lang"]
        app=next((i for i in applicators[s] if i in sparse and
                  ("scope" in sparse[i]["Display_lang"].lower() or "Armor Kit" in sparse[i]["Display_lang"]
                   or "Lesser Arcanum" in sparse[i]["Display_lang"])),0)
        ench=int(skills.get(s,{}).get("SkillLine",0))==333 and name.startswith("Enchant ")
        if not (ench or app):continue
        # These seasonal or raid crafts have no verified pre-raid Forever route.
        if 400000 <= s < 1200000 or s in (1217206,1235011,1237064,1306907):continue
        gear=equip[s]
        out=dict(spell=s,enchant=int(e["ID"]),name=name,cls=int(gear["EquippedItemClass"]),
                 inv=int(gear["EquippedItemInvTypes"]),sub=int(gear["EquippedItemSubclass"]),
                 ilvl=int(e["ItemLevelMin"]),level=int(e["MinLevel"]))
        stats=Counter()
        for i in range(3):
            kind,arg,points=(int(e[f"{k}_{i}"]) for k in ("Effect","EffectArg","EffectPointsMin"))
            if kind==5 and arg in STATS: stats[STATS[arg]]+=points
            elif kind==2: stats["damage"]+=points
            elif kind==4: stats["armor" if arg==0 else "resist"]+=points
            elif kind==3:
                for a in effects[arg]:
                    if a["Effect"]=="6":
                        aura, mask = int(a["EffectAura"]), int(a["EffectMiscValue_0"])
                        extract(aura,mask,float(a["EffectBasePointsF"]),stats)
                        if aura==22 and mask in SCHOOLS:
                            out["resistance"]=("All Resistances" if mask==126 else SCHOOLS[mask].title()+" Resistance")
        if s==20034: stats["procStr"]=100
        if s==13898: stats["fireProc"]=40
        if not stats:continue
        if app:
            item=sparse[app]
            out.update(kit=app,name=item["Display_lang"])
            if "Scope" in out["name"]:
                out["ilvl"]=max(out["ilvl"],int(item["RequiredLevel"]))
            if "Arcanum" in out["name"]:
                quests=entities.get(("Item",app),{}).get("6",[])
                q=next((q for q in quests if q in LIBRAM),None)
                if not q:continue
                out.update(name=out["name"]+" ("+e["Name_lang"]+")",mats=LIBRAM[q],fee=300000,
                           route=name_of(entities["Quest",q]["S"])+" • Mathredis Firestar, Flame Crest, Burning Steppes")
            elif app in craft:
                out["route"]=craft[app]["prof"]+" • craft or buy the finished item"
                used.add(app)
            else:continue
        else:
            if not mats(s):continue
            out.update(mats=mats(s),route="Enchanter • provide reagents and use the trade window")
            if "Grand " in name:
                out.update(skill=333,rank=280,route="Own Enchanting 280 • learn and apply the formula")
        out["stats"]=dict(stats)
        upgrades.append({k:v for k,v in out.items() if v!=0})

    recipes={i:r for i,r in craft.items() if i in items or i in used}
    material_ids={i for r in [*recipes.values(),*upgrades] for i in r.get("mats",[])[::2]}
    material_ids.update(source.turnIn for source in namespace.sources.values() if source.turnIn)
    names={i:sparse[i]["Display_lang"] for i in material_ids|used|set(items) if i in sparse}
    # The tradable exchange item is visible in the Forever tooltip export but absent from ItemSparse.
    names[279537]="Rotheap Innards"
    material_routes={}
    for i in material_ids:
        data=entities.get(("Item",i),{})
        if i in craft:
            material_routes[i]=craft[i]["prof"]+" • "+sparse[i]["Display_lang"]
        for field,prefix in (("14","Vendor"),("2","Drop")):
            for npc in data.get(field,[])[:1]:
                info=entities.get(("Npc",npc),{}).get("S",{})
                if name_of(info):
                    material_routes.setdefault(i,prefix+" • "+name_of(info)+" • "+zones.get(info.get(9),""))
        for qid in data.get("6",[])[:1]:
            quest=entities.get(("Quest",qid),{}).get("S",{})
            if name_of(quest):
                material_routes.setdefault(i,"Quest • "+name_of(quest)+" • "+zones.get(quest.get(17),"quest #"+str(qid)))
        special={279537:"Buy on the Auction House or loot Nightveiled Rotheap in the Wetlands",
                 11952:"Cleanse Corrupted Night Dragon plants in Felwood using Cenarion Plant Salve",
                 11951:"Cleanse Corrupted Whipper Root plants in Felwood using Cenarion Plant Salve",
                 8411:"A Boar's Vitality • Bloodmage Drazial, Blasted Lands",
                 8424:"Vulture's Vigor • Bloodmage Lynnore, Blasted Lands",
                 11752:"Dark Coffer • Blackrock Depths",
                 11753:"Dark Coffer • Blackrock Depths",
                 11567:"Crystal Force • Eastern Crystal Pylon, Un'Goro Crater",
                 11564:"Crystal Ward • Western Crystal Pylon, Un'Goro Crater"}
        if i in special:material_routes[i]=special[i]
        if i in sparse and int(sparse[i]["Bonding"]) in (1,4):
            material_routes[i]="Bound reagent • collect on the crafter; "+material_routes.get(i,"check quest or drop")
    prices={}
    for i in set(items)|material_ids:
        r=sparse.get(i)
        if not r or int(r["BuyPrice"])<=0:continue
        if i in items and not any(namespace.sources[idx].label.startswith("Vendor:") for idx in items[i].sources.values()):
            continue
        sellers=entities.get(("Item",i),{}).get("14",[])
        if sellers or i==16768:
            prices[i]=[int(r["BuyPrice"]), max(1,int(r["VendorStackCount"]))]
    pvp={}
    ns=game.eval("{Constants={ALBA_FAIRMOON_LOCATION='Mount Hyjal'}}")
    game.execute((folder/"ForeverDungeonJournal/Data/PvPRewards.lua").read_text("utf-8"),"FDJ",ns)
    honor=ns.PVP_HONOR
    for side in ("Alliance","Horde"):
        for row in [*honor.weapons[side].values(),*(r for group in honor.ranks[side].values() for r in group.values())]:
            if row[2]:pvp[row[1]]=[row[i] for i in range(2,len(row)+1)]
        for group in honor.sets[side].values():
            for variant in group.values():
                for j in range(2,len(variant)+1):
                    slot,rare,epic=(variant[j][k] for k in (1,2,3))
                    pvp[rare]=[honor.slotCost[slot][i] for i in range(1,4)]
                    seal=honor.seals[slot]
                    if seal:pvp[epic]=[seal[3],0,0,rare,seal[1]]
    for arr in pvp.values():
        for i in arr[1:2]+arr[3:]:
            if i in sparse:names[i]=sparse[i]["Display_lang"]
    with (OUT/"Upgrades.lua").open("w",encoding="utf-8",newline="\n") as f:
        f.write("-- Generated by build_set_upgrades.py from the Forever client tables.\nlocal _, B = ...\n")
        f.write("B.enchants = {\n"+"".join(lua(row)+",\n" for row in upgrades)+"}\n")
        speed={i:int(sparse[i]["ItemDelay"])/1000 for i in items if i in sparse and int(sparse[i]["ItemDelay"])>0}
        binding={i:int(sparse[i]["Bonding"]) for i in set(items)|used|material_ids if i in sparse}
        tooltips,sim=read_items(CURRENT)
        for i in items.keys()-sparse.keys():
            if i in tooltips:
                row=tooltips[i]
                binding[i]=row[8]
                for part in row[9]:
                    match=re.fullmatch(r"Speed (\d+(?:\.\d+)?)",part[2] or "") if len(part)>2 else None
                    if match:
                        speed[i]=float(match[1])
            if i not in speed and sim.get(i,{}).get("weaponSpeed"):
                speed[i]=sim[i]["weaponSpeed"]
        for key,rows in [("recipes",recipes),("materialNames",names),("materialRoutes",material_routes),
                         ("basePrices",prices),("honorCosts",pvp),("itemSpeed",speed),("binding",binding)]:
            f.write("B."+key+" = {\n")
            for i,val in sorted(rows.items()):f.write(f"[{i}]="+lua(val)+",\n")
            f.write("}\n")
    print(f"{len(upgrades)} permanent enchants, {len(recipes)} recipes, {len(pvp)} honor prices")

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("addons",type=Path)
    build(parser.parse_args().addons)
