# Facet tags: who, where, which fight, which order, which craft, what power

You are tagging game quest stories so a player can ask for "titan lore", "the centaur clans" or "the war for Hillsbrad" and get exactly those. Work from the text in the packet. Use what you know of the game only to recognise a name, never to add something the text does not show.

A packet holds chains (several quests that form one story, shown in play order) and standalone quests. Write **one line per `## CHAIN` heading** and **one line per `## QUEST` heading**. Do not write lines for the individual quests inside a chain.

## The line

One JSON object per line, no other text:

```
{"kind":"chain","id":"c:642","people":[],"place":[],"conflict":[],"order":[],"craft":[],"power":[],"evidence":"","confidence":"high"}
{"kind":"quest","id":1234,"people":[],"place":[],"conflict":[],"order":[],"craft":[],"power":[],"evidence":"","confidence":"medium"}
```

- `id`: for a chain, exactly as the heading gives it (`c:642`). For a quest, the number after `Q` in its heading.
- Each of the six lists holds zero or more tags. **Empty lists are normal.** Most stories earn one to three tags in total; many plain errands earn none.
- A tag is `{"v": "<id from the list below>", "w": "main" or "minor"}` with these extras where they apply:
  - `"name"`: the specific name the text uses, when the list id is broader (people `trolls` with name `Witherbark`; place tags always carry a name).
  - `"front"` (order only): the name the order goes by in this story when it is not its own (order `shadow_council`, front `Burning Blade`).
  - `"view"` (conflict only): whose side the player is on: `Alliance`, `Horde`, `both` (the text serves either), or `neutral`.
- `w`: `main` if the story is about it; `minor` if it turns up in a step or two, or as background. Be strict: a chain has at most two or three `main` tags across all facets.
- At most 3 tags per facet for a chain, 2 for a quest.
- If something clearly belongs in a facet but is not in its list, use `"v":"other"` with a `name`. This is how missing entries get found, so use it rather than forcing a poor fit.
- `evidence`: up to 20 words, a short quote or paraphrase that justifies the main tags. Leave empty if there are no tags.
- `confidence`: `high`, `medium` or `low` for the line as a whole.
- If you cannot decide between two readings, add `"unsure": "<one sentence>"` to the line.

## The six facets

### people — who the story deals with
A people or tribe the story is about, as enemy, ally or subject. Not wild animals. Not the player's own nation unless the story is about that people's ways. Put the tribe or clan in `name`.

`trolls` · `ogres` · `centaur` · `quilboar` · `furbolgs` · `gnolls` · `kobolds` · `harpies` · `troggs` · `murlocs` · `naga` · `satyrs` · `grimtotem` (the Grimtotem tauren) · `dark_iron` (Dark Iron dwarves) · `blackrock_orcs` · `dragonmaw` (Dragonmaw orcs) · `dragonkin` (dragons and their spawn) · `worgen` · `goblins` · `highborne` (Highborne and other ancient elves, living or ghost) · `silithid` (silithid and Qiraji) · `wildkin` · `tauren` (when about tauren custom) · `skyborne` (the Skyborne and their Windshapers) · `draenei` (draenei and the Lost Ones) · `giants` · `other`

### place — the landmark
A named place smaller than a zone that the story centres on: a ruin, dungeon, town, tower, battlefield, shrine. Always give `name`; `v` is always `landmark`. Do not tag the zone or a capital city; the packet already shows the zone. Do not tag a place that is only where the quest giver stands.

Examples of the grain wanted: Uldaman, Darrowshire, Stromgarde, Scholomance, the Sunken Temple, Jaedenar, Dun Modr, Stonewatch Keep, Zul'Farrak.

### conflict — which fight
A named, standing fight between sides, where the story has the player helping one of them. A bounty or "kill ten" with no wider fight behind it is not a conflict. Give `view`.

