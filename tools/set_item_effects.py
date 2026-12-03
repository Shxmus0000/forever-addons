"""Conservative tooltip effect extraction. Unknown clauses stay visible, never become stats.

Only unconditional clauses use the flat-stat parser. Proc rates absent from the
snapshot are explicitly estimates; complex triggers remain reviewable in game.
"""
import re
from collections import Counter

NUMBER = r"(\d+(?:\.\d+)?)"
PRIMARY = {"strength": "str", "agility": "agi", "intellect": "int", "spirit": "spi",
           "stamina": "sta", "armor": "armor", "health": "hp", "mana": "mana",
           "parry rating": "parry", "dodge rating": "dodge", "expertise rating": "expertise",
           "haste rating": "haste", "block rating": "block", "attack power": "ap"}


def clean(stats):
    return {k: int(v) if int(v) == v else round(v, 4) for k, v in stats.items() if v}


def passive(text, universal=()):
    s = text.lower().strip().rstrip(".")
    result = Counter()
    m = re.fullmatch(r"([+-]?\d+(?:\.\d+)?) (.+)", s)
    if m:
        n, stat = float(m[1]), m[2]
        if stat in PRIMARY:
            return {PRIMARY[stat]: n}
        if stat == "all stats":
            return {k: n for k in ("str", "agi", "sta", "int", "spi")}
        if stat in ("ranged attack power", "attack power in cat, bear, and dire bear forms only"):
            return {"rangedAP" if stat.startswith("ranged") else "feralAP": n}
        if stat == "melee attack power":
            return {"meleeAP": n}
        if re.fullmatch(r"(fire|frost|shadow|arcane|nature|holy) spell damage", stat):
            return {stat.split()[0]: n}
        if stat.endswith(" resistance"):
            # School-specific resistance is deliberately not valued as all-school resistance.
            return {"schoolResist": n}
    m = re.fullmatch(NUMBER + r" armor", s)
    if m:
        return {"armor": float(m[1])}
    # Combined healing/damage must not count full healing as spell power.
    m = re.fullmatch(r"increases healing done by (?:spells and effects|magical spells and effects) by up to " + NUMBER +
                     r" and damage done by up to " + NUMBER, s)
    if m:
        return {"heal": float(m[1]), "spell": float(m[2])}
    m = re.fullmatch(r"increases healing done by up to " + NUMBER + r" and damage done by up to " + NUMBER +
                     r" for all magical spells and effects", s)
    if m:
        return {"heal": float(m[1]), "spell": float(m[2])}
    patterns = (
        ("ap", r"increases (?:your )?(?:melee and ranged )?attack power by " + NUMBER),
        ("rangedAP", r"increases (?:your )?ranged attack power by " + NUMBER),
        ("meleeAP", r"increases (?:your )?melee attack power by " + NUMBER),
        ("power", r"increases (?:damage and healing done by magical spells and effects|spell damage and healing) by (?:up to )?" + NUMBER),
        ("spell", r"increases damage done by magical spells and effects by (?:up to )?" + NUMBER),
        ("heal", r"increases healing done by spells and effects by (?:up to )?" + NUMBER),
        ("mp5", r"restores " + NUMBER + r" mana per 5 sec"),
        ("hp5", r"restores " + NUMBER + r" health per 5 sec"),
        ("defense", r"increased defense \+?" + NUMBER),
        ("blockValue", r"increases the block value of your shield by " + NUMBER),
        ("expertisePct", r"reduces the chance for your attacks to be dodged or parried by " + NUMBER + "%"),
        ("pierce", r"(?:decreases the magical resistances of your spell targets by|your spells pierce) " + NUMBER + r"(?: spell resistance)?"),
        ("attackHaste", r"increases your attack speed by " + NUMBER + "%"),
        ("spellHaste", r"increases your (?:casting|spell casting) speed by " + NUMBER + "%"),
        ("dodgePct", r"increases your chance to dodge an attack by " + NUMBER + "%"),
        ("parryPct", r"increases your chance to parry an attack by " + NUMBER + "%"),
        ("blockPct", r"increases your chance to block attacks with a shield by " + NUMBER + "%"),
        ("damage", r"\+?" + NUMBER + r" weapon damage"),
    )
    for key, pattern in patterns:
        m = re.fullmatch(pattern, s)
        if m:
            return {key: float(m[1])}
    m = re.fullmatch(r"increases damage done by (fire|frost|shadow|arcane|nature|holy) spells and effects by up to " + NUMBER, s)
    if m:
        return {m[1]: float(m[2])}
    m = re.fullmatch(r"improves your chance to (get a critical strike|hit)( with spells| with all spells and attacks)? by " + NUMBER + "%", s)
    if m:
        key = "crit" if m[1] == "get a critical strike" else "hit"
        spell = "spellCrit" if key == "crit" else "spellHit"
        n = float(m[3])
        if m[2] == " with spells":
            return {spell: n}
        result[key] = n
        if m[2] == " with all spells and attacks" or (32 if key == "crit" else 31) in universal:
            result[spell] = n
        return dict(result)
    return {}


