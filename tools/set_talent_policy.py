"""Reviewed utility policy for exact-budget talent planning.

Scores are relative planning utilities, not DPS percentages. Published role
allocations provide throughput preferences; leveling/PvP utility and spell
availability are separate inputs. The solver never uses a guide's point order.
"""

PROFILES = {
    'HUNTER': ['PvE Talent Build', 'Pet PvE Talent Build', 'Melee Hunter Build', 'Ranged-Only Talent Build'],
    'WARRIOR': ['Mortal Strike Two Handed Build', 'Bloodthirst Dual Wield Build', 'Shield Slam Tank Build'],
    'PALADIN': ["Light's Vigil Talent Build", 'Deep Protection Talent Build', 'Unsealed Wrath Talent Build'],
    'DRUID': ['Balance Default - Eclipse & DoTs', 'Cat DPS Talent Build', 'Restoration Default Build', 'Bear Tank Only Talent Build'],
    'PRIEST': ['The Mitigation Machine', 'Full Throttle Group Healer', 'Cookie Cutter Talent Build'],
    'SHAMAN': ['Elemental PvE Raid Maximum Throughput Talent Build', 'Solo and Dungeon Level 60 Build', 'Restoration Standard Talent Build', 'Solo and Dungeon Level 60 Build'],
    'MAGE': ['Arcane Fire Talent Build', 'Fire Arcane Talent Build', 'Deep Frost Build'],
    'WARLOCK': ['Wrack Build', 'Demonic Pact Succubus Build', 'Demonic Sacrifice Destruction Fire Talent Build'],
    'ROGUE': ['Mutilate Assassination', 'Sinister Strike Combat', 'Subtlety Bleed Build'],
}
HEALERS = {('PALADIN',1),('DRUID',3),('PRIEST',1),('PRIEST',2),('SHAMAN',3)}
TANKS = {('PALADIN',2),('WARRIOR',3),('DRUID',4),('SHAMAN',4)}

# A gate excludes a passive whose relevant trained ability is not available yet.
# Talents granting their own abilities are gated by tree investment instead.
GATES = {
    'HUNTER': {'Deadly Aspects':10, 'Pathfinding':20, 'Improved Mend Pet':12, 'Entrapment':16, 'Clever Traps':16,
        'Improved Concussive Shot':8, 'Focused Fire':10, 'Endurance Training':10,
        'Improved Revive Pet':10, 'Unleashed Fury':10, 'Bestial Swiftness':10},
    'WARRIOR': {'Improved Charge':4, 'Improved Overpower':12, 'Improved Execute':24,
        'Dual Wield Specialization':20, 'Improved Intercept':30, 'Improved Berserker Rage':30,
        'Improved Whirlwind':36, 'Improved Slam':30, 'Improved Disarm':18,
        'Improved Shield Bash':12, 'Improved Shield Wall':28, 'Improved Thunder Clap':6},
    'DRUID': {'Ferocity':10, 'Furor':10, 'Feral Swiftness':10, 'Feral Instinct':10,
        'Brutal Impact':10, 'Thick Hide':10, 'Shredding Attacks':20, 'Savage Fury':10,
        'Improved Starfire':20, 'Improved Regrowth':12, 'Improved Tranquility':30},
    'PRIEST': {'Wand Specialization':5, 'Improved Shadow Word: Pain':4,
        'Improved Psychic Scream':14, 'Improved Inner Fire':12, 'Improved Mana Burn':24},
    'ROGUE': {'Improved Gouge':6, 'Improved Ambush':18, 'Improved Sprint':10,
        'Improved Kick':12, 'Improved Kidney Shot':30, 'Vile Poisons':20,
        'Improved Poisons':20, 'Improved Expose Armor':14, 'Improved Slice and Dice':10},
    'MAGE': {'Wand Specialization':5, 'Improved Blizzard':20, 'Improved Cone of Cold':26,
        'Improved Scorch':22, 'Improved Counterspell':24, 'Improved Flamestrike':16,
        'Improved Frost Nova':10, 'Improved Fire Blast':6},
    'SHAMAN': {'Improved Ghost Wolf':20, 'Improved Reincarnation':30,
        'Improved Lightning Shield':8, 'Call of Flame':10},
    'WARLOCK': {'Improved Voidwalker':10, 'Improved Sayaad':20, 'Improved Felhunter':30,
        'Improved Health Funnel':12, 'Improved Imp':1, 'Improved Drains':14},
    'PALADIN': {"Guardian's Favor":10, 'Improved Hammer of Justice':8, 'Improved Righteous Fury':10},
}