`magram_gelkis` (the centaur clans of Desolace) · `hillsbrad` (Southshore against Tarren Mill and the Forsaken) · `darrowshire` (the battle of Darrowshire, including its ghosts and aftermath) · `scourge_war` (the war on the Scourge in the Plaguelands: cauldrons, Andorhal, Argent Dawn campaigns) · `arathi` (Refuge Pointe, Hammerfall, Stromgarde) · `redridge` (Blackrock orcs against Lakeshire and Stonewatch) · `wetlands_dark_iron` (Dun Modr, Thandol Span) · `dragonmaw_war` (the Dragonmaw orcs' foothold in the Wetlands) · `kolkar` (the Kolkar centaur against the Barrens) · `galak` (Galak centaur raids on Thousand Needles and Mulgore) · `westfall` (the People's Militia against the Defias) · `ashenvale` (Warsong orcs against the night elves) · `alterac` (Stormpike against Frostwolf) · `ahnqiraj` (the Ahn'Qiraj war and its war effort) · `silithus` (Cenarion Hold against the Twilight's Hammer and the silithid) · `dustwallow` (Theramore, Brackenwall, Alcaz) · `scarlet_war` (the Forsaken or others against the Scarlet Crusade) · `trogg_war` (dwarves against the troggs) · `silverpine` (Forsaken against Dalaran and the worgen) · `stranglethorn` (Kurzen, Grom'gol, the rebel camp) · `blackrock_mountain` (Dark Iron against Blackrock orcs, Morgan's Vigil) · `hyjal` (the fight for Mount Hyjal) · `high_order` (the High Order's rivalry with the Windshapers and their allies) · `al_aketh_war` (the war on the Al'Aketh cult on Zephras Isle) · `riverglades` (Farholde and Rog'mar fighting over the Riverglades, with the Twilight and the gnolls between them) · `nightmare` (Nightmare incursions) · `other`

### order — which faith, cult, society or company
An organisation the story is about or works for or against. Many orders act through fronts; tag the order and put the front in `front`.

`church_of_light` (paladins, priests of the Light, the Cathedral) · `elune` (Elune's priesthood, the Sisters) · `cenarion_circle` · `earthen_ring` · `argent_dawn` · `scarlet_crusade` · `cult_of_the_damned` (necromancers, Scholomance, Kel'Thuzad's servants) · `shadow_council` (fronts: Burning Blade, Searing Blade, Jaedenar, Argus Wake, Mannoroc Coven and others) · `twilights_hammer` · `hakkar` (the Atal'ai and Hakkar's worshippers) · `dark_strand` · `al_aketh` (the Al'Aketh, the Shrine of Akir) · `high_order` · `kirin_tor` (and Dalaran) · `royal_apothecary_society` · `defias` · `syndicate` · `venture_co` · `si7` · `explorers_league` · `zandalar` · `timbermaw` · `steamwheedle` (the goblin cartel towns as an organisation, not merely a goblin vendor) · `bloodsail` · `blackwater_raiders` · `thorium_brotherhood` · `bandarion_keep` (the Forsaken paladins of Bandarion Keep) · `shattered_hand` · `ravenholdt` · `deathstalkers` · `mithril_order` · `blackthorne_pact` · `ashen_reign` · `other`

### craft — which trade
Use only when making, gathering for a maker, or trading is what the story is about. "Bring ten hides" with no craft purpose stated is not a craft story.

`cooking` (and brewing) · `engineering` · `blacksmithing` · `alchemy` (and apothecary work) · `leatherworking` · `tailoring` · `jewelcrafting` · `mining` · `herbalism` · `fishing` · `enchanting` · `first_aid` · `skinning` · `delivery` (a courier or supply run is the whole point) · `trade` (merchants, deals, debts, business rivalry) · `war_effort` (collection drives for an army) · `camping` · `other`

### power — what kind of power is at work
The supernatural force that drives the story, if any. Leave empty for mundane stories. For `elements`, put the element in `name` if there is one.

`arcane` (wizardry, mages, enchantment, magical study) · `fel` (demons, warlocks, fel corruption) · `necromancy` (raising or binding the dead, plague magic) · `light` (the Holy Light) · `elune` (moonlight, moonwells, Elune's blessing) · `nature` (druids, the Emerald Dream, healing the land) · `elements` (elementals, shaman totems, elemental lords) · `ancestors` (ancestor spirits, tauren and orc spirit rites, ghosts met as honoured dead) · `voodoo` (troll witch doctors, loa, hexes, mojo) · `old_gods` (the Old Gods, Qiraji, shadow from below) · `titan` (titans, their vaults, keepers, discs and machines) · `wild_gods` (the Ancients and great animal spirits) · `shadow` (shadow magic and curses whose source the text does not name) · `time` (the bronze dragons and tampering with time) · `other`

## Short work quests

Many quests in a packet may be plain jobs: kill ten of something, fetch a few items. Tag these too, but only for what the text itself shows. "Kill 10 Riverpaw gnolls" earns people `gnolls` (name `Riverpaw`), main. A job with no people, order, fight, craft or power in its text gets a line with six empty lists.

## Cautions

- A name alone is not a tag. "Marshal Redpath" in Southshore has nothing to do with Darrowshire. Tag what the story is about.
- Ghosts are `necromancy` only when someone raised or bound them. A haunting with no cause given gets no power tag, or `ancestors` if they are honoured dead.
- A class-training story gets the power its class uses (a warlock's summoning: `fel`; a shaman's totem quest: `elements`), and the order only if one is named.
- Do not tag a people for the player's faction capital or racial leaders.
- When in doubt, leave it out or mark it `minor`.
