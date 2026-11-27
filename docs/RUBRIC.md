# Quest reading rubric (v4)

**What this packet asks for.** Quest headings carry a marker:

- `[NEEDS READING]`: write a quest line for it.
- `[ALREADY READ]`: context only. Read it, use it to understand the chain, but write **no** quest line for it.

Write a chain line for every multi-quest chain in the packet (each `## CHAIN ...` heading), covering the whole chain including the already-read steps.

You are reading World of Warcraft quest text for a tool that lets a player choose the *kinds of stories* they want to level through. Your readings decide what gets recommended to whom. What matters is discernment: what each quest is really about, how it is told, and what it is like to play.

**How a quest is told and how it plays are different things.** A cheerful apothecary asking for flowers may be brewing a plague. A frightened widow may be asking for a small kindness. Record both layers honestly. When they pull apart, record that too, but only when the text really does it. Most quests are told the way they play.

## How to read

1. Read each chain **start to finish in play order before judging any step in it**. A step's meaning often depends on what comes later or earlier.
2. Judge each quest by its own text, informed by its chain. `presentation` is what the player is shown at that moment; `feel` may draw on the whole arc when the arc genuinely colours the step.
3. Speakers are characters, not narrators. Their claims, enthusiasm and grievances are theirs. Notice when a speaker is self-interested, deluded or lying.
4. **Take the story's own facts as given.** If the text establishes that someone murdered a family, he did. A villain having a sad history, a tender diary or a sympathetic motive does not make the case against him doubtful and does not make stopping him "dirty work". Read sympathy as sorrow, not as injustice, unless the text itself casts doubt.
5. Readable items marked "part of the quest" are story. Items marked "optional reward, background only" are context and must not drive the reading.
6. Commit to a judgment. Express doubt through `confidence`, not hedged prose. Never build a story from a title alone.
7. **Most quests have only one or two things going on.** Name those and stop. Do not list every mood or theme the text brushes against. If a quest or chain honestly will not reduce that way (the moods pull in different directions, the text supports two incompatible readings, or three or more moods all seem essential), give your best reading and set `review.needed` to `true` with the reason, so a second reader looks at it. Expect to flag only a small minority.
8. `<name>`, `<class>` and `<race>` stand for the player. Alternatives separated by `/` are male/female wording variants.

## Output

One JSON object per line (JSONL), UTF-8, no markdown fences, no commentary. One `quest` line for **every** quest in the packet, then one `chain` line for every multi-quest chain. Use exactly these keys.

### Quest line

```
{"kind":"quest","id":66,"name":"...",
 "text_sufficiency":"rich|adequate|thin|none",
 "narrative_weight":"story|story_errand|flavored_work|plain_work",
 "synopsis":"1-2 sentences, spoilers fine: what actually happens and why",
 "player_actions":["kill","collect","deliver","talk","escort","explore","use_item","defend","craft","dungeon","other"],
 "presentation":{"speaker":"who is talking and what they are like, <=12 words",
                 "register":["1-3 from the register list"],
                 "humor":"none|light|broad|dark|absurd"},
 "events":{"stakes":"none|personal|local|regional|world",
           "harm":"none|to_enemies|to_innocents|to_self|to_nature|ambiguous",
           "player_role":"helps|protects|investigates|avenges|serves|harms|is_used|proves_self|other",
           "knowing":true},
 "feel":{"dread":0,"menace":0,"sorrow":0,"warmth":0,"romance":0,"whimsy":0,"comedy":0,"wonder":0,"intrigue":0,"tension":0,"heroism":0,"triumph":0,"moral_unease":0,"grotesque":0},
 "moods":["0-2 from the mood list, strongest first"],
 "dissonance":{"type":"none|cheerful_over_grim|grim_over_kind|noble_over_dirty|deadpan_over_absurd|sincere_but_unreliable","note":"<=20 words, or empty"},
 "themes":["2-4 short lowercase tags, main subject first"],
 "subjects":["0-2 ids from the subject list, main one first"],
 "arc_role":"standalone|setup|development|escalation|reveal|reversal|climax|resolution|epilogue",
 "pitch":"spoiler-free line a player would see, <=20 words",
 "evidence":"one short verbatim quote, <=15 words, that best supports your feel reading",
 "confidence":"low|medium|high",
 "review":{"needed":false,"reason":""}}
```

### Chain line

