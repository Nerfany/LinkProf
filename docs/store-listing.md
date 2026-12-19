# LinkProf — store listing text

Copy-paste text for the GitHub repo, CurseForge, Wago Addons and WowAddons.gg.
Keep the short summary under the character limits noted per field.

## GitHub

**Description** (max 350 chars):

```text
Profession links in chat often do nothing when clicked. LinkProf shows the player's recipes in its own window instead. Best when both players have the addon; saved books work offline too.
```

**Topics:**

```text
wow-forever, wow-addon, professions, crafting, recipe-search, lua, curseforge
```

**Social preview:** `assets/logo-400.png` (Settings → Social preview → Upload image).

**Release:** tag `v0.28.2`, title `LinkProf 0.28.2`, asset `dist/LinkProf-0.28.2.zip`,
body = the 0.28.2 section of `CHANGELOG.md`.

## CurseForge project fields

| Field | Value |
| --- | --- |
| Name | LinkProf (slug `linkprof` is free on CurseForge and Wago Addons; addon folder/toc is `LinkProf`) |
| Summary | Profession links in chat often do nothing when clicked. LinkProf shows the player's recipes in its own window instead — best when both players have the addon. |
| Game | World of Warcraft |
| Class | Addons |
| Main category | Professions |
| Additional categories | Chat & Communication, Trade Skills (pick the closest available) |
| License | MIT |
| Source | https://github.com/Nerfany/LinkProf |
| Issues | https://github.com/Nerfany/LinkProf/issues |
| File tags | Forever, 1.60.1 |
| Release type | Release |
| Logo | assets/logo-400.png |
| Screenshots | 3–6 in-game shots (browser, search, tooltip, minimap) |

## Short description (CurseForge)

Profession links in chat often do nothing when you click them. LinkProf works around that: clicking a link shows the player's recipes in its own window instead of nothing happening.

Best when both players have the addon. LinkProf asks the player who posted the link for their recipe list over guild, party or raid chat. Books already saved from your characters or from earlier links show without them online.

Features:
- Search across all your characters, guild and friends: who can make what.
- Filter by role, category, armor and slot.
- Hover a recipe for reagents and craft cost; click it to put its link in chat.
- Minimap button, a LinkProf button on the profession window, and /lp scan to record your own professions.

It can't force the game's window open when the server can't find the player. A character appears only after logging in once with the addon. Role and slot tags are guessed from item tooltips.

## Long description (Wago / WowAddons)

Profession links in chat often do nothing when you click them. LinkProf works around that: clicking a link shows the player's recipes in its own window instead of nothing happening.

Best when both players have the addon. LinkProf asks the player who posted the link for their recipe list over guild, party or raid chat. Books already saved from your characters or from earlier links show without them online.

### Features

- Search across all your characters, guild and friends: who can make what.
- Filter by role, category, armor and slot.
- Hover a recipe for reagents and craft cost; click it to put its link in chat.
- Minimap button, a LinkProf button on the profession window, and /lp scan to record your own professions.

It can't force the game's window open when the server can't find the player. A character appears only after logging in once with the addon. Role and slot tags are guessed from item tooltips.

### Install

1. Copy the `LinkProf` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
2. Restart the client (or `/reload`).

Both players need the addon for the sync part; showing books you already have works alone.

### Getting started

- Click any profession link in chat — that's it.
- Or click the minimap button to browse all your saved books.
- Run `/lp scan` once on each character to record your own professions.

### Commands

| Command | What it does |
| --- | --- |
| `/lp who <text>` | find players and recipes matching text |
| `/lp link` | put your own profession link in the chat box |
| `/lp share` | announce your professions to your group or guild again |
| `/lp mine` | open the browser (same as the minimap button) |
| `/lp scan` | read your own professions now |
| `/lp autoscan` | scan missing professions automatically at login (toggle) |
| `/lp native [0-5]` | seconds to wait for Blizzard's window before LinkProf steps in (default 2) |
| `/lp debug` | show what LinkProf parsed from a clicked link |
| `/lp dump` | show what LinkProf has stored for your guild |

### Notes and limits

- LinkProf can't force Blizzard's window open when the server can't resolve the player; it
  shows its own window instead.
- A character appears in the list only after it has logged in once with LinkProf enabled.
- If the player who posted the link doesn't use LinkProf and their link never opens for
  you, there's no recipe list to show — the window tells you so.
- Role and slot tags are guessed from item tooltips, so some items have no tag.
- Smelting recipes live under Mining, because that's where the game puts them.

### License

MIT. Source code and issue tracker: https://github.com/Nerfany/LinkProf

## File changelog (first upload)

Initial public release (0.28.2).

- Clicking a profession link shows something even when the game's own window doesn't open: the native window when the server
  answers, a direct re-issue of the link when the client can open it, then LinkProf's own
  browser from its saved books, then a request to the owner over addon messages.
- Recipe books are collected from opened links, `/lp scan`, and synced between players over
  guild, party and raid chat.
- Browser window with minimap button, profession-window button, sidebar of all books,
  cross-book search, Role/Category/Armor/Slot filters, and reagent/cost tooltips.
