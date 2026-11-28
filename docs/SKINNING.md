# Restyling Delphi's quest list

The quest list is the small frame Delphi puts under the game's quest tracker. As shipped it looks like a part of
that tracker: its heading art, its fonts and colours, nothing behind it. This page is for authors of addons that restyle the interface.

Nothing here is needed to use Delphi. Everything here is safe to rely on: names on this page will not be renamed
without a line in the changelog.

## The frame and its parts

The frame is the global `DelphiQuestList`. It is created at login if the list is shown, and later if the player shows
it later, so look for it when you are told of it (below), not when your file loads.

| Part | What it is |
| --- | --- |
| `DelphiQuestList` | Frame. The whole list. Its height follows what it holds. |
| `.Background` | Texture over the whole frame. Fully transparent as shipped; give it a colour or a texture. |
| `.Header` | Button. The heading. A right-click on it opens the list's menu. |
| `.Header.Text` | FontString. The heading's text: the saved Odyssey's name, or "Next on your odyssey". |
| `.Header.IconButton` | Button, 18 by 18. Opens Delphi's window. |
| `.Header.Icon` | Texture. Delphi's icon, inside that button. |
| `.Header.Background` | Texture. The bar behind the heading: the art the game's tracker puts behind a heading. |
| `.Header.SettingsButton` | Button, 16 by 16. Opens Delphi's options. `.Icon` on it is the gear's Texture. |
| `.Header.MinimizeButton` | Button, 16 by 16. Folds the list to its heading. Delphi sets its normal and pushed art at every redraw (the tracker's own fold and unfold buttons). |
| `.Empty` | FontString. Shown when there is no quest to list. |
| `.Rows` | Array of Buttons, one per line, made as they are first needed (five as shipped, never more than ten). |
| `.Rows[i].Text` | FontString. The quest's name. |
| `.Rows[i].Detail` | FontString. Its level and where it starts. |
| `.Rows[i].IconButton` | Button, 16 by 16. A click on it is a click on the line. |
| `.Rows[i].Icon` | Texture inside that button: the game's "!" for a quest not yet picked up, its grey "?" for one in the log. |
| `.Rows[i].Highlight` | Texture. Lit while the mouse is over the line. |
| `.Rows[i].Selected` | Texture. Shown while that quest is the one marked on the map. |
| `.EditModeCover` | Button. The blue cover the list wears in the game's Edit Mode. It exists only once Edit Mode has been on. `.Grip` on it changes the width. |

Delphi sets text, the row icon's texture, which rows are shown, each row's height (from the height of its text), the
frame's height and width and where it stands, each time it redraws. A row hangs from the row above it. Fonts, colours, the background and the textures of the other parts are yours to change and are not set again.

## Being told when parts are made

Add a function to the global table `DelphiQuestListSkins`. This works whether your addon loads before Delphi or after:

```lua
DelphiQuestListSkins = DelphiQuestListSkins or {}
table.insert(DelphiQuestListSkins, function(what, list, row)
    if what == "built" then
        -- the list exists: list.Background, list.Header and its parts, list.Empty
    elseif what == "row" then
        -- a line was made: row.Text, row.Detail, row.Icon, row.IconButton, row.Highlight, row.Selected
    elseif what == "updated" then
        -- the list was redrawn
    end
end)
```

- `"built"` comes once. `"row"` comes once for each line, as it is made. `"updated"` comes after every redraw.
- A function added after the list was built is told `"built"` and every `"row"` there is, at the next redraw.
- An error in your function is caught; it does not stop the list or other skins.
- Do not move the frame or change its size: where it stands and how wide it is are the player's choice (snapped
  under the tracker and as wide as it, or placed and sized in Edit Mode).
- A larger font is safe: rows grow with their text.

## Addons Delphi supports itself

- **Masque.** If Masque is installed, Delphi adds the heading's icon button and each line's icon button to a Masque
  group, `"Delphi"` / `"Quest list"`, naming only the `Icon` region. Masque skins buttons that hold an icon and nothing
  else, so the list's text and background are not its business.
- **EllesmereUI.** Delphi registers a skin of its own frames through EllesmereUI's skinning API
  (`EllesmereUI.RegisterSkin`). It asks for the player's chosen font on the list's text and a squared icon in the
  heading, and leaves the list's shape alone. It can be switched off in EllesmereUI's options, where third-party skins
  are listed.
- **ElvUI and its skin packs.** ElvUI skins are written on ElvUI's side and reach into the frame they style. The names
  above are what such a skin needs; Delphi calls nothing of ElvUI's.

Written from each addon's own documentation. None of the three has been run beside Delphi yet.