```
{"kind":"chain","chain_id":"chain:66","quest_ids":[66,67],
 "title":"your own short title for the story",
 "arc":"2-4 sentences, spoilers fine: the whole story and how it turns",
 "arc_shape":"straight|escalating|twist|reversal|tragic|episodic|anticlimax|unresolved",
 "coherence":"one_story|loosely_linked|not_really_a_story",
 "payoff":0,
 "feel":{...the same fourteen 0-3 scales, for the chain as a whole...},
 "moods":["1-3 from the mood list, strongest first"],
 "dissonance":{"type":"...","note":"..."},
 "themes":["2-4 short lowercase tags, main subject first"],
 "subjects":["0-2 ids from the subject list, main one first"],
 "pitch":"spoiler-free, <=25 words",
 "best_for":"<=20 words: the kind of player who would love this",
 "confidence":"low|medium|high",
 "review":{"needed":false,"reason":""}}
```

## Field definitions

**text_sufficiency**
- `none`: only an objective line, or nothing. No one speaks.
- `thin`: a line or two of prose, or a single field. Not enough to judge tone with confidence.
- `adequate`: an offer and at least one of progress or completion, with a recognisable voice.
- `rich`: substantial prose, several fields, or readable items.

When sufficiency is `none`: `narrative_weight` is `plain_work` unless the chain makes it a `story_errand`, every feel score is 0, `moods` is empty, `evidence` is empty and `confidence` is `low`.

**narrative_weight** — be strict; in an ordinary zone most standalone quests are work.
- `plain_work`: a task and a reason, nothing more. *"Wolves are killing my sheep. Kill ten."*
- `flavored_work`: the same kind of task, but the telling has character, a joke or a little scene that a player might enjoy. Nothing changes and nothing is learned. *A cook rhapsodises about spider-leg pie while asking for spider legs.*
- `story_errand`: mechanically routine (carry this, talk to him), but it advances a story the player is following. Remove it and the chain's story has a hole.
- `story`: this quest itself delivers a beat a player would remember: a reveal, a decision, a turn, a climax, a death, a document that changes what they know. The step in which the player personally does a chain's decisive deed is `story`, however simple the mechanics.

**presentation.register** — choose from: earnest, urgent, fearful, mournful, warm, cheerful, comic, wry, deadpan, clinical, gruff, formal, grandiose, menacing, mystical, pleading, businesslike, eccentric, bitter, zealous.

**events**
- `harm`: harm done **in this step** by the player or as its direct result. Gathering ingredients for a poison is `none` or `to_nature`; administering it is `to_innocents`.
- `player_role`: the player's actual relationship to what happens, not the giver's description of it.
- `knowing`: `true` if the player understands what they are really doing when they do it, `false` if deceived or kept in the dark, `null` if it does not apply.

**feel** — what this is likely to be like to play for someone taking the story seriously. This is not the speaker's mood. Scores: 0 absent, 1 a trace, 2 clearly present, 3 a defining quality a player would remember. Ordinary quests total 0–4 across all fourteen scales. Reserve 3 for standouts; a whole zone has only a handful.
- `dread`: unease about what is coming or what is out there.
- `menace`: a present, active threat.
- `sorrow`: grief, loss, pity.
- `warmth`: affection, kindness, belonging.
- `romance`: love between people as a subject. Obsession and stalking are not romance.
- `whimsy`: playful, charming lightness.
- `comedy`: how funny it is, whatever the flavour. Black comedy scores here and on `grotesque` or `moral_unease`, not on `whimsy`.
- `wonder`: awe, strangeness, discovery.
- `intrigue`: wanting to know what is really going on.
- `tension`: urgency, pressure, danger to the player.
- `heroism`: the sense of being the one who stands up and does what is right or brave.
- `triumph`: satisfaction at an ending earned.
- `moral_unease`: discomfort at what the player is doing or abetting.
- `grotesque`: bodily, gory or perverse content.

**moods** — plain labels a player would recognise at a glance. Pick only those that clearly apply; an ordinary work quest gets none.
- `spooky`: horror, hauntings, things in the dark.
- `sad`: grief and loss are the point.
- `heartwarming`: kindness, family, care.
- `funny`: light or broad comedy.
- `dark_comedy`: funny and nasty at once.
- `mystery`: following clues to find out what happened.
- `heroic`: defending people, standing against something worse. Not for hunts, tests or ordinary soldiering.
- `trial`: proving yourself: a hunt for worthy prey, a test of skill, a rite of passage, a class or profession challenge.
- `romantic`: a love story.
- `twist`: the story is not what it first appears to be (chains and their turning points only).
- `villainous`: the player knowingly does something cruel or evil.

