# Changes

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
