> Note from the author:
> 
> This brain spurt was out of a desire to have some guidance on things I could personally enjoy but I feel like add-ons like Questie and RXP are too overbearing and fundamentally prevent you from actually engaging in the game. "Just follow the arrow." If that's all you want then cool. I enjoy the stories and lore of WoW and am chronically let down at how that's expressed to me as a player.
> 
> My hope is that with this project we can strike a middle ground and get some guidance, have some assurance you're on track to 60, and then I just thought it would be cool to have a map to show you the macro level of what/where/when. However, that requires doing a meticulous evaluation of quest text, note text, the context of the quest itself, making sure chains are all associated correctly and so on. There are over 5,000 quests in all so I absolutely AI'd the hell out of this to get it out the door.
>
> This addon has seen approximately zero serious usage as of writing. I'm very open to taking on reports to fix quest classifications, being open to new story classifications (which requires running the analysis over the whole corpus again so not going to be a super frequent thing), onboarding different things to look in that analysis and more! This is just the beginning of something I hope does get some real usage into it. After I publish this I'm going to roll a character and see how it's doing in that organic fashion. I've tested it locally to have some assurance in its basic operability.
>
> By all means take it for a spin and leave some feedback if you feel so disposed. If you want to get involved in the classification and analysis part of it throw me a line. This addon is only ever meant to be a guide and advisor. It should never force you down a road or toward content. 

# Delphi

A "choose your own odyssey" leveling companion for World of Warcraft: Forever.

You pick the kinds of stories you want: a mood, the undead, titan lore, a particular order or war. Delphi lays out a road of
quests that fits those picks, tells you whether it is enough to reach 60, and shows you where to go next.

Delphi advises. It never accepts, hands in, abandons or tracks a quest for you.

## What it does

- **Pick stories, not zones.** Tick what you care about; each pick shows how many quests it would add to your road.
- **A road to 60.** A bar shows which levels your picks cover and where the road would run dry. Point at a level to
  see which other picks would add the most quests there. A level with more quests than you can do before you outgrow
  them is marked, with an offer to keep their givers marked through the game's low level quests setting.
- **Where it takes you.** A map of the zones on your road, in the order the road takes them.
- **Finding the start.** Click a quest to mark where it begins: on the world map, on the minimap, and with one line in chat.
  For a quest that starts from an item, the mark is where the item drops or lies. The mark clears itself when you talk
  to the giver, reach the spot, or enter the zone of a quest whose spot is not on record.
  Quest givers on your road carry a small mark on their nameplate.
- **A list by the quest tracker.** The next quests on your odyssey, in a short list under the game's own quest
  tracker, so your road stays in view with the window shut. Click a line to mark where that quest starts. It follows
  the tracker as quests come and go and is as wide as it; move it or give it another width in the game's Edit Mode,
  or hide it. The gear in its heading opens Delphi's options.
- **Odysseys.** Your picks are kept for each character. Save a set of them under a name, an Odyssey, and any of your
  characters can load it: the same Odyssey gives each one its own road, by its side, race and class.
- **Professions.** For each profession you have: your rank, the next tier and where to learn it, and the recipes a trainer,
  a vendor or a quest will give you, each with where to get it.
- **Replay.** Lay out every quest of your picks from level 1, whatever level you are, with the game's low-level quests shown.

It works beside DialogueUI when that addon is installed, and falls back to a plain note if it cannot. If Enhanced
Quest Tracker has taken the place of the game's quest tracker, the list stands under that one. Addons that restyle the
interface can restyle the list: Masque and EllesmereUI are supported directly, and `docs/SKINNING.md` names every part
for the rest.

## What it does not do

- It does not touch your quest log.
- It does not show quest text or spoil a story: it shows the game's own quest name and where to go.
- It does not draw an arrow across your screen.
- It asks the game's servers for nothing in bulk. A quest's or a recipe's name is asked for once, when a line shows it.
  The list by the quest tracker is on screen from login, so until you turn to Delphi (open its window, or point at
  the list) it shows only the names your game already holds, and a quest's number where it holds none.

## Install

