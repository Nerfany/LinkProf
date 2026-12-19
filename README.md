# ProfLink

Click a profession link in chat and see that player's recipes, even when Blizzard's own
window does not open.

WoW Forever opens a profession link by asking the server who sent it. When the answer never
arrives — a player on another layer, a link posted in a trade channel — the click does
nothing at all. ProfLink watches the click, and when nothing opened it shows the recipe list
from its own store, or asks the owner for it.

## Install

Copy the `ProfLink` folder into `World of Warcraft/_forever_/Interface/AddOns/` and restart
the client. Both sides need the addon for the sync part; the link-harvest part works alone.

## What happens on a click

1. `SetItemRef` is hooked, never replaced (replacing it would taint every chat link click).
2. ProfLink waits up to 2 seconds for Blizzard's window. If it opens with the right player
   and profession, nothing else happens.
3. Otherwise it re-issues the link in the GUID-first form
   `trade:<guid>:<spell>:<skill>`, which is a different client code path and opens directly
   for a reachable guild member.
4. Otherwise it shows its own window from the store.
5. Otherwise, if the owner runs ProfLink, it asks for the recipe list and shows it when the
   reply arrives.
6. Otherwise the window says there is no list yet and what would produce one.

## The window

Three ways in, none of which needs a slash command:

- **The minimap button** opens the browser at whatever you were last reading. Drag it
  around the minimap rim to put it where you want; the angle is saved.
- **A `ProfLink` button on the profession window** shows that profession's book for the
  character you are on.
- **Clicking a profession link in chat** opens the linker's book, with the sidebar there.

