# LinkProf

**Profession links in chat often do nothing when you click them.** LinkProf works around
that: clicking a link shows the player's recipes in its own window instead of nothing
happening.

Best when both players have the addon. LinkProf asks the player who posted the link for
their recipe list over guild, party or raid chat. Books already saved from your characters
or from earlier links show without them online.

## Features

- **Search across all your characters, guild and friends:** who can make what.
- **Filter by category, armor and slot.**
- **Hover a recipe for reagents and craft cost; click it to put its link in chat.**
- **Minimap button, a LinkProf button on the profession window, and `/lp scan` to record
  your own professions.**

## Install

Download from [CurseForge](https://www.curseforge.com/wow/addons/linkprof),
[Wago Addons](https://addons.wago.io/addons/linkprof),
[WowAddons.gg](https://wowaddons.gg/nerfany/LinkProf) or the
[GitHub releases](https://github.com/Nerfany/LinkProf/releases), or:

1. Copy the `LinkProf` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
2. Restart the client (or `/reload`).

Both players need the addon for the sync part; showing books you already have works alone.

## Getting started

- Click any profession link in chat — that's it.
- Or click the minimap button to browse all your saved books.
- Run `/lp scan` once on each character to record your own professions.

## Commands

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

## Notes and limits

- It can't force the game's window open when the server can't find the player.
- A character appears only after logging in once with the addon.
- Slot tags are guessed from item tooltips.

## License

MIT. See `LICENSE`.