# Per-rank utility overrides. High-value single-point tools compete with their
# full prerequisite cost, rather than being greedily taken after filler points.
PVP = {
    'HUNTER': {'Hawk Eye':18,'Improved Concussive Shot':11,'Endurance Training':16,
        'Focused Fire':14,'Unleashed Fury':20,
        'Survivalist':15,'Improved Wing Clip':14,'Entrapment':12,'Scatter Shot':110,
        'Deterrence':36,'Surefooted':20,'Intimidation':75,'Bestial Swiftness':35,
        'Improved Revive Pet':5,'Improved Tracking':0,'Lone Wolf':0},
    'WARRIOR': {'Cruelty':17,'Deflection':12,'Improved Charge':15,'Improved Overpower':20,
        'Improved Tactical Mastery':15,'Piercing Howl':70,'Iron Will':13,
        'Improved Hamstring':22,'Mortal Strike':120,'Improved Intercept':24,'Concussion Blow':65},
    'PALADIN': {"Guardian's Favor":24,'Spiritual Focus':14,'Improved Hammer of Justice':25,
        'Pursuit of Justice':32,'Unyielding Faith':18,'Stoicism':20,'Repentance':100,
        'Vindication':17,'Holy Shock':100,'Seal of Command':70},
    'DRUID': {"Nature's Focus":15,"Nature's Reach":24,'Improved Entangling Roots':18,
        'Feral Swiftness':30,'Brutal Impact':22,'Feral Charge':90,'Thick Hide':10,
        'Natural Shapeshifter':20,"Nature's Swiftness":100,'Swiftmend':85},
    'PRIEST': {'Blackout':19,'Martyrdom':24,'Twin Disciplines':16,'Mental Strength':13,
        'Improved Psychic Scream':25,'Silence':110,'Shadow Reach':27,'Spirit Tap':1,
        'Improved Power Word: Shield':22,'Soul Warding':75,'Penance':100,'Spell Warding':14},
    'ROGUE': {'Master of Deception':20,'Camouflage':22,'Opportunity':17,'Improved Ambush':25,
        'Improved Gouge':20,'Dirty Tricks':25,'Improved Sprint':24,'Improved Kick':25,
        'Preparation':110,'Premeditation':70,'Cold Blood':65,'Remorseless Attacks':2},
    'MAGE': {'Improved Frostbolt':17,'Frostbite':26,'Permafrost':24,'Improved Frost Nova':27,
        'Frost Warding':3,'Precision':15,'Ice Shards':15,
        'Arctic Reach':28,'Ice Block':100,'Cold Snap':100,'Ice Barrier':110,'Shatter':30,
        'Improved Counterspell':40,'Impact':25,'Flame Throwing':22,'Presence of Mind':90},
    'SHAMAN': {"Earth's Grasp":28,'Improved Ghost Wolf':38,'Eye of the Storm':25,
        'Elemental Warding':20,'Earthbound':95,'Elemental Reach':25,"Nature's Swiftness":100,
        'Healing Focus':24,'Natural Grace':20},
    'WARLOCK': {'Improved Corruption':21,'Demonic Embrace':19,'Molten Skin':15,
        'Grim Reach':23,'Fel Concentration':26,'Curse of Exhaustion':95,'Soul Link':130,
        'Fel Domination':75,'Master Summoner':25,'Shadowburn':80,'Improved Voidwalker':3},
}
LEVELING = {
    'HUNTER': {'Deadly Aspects':22,'Focused Fire':24,'Endurance Training':10,
        'Unleashed Fury':25,'Bestial Swiftness':32,'Summon Hawk':120,'Pathfinding':27,
        'Improved Revive Pet':8,'Bestial Wrath':140,'Lethal Attacks':17},
    'WARRIOR': {'Cruelty':23,'Improved Rend':15,'Improved Overpower':24,'Anger Management':35,
        'Sweeping Strikes':110,'Mortal Strike':140,'Bloodthirst':140,'Unbridled Wrath':14},
    'PALADIN': {'Benediction':19,'Sanctified Judgement':26,'Improved Judgement':23,
        'Seal of Command':90,'Pursuit of Justice':35,'Holy Conduit':24,'Divine Strength':17},
    'DRUID': {'Ferocity':23,'Feral Swiftness':30,'Feral Charge':45,'Savage Fury':28,
        'Predatory Discipline':65,'Leader of the Pack':110,'Shifting Power':100},
    'PRIEST': {'Wand Specialization':70,'Spirit Tap':35,'Improved Shadow Word: Pain':25,
        'Meditation':27,'Mind Flay':65,'Shadowform':250,'Improved Mind Blast':16},
    'ROGUE': {'Remorseless Attacks':28,'Efficient Strikes':29,'Precision':26,'Deflection':18,
        'Riposte':60,'Improved Sprint':21,'Blade Flurry':120,'Adrenaline Rush':150},
    'MAGE': {'Improved Frostbolt':24,'Frostbite':23,'Permafrost':17,'Ice Lance':90,
        'Ice Barrier':150,'Ice Block':70,'Shatter':30,'Arcane Concentration':20},
    'SHAMAN': {'Thundering Strikes':22,'Mental Dexterity':25,'Improved Lightning Shield':24,
        'Shamanistic Focus':75,'Improved Ghost Wolf':38,'Stormstrike':120,'Water Shield':65},
    'WARLOCK': {'Improved Corruption':38,'Improved Life Tap':30,'Unholy Power':25,
        'Demonic Energies':32,'Soul Harvest':17,'Fel Concentration':28,'Improved Drains':22,
        'Siphon Life':100,'Soul Siphon':24,'Wrack':140},
}