The left column lists every book the save file holds, grouped the way a player thinks of
their contacts: `MY CHARACTERS`, `GUILD`, `FRIENDS`, `OTHERS`. Guild and friends are read
from the client's roster (`IsInGuild` + `GetGuildRosterInfo`, `GetNumFriends` +
`GetFriendInfo`), so a character moves between groups when the roster changes. Every
section and every character is collapsible, with Blizzard's own tree toggle art
(`Interface\Buttons\UI-PlusButton-Up` / `UI-MinusButton-Up`, the buttons AceGUI's TreeGroup
and the client's own collapsible lists use), and what is collapsed is remembered in the save
file. The save file is account-wide, so every character you log in with adds its books
there, and `/pl scan` fills in any profession whose recipe list has not been read yet.

Above the column is a **search across every book**: type a recipe and it lists who has it
and in which profession, one row per owner - the recipe on the first line, the owner and
their profession on the second. Clicking a row clears the other filters and opens that book
with the recipe showing. This is the question the addon exists to answer - "who can make this, who do I
whisper" - and answering it book by book would mean opening every book.

Smelting is part of **Mining** because that is where the client puts it: `Smelt Copper` and
friends are trade skill recipes in the Mining skill line, so they are in Mining's book and
searchable there. The client's own `ForeverArtisan_Mining` addon only logs nodes, which is
why an audit of the shipped addons reported Mining as having no recipe list - the game's
Mining window does.

The filters are along the top, in two rows, as the client's own dropdown widget:
`CreateFrame("DropdownButton", ..., "WowStyle1DropdownTemplate")`, with `SetupMenu` adding
one radio row per value and `OverrideText` showing the current one - the same widget Happy
Camper's language picker is. If the client refuses that template the fallback is a flat bar
with a menu under it, never a row of panel buttons. They are built from the book on screen,
so a value that would empty the list cannot be picked, and a filter with nothing to offer
(no armor class, no slot, no role in the book) is hidden rather than shown empty.

A filter is offered only when it means something for that profession and when the book has
at least two values for it. `D.FILTERS` in `ProfLink/Data.lua` says which filters a
profession has at all, read off the client's own `ForeverArtisan_*` addons: Alchemy, Cooking
and First Aid get Category alone (consumables, food and bandages have no role, armor class or
equip slot), Enchanting loses Slot because the slot lives in the recipe name and the category
already splits on it, Engineering loses Role because only goggles carry stats, and Tailoring
loses Armor because every output is cloth. Role is ProfLink's own idea - no client addon has
a tank/healer/caster/melee notion - so its rows come from the roles the book actually has.
There are no page buttons: the list scrolls with the mouse wheel or by dragging the thumb
on its right edge, and it starts at the top whenever a different book is opened. Only the
rows the window can show exist as widgets, so a 500-recipe book costs the same to draw as
a 20-recipe one.

The list itself is plain on purpose: icon, name, and a tag. Everything starts unfiltered,
and the filters only ever remove rows, so an empty filter can never hide a profession's
whole book.

Hovering a row shows what the native profession window shows, in its order and its words:
the profession and recipe name, the item it makes, `Requires:` in red, the recipe's own
description, then the reagents as `0/1 Simple Wood` - green when you have enough, red when
you do not. Below that, what one craft costs and the profit if the made item has a price.
Prices come from an auction addon when one answers `GetSellValue` (or Auctionator's
`Auctionator.API.v1.GetAuctionPriceByItemID`), and from the vendor price otherwise. Clicking
a row puts the best link the client can give for it - the crafted item, else the recipe,
else its name - in the chat box.

Reagents, tools and descriptions are answered by recipe id (`C_TradeSkillUI.GetRecipeSchematic`,
`GetRecipeReagents`, `GetRecipeDescription`, `GetRecipeTools`), which is what makes a book
captured from a chat link work at all: the link carries ids only. Whatever the client will
not answer by id was recorded while that window was open and is kept with the recipe, in a
shared cache every book teaches, so a recipe one character scanned answers for every other
character's book that contains it.

- **Search** — partial and case-insensitive, against both the item a recipe makes and the
  recipe's own name ("transmute" finds "Transmute: Titanium", "titanium" finds it too).
  Several words are ANDed in any order: "mighty str" finds "Elixir of Mighty Strength".
- **Role** — a dropdown: All roles, Tank, Melee DPS, Caster DPS, Healer. The role comes from
  the stats on the item, so an item can be in more than one: MP5 is worn by healers *and* by
  every shaman spec, so it tags both. Strength on tank gear does not also make it melee.
- **Category** — the client's own dividers: `GetRecipeInfo().categoryID` through
  `GetCategoryInfo` when the client answers by id, and the header the window printed above
  the recipe when its book was scanned (recorded as `g`). That second source is what gives a
  stored book cooking's "Agility Food", "Strength Food", "Camping": the client only
  answers by id while a window is open, and no item, subclass or recipe name carries those
  words.
- **Armor** and **Slot** — dropdowns built from the values the open book actually contains;
  enchants have no output item, so their slot comes from the recipe name
  ("Enchant Chest - ...").
- **Reset** — clears every filter and the search box.

Classification is a heuristic read off the item's tooltip, not a hand-curated table: an item
the client has never seen, or a tooltip in a language whose stat names the client does not
expose, simply has no tag and shows up only unfiltered.

## Commands

| Command | Effect |
| --- | --- |
| `/pl who <text>` | players and recipes in the store matching text |
| `/pl link` | put your profession link in the chat box |
| `/pl share` (or `/pl sync`) | announce your professions again |
| `/pl native [0-5]` | seconds to wait for Blizzard's window; no argument toggles 0/2 |
| `/pl mine` | the browser (same as the minimap button) |
| `/pl scan` | read your own professions now |
| `/pl autoscan` | read them once per login when one is missing; toggles |
| `/pl items` | class and slot of every recipe in the window |
| `/pl debug` | debug output |
| `/pl dump` | what is stored for this guild |

## How the data gets there

- **Own scan** — `GetProfessions`/`GetProfessionInfo` for every profession's rank and max,
  and the 3.3.5 trade-skill and craft windows for the recipe list (the same calls that read
  a linked book, which is how a working link teaches the store).
- **Link harvest** — a linked window that does open is stored under the GUID in the link.
- **Sync** — `PROFLINK` addon messages over GUILD, PARTY or RAID. Rank and max are announced
  once per login; recipe lists are pulled when someone clicks a link, in chunks of at most
  250 bytes, under the client's burst limit.

Storage is per GUID, per skill line, in `ProfLinkDB`:

```lua
ProfLinkDB.players[guid] = {
  name = "Makira", realm = "", seen = 1733740000,
  books = {
    [171] = { rank = 300, max = 300, ids = { 2259, 3101 }, ts = 1733740000, src = "sync" },
  },
}
```

## Tests

The addon is plain Lua 5.1 and loads headless against a stub client:

```sh
lua tests/run.lua
```

319 checks cover link parsing (both formats), the bitmap decoder, store merge rules, the
chunked sync protocol (including malformed messages and a message flood), commands, the
click decision, the two end-to-end click paths (stored book, and asking the owner), the
`/pl link` hand-off to the chat box, the entry points (minimap button, profession window
button, browser), and the filters: role tags (including MP5 and the tank/melee overlap),
the client category divider, armor and slot, and search.

## Troubleshooting

- Our window closed by itself: the native one answered late and won. That is the intended
  order; `/pl native 0` stops the wait if the 2 seconds annoy you.
- Nothing at all happens: the click never reached `SetItemRef` (a chat frame with a custom
  link handler) or the link has no GUID. `/pl debug` shows what was parsed.
- The wrong person's list: `/pl dump` shows what is stored per GUID; `/pl share` re-announces.

## Limits

- It cannot make Blizzard's window open for a player the server cannot resolve.
- A character appears in the sidebar only after it has logged in once with the addon
  enabled. There is no way to read a book that was never opened: the client exposes the
  recipe list of the open window only, which is why `/pl scan` opens each profession for a
  moment instead of reading them behind the scenes.
- It cannot decode the recipe bitmap in the link: the DBC order it indexes is not exposed for
  a profession the player does not have.
- A player who does not run ProfLink, and whose links never open on this client, has no
  recipe list to show. The window says so.
- Role and slot tags are inferred from tooltips. They are right for the gear the client can
  resolve, and absent for everything else.

## License

MIT. See `LICENSE`.