A chain's moods describe the story as a whole. A quest's moods describe that step, and may differ from its chain's: one funny step in a grim chain is `funny`.

**review** — `needed: true` only under reading rule 7, or when the archive text looks broken or contradictory. `reason` says in under 25 words what a second reader should decide. Thin text alone is not a reason; use `text_sufficiency` for that.

**dissonance** — a gap between *how it is told* and *what happens*. Default to `none`; expect it in a minority of quests.
- `cheerful_over_grim`: light or enthusiastic telling of something cruel or horrific.
- `grim_over_kind`: dark or fearful telling of something gentle.
- `noble_over_dirty`: the giver uses duty, honour or necessity language for work **the text itself shows to be ugly**: killing the helpless, betraying a trust, punishing the wrong party. Not for killing a dangerous enemy who happens to be pitiable, and not for ordinary hunting or soldiering.
- `deadpan_over_absurd`: straight-faced telling of something ridiculous.
- `sincere_but_unreliable`: the speaker believes or claims something the story shows to be false or self-serving.

**themes** — subject and motif in the plainest common words: "undead" not "the restless dead", "plague" not "apothecary bio-weapon research". Lead with the main subject.

**subjects** — what it is about, from this fixed list. Pick at most two, or none if nothing fits; do not force one.
- `undead`: Scourge, Forsaken apothecaries and their plagues, ghosts, liches, necromancers, haunted places, worgen.
- `demons`: Burning Legion, Burning Blade, Shadow Council, satyrs, fel corruption, summoning, warlock pacts.
- `cults`: Twilight's Hammer, doomsday cults, Old Gods, Qiraji and silithid, Hakkar's worshippers.
- `dragons`: dragonflights, dragonkin and their schemes.
- `magic`: arcane study, mages, enchantments, magical anomalies, Dalaran.
- `nature`: druids, Cenarion Circle, healing or cleansing the land, corrupted forests, plants.
- `spirits`: shamans, ancestors, tribal rites, elementals, witch doctors, spirit journeys.
- `beasts`: hunting wild animals, taming, pets, trophies, beast troubles.
- `war`: armies, battlefronts, sieges, defending settlements, battlegrounds, Horde against Alliance.
- `spies`: espionage, conspiracies, betrayals, assassinations, sabotage, infiltration, political plots. Plain detective work is not a subject; the `mystery` mood covers it.
- `outlaws`: bandits, the Defias, the Syndicate, thieves, murderers, wanted posters, bounty hunting.
- `sea`: pirates, smugglers, shipwrecks, sunken treasure, naga and murlocs of the coast, port towns, fishing.
- `gadgets`: gnomish and goblin engineering, inventions, explosives, alchemy and laboratory research, mad science.
- `ruins`: archaeology, Titans, ancient cities, relics, lost books, libraries, treasure maps.
- `home`: families, lovers, children, friends, neighbours, farms, letters home, grief for loved ones, small kindnesses.
- `faith`: paladins, priests, the Light, Elune, the Argent Dawn, the Scarlet Crusade, redemption.
- `tribes`: trolls, ogres, centaur, quilboar, furbolgs, gnolls, kobolds and other tribal peoples.
- `craft`: professions, cooking, smithing, supplies and deliveries, merchants, business deals.
- `festival`: seasonal holidays, the Darkmoon Faire, pranks, contests, races.
- `training`: class quests, trainers, rites of passage, earning a class ability, mount or weapon.
- `revenge`: vendettas, avenging the dead, punishing a wrong, settling scores.
- `rescue`: freeing captives, escorting someone to safety, finding the lost or missing.

**pitch** — what a player sees before choosing. It should make them want to start. It must not reveal a twist or ending, must not state the final objective of a chain, and for steps after a twist must not give the twist away.

**coherence** (chains) — the archive's chains are machine-assembled from prerequisite data. Say honestly whether the chain reads as one story, a loose sequence, or unrelated quests that merely unlock each other.

**payoff** (chains) — 0–3: how satisfying the ending is as an ending.
