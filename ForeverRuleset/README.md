# Forever Ruleset

Hover over a player in the world or on a unit frame to see a **Ruleset** line. A known match reads **Normal (same as you)**, for example. The only interface is the native player tooltip.

* **Not on your ruleset** means WoW explicitly flagged incompatible rulesets, or the addon knows both rulesets and they differ. WoW can mix rulesets in a battleground without flagging a mismatch. On a first encounter, the tooltip shows **Unknown** unless there is evidence about that character.
* A guildmate or member of your own premade group shares your ruleset. The addon checks your premade separately from the battleground team and remembers players from regular parties and raids outside instances.
* **Seen on Normal** means you encountered that player in the ordinary open world on Normal. The addon checks visible players of either faction when you hover or their nameplates appear. It can remember them when you meet again in a battleground.
* **PvP · Battle.net**, for example, comes from an online friend's in-game Battle.net status. The addon looks up the hovered character by GUID and reads a recognized ruleset in their Forever status. It works with the English ruleset labels even when the friend uses no addons.
* Other copies of Forever Ruleset can announce their player's own ruleset to their group when WoW permits addon messages. These labels say **shared**. Instance chat restrictions can prevent this during a battleground.
* **Unknown** means the addon has no usable evidence. A battleground teammate, a PvP flag, a surname, and an opponent's faction each tell you too little to identify a ruleset. A guild recruit must also be on your faction.

The addon reads your own ruleset in the open world. Type `/frules` to see what it detected. If necessary, use `/frules normal`, `/frules pvp`, `/frules rp`, `/frules rp-pvp` or `/frules hardcore` to set your character's ruleset. Use `/frules auto` to resume automatic detection. Each character remembers up to 512 players for 30 days. Everything runs inside WoW.

In a battleground the tooltip can also show **Recent chat** for one minute. **Whisper sent** means WoW acknowledged a whisper you sent to that teammate. **Player not found** means WoW reported a name lookup failure for their full name. Both describe the earlier event. Only the **Ruleset** line tells you whether there is evidence of a match. Hovering sends no whisper or invite.
