# ProfLink

**Click a profession link in chat and actually see that player's recipes** — even when
Blizzard's own window refuses to open.

In WoW Forever, clicking someone's profession link asks the server who they are. If the
server doesn't answer (another layer, a trade-channel post, a player out of reach), the
click does nothing. ProfLink catches that click and shows you the recipe list from its own
saved books, or asks the owner for it.

## Features

- **Dead links now work.** Click a profession link and ProfLink shows the player's recipes
  in its own window instead of nothing happening.
- **Search who can make what.** Type a recipe (e.g. "transmute" or "mighty str") and see
  every character in your books who has it, and which profession it belongs to.
- **All your characters' books in one place.** Every character you log in with adds its
  professions to an account-wide list, grouped into My Characters, Guild, Friends and
  Others.
- **Filters that make sense.** Narrow a book by Role (tank, healer, caster, melee),
  Category, Armor and Slot — only the options that exist in that profession are shown.
- **Reagents and cost on hover.** Hover a recipe to see the item it makes, the reagents
  (green if you have enough, red if not), and what one craft costs — using auction prices
  when you have an auction addon, vendor prices otherwise.
- **Share a recipe link.** Click a recipe to put its link in your chat box.
- **Sync between players.** If the person whose link you clicked also uses ProfLink, the
  addon asks them for their recipe list over guild, party or raid chat.
- **Minimap button.** One click opens the browser; drag it around the minimap to place it
  where you like. There is also a `ProfLink` button on your profession window.

## Install

1. Copy the `ProfLink` folder into `World of Warcraft/_forever_/Interface/AddOns/`.
2. Restart the client (or `/reload`).

Both players need the addon for the sync part; showing books you already have works alone.

## Getting started

- Click any profession link in chat — that's it.
- Or click the minimap button to browse all your saved books.
- Run `/pl scan` once on each character to record your own professions.

## Commands

| Command | What it does |
| --- | --- |
| `/pl who <text>` | find players and recipes matching text |
| `/pl link` | put your own profession link in the chat box |
| `/pl share` | announce your professions to your group or guild again |
| `/pl mine` | open the browser (same as the minimap button) |
| `/pl scan` | read your own professions now |
| `/pl autoscan` | scan missing professions automatically at login (toggle) |
| `/pl native [0-5]` | seconds to wait for Blizzard's window before ProfLink steps in (default 2) |
| `/pl debug` | show what ProfLink parsed from a clicked link |
| `/pl dump` | show what ProfLink has stored for your guild |

## Notes and limits

- ProfLink can't force Blizzard's window open when the server can't resolve the player;
  it shows its own window instead.
- A character appears in the list only after it has logged in once with ProfLink enabled.
- If the player who posted the link doesn't use ProfLink and their link never opens for
  you, there's no recipe list to show — the window tells you so.
- Role and slot tags are guessed from item tooltips, so some items have no tag.
- Smelting recipes live under Mining, because that's where the game puts them.

## License

MIT. See `LICENSE`.