Download the latest `Delphi-x.y.z.zip` from the [releases page](https://github.com/hoagsie/delphi-forever/releases) and unzip it into
`World of Warcraft/_forever_/Interface/AddOns`, so that the folder is `AddOns/Delphi`. Start the game and type `/delphi`.

From a clone, copy the `addon/Delphi` folder to the same place.

## Commands

| Command | What it does |
| --- | --- |
| `/delphi` | open or close the window |
| `/delphi odyssey` | list saved Odysseys; `save <name>`, `load <name>`, `delete <name>`, `reset`, `clear` |
| `/delphi professions` | the next tier of each profession you have, and where to learn it |
| `/delphi list` | show or hide the list by the quest tracker |
| `/delphi clear` | clear the mark on the map |
| `/delphi options` | open Delphi's page in the game's Options |
| `/delphi welcome` | show the welcome page again |
| `/delphi check` | a self-check, useful in a bug report |
| `/delphi about` | version and data credits |

## Known limits

- **Other languages are machine translations.** Delphi's own words come in English and in German, Spanish (Spain and
  Latin America), French, Italian, Korean, Brazilian Portuguese, Russian and Chinese (Simplified and Traditional). The
  ten translations were made by a language model. No native speaker has read them, and they have not been seen in the
  game: Delphi has only been played in English. Some lines are built from pieces and will read stiffly, more so in
  languages with cases or several plural forms. A line with no translation shows in English. Corrections are welcome:
  each language is one file, `data/locale/<language>.json`, and `python tools/locale.py build` checks it and rebuilds.
- **Professions in other languages.** The names of quests, items, characters and professions are the game's own, so they
  appear in your language, and Delphi tells which profession is which by asking the game, not by an English name. That
  too has only been run on an English client.
- **Played on one Horde character.** Alliance roads come from the same data and the same rules, but have not been walked
  in the game.
- **Other addons' looks.** The support for Masque and EllesmereUI was written from their documentation and has not
  been run beside them. Nor has the list been run under Enhanced Quest Tracker.
- **The classification is a model's.** See "How Delphi was made".

Found a problem? Open an issue at https://github.com/hoagsie/delphi-forever/issues. What `/delphi check` prints helps.

## Where the data comes from

- **Efficient Games** (https://efficient.games), licensed under CC BY 4.0: what players' clients recorded of Forever's
  quests, trainers and vendors. Changed: merged across game builds and reduced to facts.
- **QuestieDB** (https://github.com/Questie/QuestieDB), GPLv3: who gives each quest and where they stand, race and class
  limits, quest order, and who sells which recipe.
- **The game itself**: every name you see is asked of the game while you play. The data file holds no quest text and no names.
- Which stories match which pick is Delphi's own classification, made by a language model (see "How Delphi was made").

## Building the data yourself

The data file `addon/Delphi/Data.lua` is generated. To rebuild it you need Python 3, Lua 5.1 and luacheck (under `devtools/`):

1. `python tools/retrieve.py` and `python tools/retrieve_questie.py` fetch the two outside sources at the pinned commits.
2. `python tools/build.py` builds the catalogue from them and from `data/annotations`.
3. `python tools/addon.py check` writes `Data.lua` and runs the lint and the tests.

The last step also checks every game call against the client's own interface code, so it needs to know where the game is:
set `WOW_FOREVER_DIR` to the `_forever_` folder if it is not in the usual place.

`data/annotations` holds the classification as keys only. `data/game` holds levels and experience figures read from the game.

## How Delphi was made

Delphi was built with an AI coding assistant. Here is what that covers and what it does not.

- **The code.** The addon, its build tools and its tests were written by Anthropic's Claude, through Claude Code, working
  to hoagsie's direction. hoagsie decided what Delphi does and how it behaves, and tried the changes in the game.
- **The classification.** Which stories match which pick (the moods, the topics, the orders and wars) was decided by
  Claude models reading each quest. So was which quests belong together as one story, where the sources did not say.
  No person has checked every one. A quest under a pick it does not belong to is a mistake worth reporting.
- **The facts.** A quest's level, its reward in experience, who gives it, where, and for which side and class come from
  the sources above and from the game, joined by fixed rules. Each rule was tested against what the game itself reports
  before it was trusted. No model supplied any of these.
- **The translations.** Delphi's own words were put into ten languages by Claude models. They were checked only by
  machine: every line is there, each keeps its numbers and names in the right places, and the addon loads and runs in
  each language under test. Whether they read well, nobody has checked.
- **While you play.** Nothing in Delphi is AI at run time. It talks to no AI service and sends nothing anywhere.
- **Art.** None was generated. The icon is one of the game's own.
- **Checks.** Every change goes through a lint, a test suite, and a check that each call Delphi makes exists in
  Forever's own interface code.

## Licence

Delphi is by hoagsie. It is free software under the GNU General Public License, version 3. See `LICENSE.md` and `addon/Delphi/NOTICE.md`.

World of Warcraft and its quests are the property of Blizzard Entertainment. Delphi is not affiliated with Blizzard.
