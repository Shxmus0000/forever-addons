# Forever Ruleset

Hover over a player in the world or on a unit frame to see a **Ruleset** line. A known match reads **Normal (same as you)**, for example. The only interface is the native player tooltip.

* **Not on your ruleset** means WoW explicitly flagged incompatible rulesets, or the addon knows both rulesets and they differ. The built-in check works on a first encounter even if the other player has never installed the addon. In a mixed battleground, WoW can allow players to share the same space without flagging a mismatch.
* A guildmate or member of your own premade group shares your ruleset. The addon checks your premade separately from the battleground team and remembers players from regular parties and raids outside instances.
* **Seen on Normal** means you encountered that player in the ordinary open world on Normal. The addon checks visible players of either faction when you hover or their nameplates appear. It can remember them when you meet again in a battleground.
* **Guild seen on Normal** means you previously saw a member of that guild in the open world on Normal. This can identify a likely match the first time you meet a different member in a battleground. It requires WoW to show their current guild.
* **PvP · Battle.net**, for example, comes from an online friend's in-game Battle.net status. The addon looks up the hovered character by GUID and reads a recognized ruleset in their Forever status. It works with the English ruleset labels even when the friend uses no addons.
* Other copies of Forever Ruleset can announce their player's own ruleset to their group when WoW permits addon messages. These labels say **shared**. Instance chat restrictions can prevent this during a battleground.
* **Unknown** means the addon has no usable evidence. A battleground teammate, a PvP flag, a surname, and an opponent's faction each tell you too little to identify a ruleset. A guild recruit must also be on your faction.

The addon reads your own ruleset in the open world. Type `/frules` to see what it detected. If necessary, use `/frules normal`, `/frules pvp`, `/frules rp`, `/frules rp-pvp` or `/frules hardcore` to set your character's ruleset. Use `/frules auto` to resume automatic detection. Each character remembers up to 512 players and 512 guilds for 30 days. Everything runs inside WoW.

In a battleground, hover over a teammate to see the **Whisper** line. **Unconfirmed (check passed)** or **Unconfirmed (guild check)** means WoW passed the silent check. A whisper addressed to the character by name can still fail. **Unavailable** shows the restriction WoW reported. **Unknown** means the check could not be completed.

If WoW reports **Player not found** for that teammate’s full name, the tooltip shows that result for one minute. **Sent recently** means WoW acknowledged an outgoing whisper to that teammate. These updates require a readable chat event and a matching teammate. Hovering sends no message or invite. Whisper results do not establish the player’s ruleset.
