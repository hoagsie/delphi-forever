# Judging story links between quests

Each packet lists pairs of World of Warcraft quests. For every pair, decide from the text whether the two quests belong to one story, and if so how.

The pairs were shortlisted because they share a rare name or because one is handed in to the character who gives the other. That is only a hint. Many shortlisted pairs are unrelated: a quest giver in a busy town hands out several separate jobs, and two quests can both mention the same place or person without being one story. Judge from what the text says.

## Verdicts

- `continues`: finishing one quest leads directly into the other. Look for an explicit handover: the completion text of the first sends the player on, or the offer text of the second picks up what the player has just done, found or learned ("now that you have the samples...", "you have proven yourself, so...").
- `same_story`: clearly parts of one storyline (the same characters pursuing the same plot or goal), but not necessarily back to back. Two branches of one investigation, two stages of one campaign against one named villain, a prologue and a much later payoff.
- `variant`: the same quest offered to a different faction, race or class, or a repeatable version of it. The texts are near copies or cover the same step.
- `unrelated`: anything else. Same giver but a separate errand, same zone, same enemy type, same organisation, or a shared name that is only mentioned in passing.

Be conservative. If the text does not show the connection, the verdict is `unrelated`. Do not use outside knowledge of the game to link quests whose text does not link them.

## Output

One JSON object per line (JSONL), one line per pair, in the packet's order, no other text:

```
{"pair":"95309-95454","verdict":"continues","first":95309,"evidence":"<=20 words quoting or pointing to the handover","confidence":"low|medium|high"}
```

- `pair`: exactly as given in the packet heading.
- `first`: for `continues`, the id of the quest that comes first; otherwise `null`.
- `evidence`: for `continues` and `same_story`, the words in the text that show it. Empty for `unrelated`.