def effect(text, cooldown=0, charges=0, universal=()):
    kind, _, body = text.partition(":")
    body = body.strip()
    low = body.lower().rstrip(".")
    row = {"text": text, "stats": {}}
    if cooldown:
        row["cooldown"] = cooldown
    if charges:
        row["charges"] = abs(charges)
    if kind == "Equip":
        row["stats"] = passive(body, universal)
        # Count the guaranteed portion of a mixed tooltip, but never turn an
        # entirely creature/area-restricted AP bonus into unconditional AP.
        m = re.fullmatch(r"\+" + NUMBER + r" attack power(?:\. this effect is (?:doubled|tripled) in .+ areas|, doubled against .+)", low)
        if m:
            row["stats"] = {"ap": float(m[1])}
            row["unmodeled"] = 1
            row["note"] = "Base attack power included. The additional area/target-specific bonus is not included."
    elif kind == "Chance on hit":
        m = re.fullmatch(r"(?:\w+\s+)*the target for " + NUMBER + r" (?:fire|frost|nature|shadow|arcane|holy) damage", low)
        if m:
            row["stats"] = {"weaponProc": float(m[1])}
            row["note"] = "Estimated at 1 proc/minute while attacking with this weapon; proc rate is unverified."
            row["estimated"] = 1
    elif kind == "Use":
        if low.startswith("dispels polymorph effects on a friendly target"):
            m = re.search(r"restores " + NUMBER + r" health and " + NUMBER + " mana", low)
            if m:
                row["stats"] = {"polyCleanse": 1, "useHealth": float(m[1]), "useMana": float(m[2])}
                row["note"] = "Conditional friendly-target cleanse/heal; PvP values one ready use. Charges require replacement crafts."
        elif "loss of control" in low or low.startswith("dispels all immobilizing") or re.fullmatch(
                r"dispels all (?:charm|fear|polymorph|stun|immobilizing|movement impairing)(?:, | and | effects|charm|fear|polymorph|stun|immobilizing|movement impairing)*", low):
            row["stats"] = {"freedom": 1}
            row["note"] = "PvP control-break utility; availability and the opponent matter."
        elif re.fullmatch(r"absorbs " + NUMBER + r" damage(?:\. lasts \d+ sec)?", low):
            row["stats"] = {"absorb": float(re.search(NUMBER, low)[1])}
            row["note"] = "Ready-use absorb value; uptime depends on cooldown and incoming damage."
        elif cooldown:
            m = re.fullmatch(r"restores " + NUMBER + r" (health|mana) every " + NUMBER + r" sec for " + NUMBER + r" sec", low)
            if m:
                # Average over cooldown, not an entire channel treated as instant burst health.
                row["stats"] = {"hp5" if m[2] == "health" else "mp5": float(m[1])*float(m[4])/float(m[3])*5/cooldown}
                row["note"] = "Average over cooldown; requires the full channel."
            else:
                timed = re.sub(r"\. effect lasts for ", " for ", low)
                m = re.fullmatch(r"(.+) for " + NUMBER + r" sec", timed)
                if m:
                    stats = passive(m[1], universal)
                    if stats:
                        row["stats"] = {k: n*float(m[2])/cooldown for k, n in stats.items()}
                        row["note"] = "Average over cooldown; assumes use whenever ready."
    if not row["stats"]:
        row["unmodeled"] = 1
        row["note"] = "Not included in points: trigger, uptime or role value is not modeled."
    row["stats"] = clean(row["stats"])
    return row


def gear_attributes(lines, effects=(), raw_stats=(), use_meta=None):
    stats, details = Counter(), []
    universal = {stat for stat, _ in (raw_stats or [])}
    uses = [cd/1000 for trigger, _, cd in (effects or []) if trigger == 0 and cd > 0]
    cooldown, charges = use_meta or (uses[0] if len(uses) == 1 else 0, 0)
    for parts in lines:
        text = parts[0].strip()
        if text.startswith(("Equip:", "Use:", "Chance on hit:")):
            details.append(effect(text, cooldown if text.startswith("Use:") else 0,
                                  charges if text.startswith("Use:") else 0, universal))
        else:
            stats.update(passive(text))
            m = re.fullmatch(r"\((\d+(?:\.\d+)?) damage per second\)", text)
            if m:
                stats["dps"] = float(m[1])
    # The displayed DPS in the source tooltip can be stale. Damage range/speed is authoritative.
    for parts in lines:
        m = re.fullmatch(r"(\d+(?:\.\d+)?) - (\d+(?:\.\d+)?) Damage", parts[0])
        speed = re.fullmatch(r"Speed (\d+(?:\.\d+)?)", (parts[2] or "") if len(parts) > 2 else "")
        if m and speed and float(speed[1]):
            stats["dps"] = (float(m[1])+float(m[2]))/2/float(speed[1])
    return clean(stats), details


def set_bonus(spell, text):
    if spell == 1291796:
        return {"text": "Below 25% health: restore 100 health and mana over 5 sec (5 min cooldown).",
                "stats": {"reserveHealth": 100, "reserveMana": 100}, "cooldown": 300,
                "note": "PvP values one ready emergency trigger; PvE averages over the 5 min cooldown."}
    row = effect("Equip: " + text)
    row["text"] = text
    return row