def policy(data, cls, profile, mode, level):
    build = next(b for b in data['builds'] if b['name']==PROFILES[cls][profile-1])
    primary = (profile-1) if profile<=3 else (2 if cls=='HUNTER' else 1)
    support = (cls,profile) in HEALERS or (cls,profile) in TANKS
    talents = data['talents']
    result = {}
    for t, digit in zip(talents, build['target']):
        code,name,tree,cap,*_ = t
        # Guide membership supplies a role prior, independent of its ordering.
        rank = int(digit)
        value = (10 if cap>1 else 48) if rank else 1
        if tree==primary: value += 3
        if mode=='PvE' and level<60 and not support:
            value = LEVELING.get(cls,{}).get(name,value)
        if mode=='PvP':
            value = PVP.get(cls,{}).get(name,value)
            if cls=='HUNTER' and name=='Deadly Aspects': value=18
        # Keep each chosen role coherent. Utility in other trees remains available,
        # but damage-role talents should not displace healing/tanking essentials.
        if support and tree!=primary: value=min(value,9)
        if cls=='HUNTER' and profile!=3 and tree==2 and name in (
                'Savage Strikes',"Predator's Edge","Survivalist's Discipline",'Strider Kick','Lacerating Strikes'):
            value=0
        if cls=='HUNTER' and profile==3 and tree==1: value=min(value,7)
        if cls=='HUNTER' and profile==1 and name=='Lone Wolf': value=0
        if cls=='DRUID' and profile==4:
            value={'Thick Hide':27,'Natural Reaction':30,'Feral Instinct':27,'Feral Charge':65,
                'Primal Bite':0,'Rend and Tear':4,'Shredding Attacks':0}.get(name,value)
        if cls=='SHAMAN' and profile==4:
            value={"Earth's Grasp":20,'Guardian Totems':23,'Anticipation':26,'Toughness':24,
                'Shamanistic Focus':60,'Stormstrike':70,'Improved Lightning Shield':27}.get(name,value)
        if cls=='PRIEST' and level>=40 and mode=='PvE' and profile==3 and name=='Wand Specialization': value=9
        if cls=='HUNTER' and name=='Improved Tracking' and mode=='PvP': value=14 if level>=10 else 0
        # Do not invest in a passive solely for an ability learned above the target.
        maximum = 0 if level<GATES.get(cls,{}).get(name,1) or value==0 else cap
        values=tuple(value for _ in range(cap))
        if cls=='HUNTER' and mode=='PvP' and name=='Endurance Training':
            values=(16,16,16,9,9)
        result[code]=(values,maximum)
    return result,build,primary
