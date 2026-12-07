# Forever Ruleset

Hover over a player in the world or on a unit frame to see a **Ruleset** line. A known match reads **Normal (same as you)**, for example. The only interface is the native player tooltip.

* **Not on your ruleset** means WoW explicitly flagged incompatible rulesets, or the addon knows both rulesets and they differ. The built-in check works on a first encounter even if the other player has never installed the addon. In a mixed battleground, WoW can allow players to share the same space without flagging a mismatch.
* A guildmate or member of your own premade group shares your ruleset. The addon checks your premade separately from the battleground team and remembers players from regular parties and raids outside instances.
* Nearby friendly players encountered within trade range in the open world can appear later as **Seen on Normal**, or the corresponding ruleset. This is an observation. It is labelled separately from a guild or group match.
* Other copies of Forever Ruleset can announce their player's own ruleset to their group when WoW permits addon messages. These labels say **shared**. Instance chat restrictions can prevent this during a battleground.
* **Unknown** means the addon has no usable evidence. A battleground teammate, a PvP flag, a surname, and an opponent's faction each tell you too little to identify a ruleset. A guild recruit must also be on your faction.

The addon reads your own ruleset in the open world. Type `/frules` to see what it detected. If necessary, use `/frules normal`, `/frules pvp`, `/frules rp`, `/frules rp-pvp` or `/frules hardcore` to set your character's ruleset. Use `/frules auto` to resume automatic detection. Recent observations are kept per character for up to 30 days, with a limit of 512 names. Everything runs inside WoW.
