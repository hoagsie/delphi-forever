# Changes

## 0.1.5 (2026-11-28)

- A mark clears itself once it has done its job, with a line in chat: when you talk to someone who offers the marked
  quest, or to the marked trainer or seller; when you come within 20 yards of a marked spot that has no one to talk
  to, or of a dungeon's way in; when you step into a marked area where a start item drops (or come within 60 yards
  of a small one); and when you enter the zone of a quest whose spot is not on record.
- Quests that start from an item now have a spot: where the one creature that drops it stands, where the creatures that
  drop it gather in the quest's own zone, where it lies, the way in of the dungeon it comes from, where you hand in the
  quest that rewards it, or where the item it comes inside is found. The chat line says which. Where the creatures keep
  to several places, the zone's map marks each of them on its own, the way the game marks a quest's area, with the pin
  where they are thickest.
- Craftsman's Writs are left off the road: they are crafting orders for reputation, not a way to 60.
- The road does lower quests first: a lower quest next door comes before higher ones at hand, so you do not outgrow it
  on the way. Quests across the sea still wait their turn.
- Delphi's nameplate mark waits for what the game says must be done first, not only for the step before in a story.
- "Journey" is now "Odyssey" everywhere, in every language.
- After more consideration, a few refinements to the last two versions:
  - The road picks up from the zone of your last hand-in (or, before any, where you did most of your quests over the
    last five levels) rather than from your race's starting zone.
  - A later step of a story no longer puts Delphi's mark on its giver's nameplate while the step before it is still to do.
  - A quest you hand in stays off the road even when the game is slow to count it as done.
  - `/delphi about` shows the current version.
  - Chinese: two chat lines read more naturally.

## 0.1.4 (2026-11-28)

- A quest you hand in leaves the quest list at once.
- Delphi's nameplate mark shows only on someone with a quest on your road that is within your level now.

## 0.1.3 (2026-11-28)

- The road no longer reshuffles around the zone you stand in.

## 0.1.2 (2026-11-28)

- Fixed: picks were kept once for the whole account, so a new character started with another character's journey.
  They are now kept for each character. Odysseys stay with the account, so any character can load one. A character
  past level 5 keeps the picks it had; a newer one starts with none.
- Fixed: 206 quests the game files under a class's own category had no class limit on record, and could be offered to
  other classes as steps of a story.
- Delphi no longer starts with two picks made for you. A character starts with none.
- Replaying from the beginning is now one character's choice, not the account's.
- Overfull levels: when your picks bring more quests of a level than you can do before you outgrow them, the bar
  marks that level and the window says so, with an offer to turn on the game's low level quests setting so their
  givers stay marked.
- Point at a level on the bar to see which picks you have not made would add the most quests around it: a way to fill
  a gap in a road that does not quite reach 60.

## 0.1.1 (2026-11-28)

- A quest list under the game's quest tracker: the next quests on your journey, with a click to mark where one starts.
  It follows the tracker, can be moved in the game's Edit Mode, and can be hidden (`/delphi list`).
- The road takes overdue quests first: a quest three or more levels under you, in a zone near enough, now comes
  before the quests at hand, since it is about to pay less and later steps of its story wait on it.
- Addons that restyle the interface can restyle the list (`docs/SKINNING.md`); Masque and EllesmereUI are supported.

## 0.1.0 (2026-11-28)

- First public version: story picks, the road to 60, the journey map, marks for where a quest starts, Odysseys,
  the profession panel, and replay from the beginning.
- In English, with machine translations into ten more languages (see "Known limits" in the README).
