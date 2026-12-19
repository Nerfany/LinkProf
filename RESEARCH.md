# Profession links in WoW Forever: what breaks, what exists, what to build

Research date: 2026-12-10. Client build in scope: Forever 1.60.1 (`## Interface: 16001`).

## 1. The bug

A profession link is a chat hyperlink:

```
|cffffd000|Htrade:<spellID>:<rank>:<maxRank>:<GUID>:<bits>|h[<profession>]|h|r
```

`<bits>` is one bit per recipe of that profession, in DBC order, six recipes per base64
character. The client's own documentation for the link type states the failure mode in one
sentence:

> The client must know the player who sent the link. If the client does not know the player,
> it asks the server for the name. The link opens when the answer arrives.

So a click is a *server round trip*, not a local render. When the answer never arrives the
click is silently swallowed: no window, no error, no tooltip. The same document names the
second failure mode:

> A link holds one bit for each recipe of the profession, in the order of the DBC files. If two
> clients have different DBC files, the link does not open, or it shows the wrong recipes.

Field reports pin the trigger to server-side reachability, not to addons: links that do not
open for other players even with every addon disabled, across trade, general and services
channels, for whispers, and for party members invited to rule out a layer mismatch.

Layers and trade channels are the pattern: the client can resolve a GUID it has seen (same
layer, same guild, same group), and cannot resolve one it has not. The native path is a
server lookup with no client-side fallback, and no addon can repair it — the client either
gets the answer or it does not.

Two consequences for an addon:

1. **It cannot make Blizzard's window open.** Anything that claims to "fix the link" has to
   carry the recipe data itself and draw its own window.
2. **It can only show data it has.** Recipe lists must come from somewhere: the owner's
   client (sync), or a link that did open on this client (harvest).

## 2. What already exists

Guild profession browsers are a mature, crowded niche. Download counts are CurseForge, as of
2026-12-10.

| Addon | Author | License | Downloads | What it does |
|---|---|---|---|---|
| Profession Master | Kurkidentron | ARR | 1,093,210 | Roster-wide profession and recipe search; `!who` chat command; multi-flavor; ~4 years old |
| Guildy – Guild Window | Conoar | GPL-3.0 | 81,479 | Full guild window replacement; professions and recipe search tabs; harvests clicked links |
| Guild Professions & Recipes | Nedyar94 | MIT | 7,593 | Guild-wide sync over addon messages; orders, cooldowns, offline members; source on GitHub |
| Guild Professions Forever | Arnvald | ARR | 3,626 | Orders, cooldowns, auction house, mailbox; the most feature-complete Forever-only browser |
| Profession Link Forever | Bruners | Public domain | 1,667 | Puts *your* link in guild chat or a whisper; does not fix other people's clicks |
| Zunftbuch | Cesira | MIT | 719 | Multi-game guild profession book; reverse search (item -> who makes it) |
| GuildLedger | Donkx | ARR | 518 | Profession ledger with spreadsheet export |
| Marketplace | yenst | MIT | 386 | Every recipe, including recipes nobody in the guild has |
| Guild Profession Roster | Kedger | ARR | 292 | Plain roster of who has which profession |
| Guild Recipe Book | nagur | ARR | 171 | Minimal guild recipe list |
| GuildCrafters Forever | jamiforever | GPLv3 | 159 | Talents, crafting requests, guild crafter directory |

Plus one piece of prior art that is not a guild browser and is the closest thing to a fix:

- **OctoTradeLink** — a client-side addon for the OctoWoW/Turtle-derived gateway
  (`client_addons/OctoTradeLink/OctoTradeLink.lua`). It post-hooks `SetItemRef`, parses
  `trade:<GUID>:<professionSpell>:<skillLine>`, asks the owner over a shared channel and
  renders the reply in its own scroll frame. Its own comment describes why it exists: "The
  native request the client sends for another player's trade link is dropped by the gateway."
  It is built for a different client, and both sides must run it.

**The gap.** Every guild browser answers "who in my guild can make X". None of them answers
"the link in front of me is dead, show me what it was pointing at". Guildy is the only one
that even observes clicked links (it can open online members' books through `SetItemRef`), but
it is a whole guild-window suite, not a link fixer.

## 3. Build or not?

- If the goal is **guild-wide profession knowledge**, do not build: Guild Professions &
  Recipes (MIT, source available) or Guild Professions Forever already do it, and Profession
  Master has 1.1M downloads and a decade of edge cases.
- If the goal is **the dead link itself**, build — that niche is empty on Forever, and the
  piece that makes it work is small: one post-hook, a store, and a plain frame.

## 4. What LinkProf is

A small addon with one job: **clicking a profession link always shows something.**

```
click
  -> post-hook SetItemRef (never replace the global: replacing it taints every chat link)
  -> wait up to 2s (configurable, 0-5)
  -> if the native window opened and shows the right player and profession: done
  -> otherwise re-issue the link as trade:<guid>:<spell>:<skill> (the GUID-first form the
     client opens directly, a different code path than the bitmap link)
  -> otherwise show our own window from the store
  -> otherwise, if the owner runs LinkProf, ask them for the recipe list and show it when
     it arrives
  -> otherwise say plainly that there is no list yet, and how to get one
```

Data sources, in order of trust:

1. **Own scan** — `GetProfessions`/`GetProfessionInfo` for rank and max without opening
   anything; `GetTradeSkillLine`/`GetNumTradeSkills`/`GetTradeSkillRecipeLink` (and the
   `GetCraft*` equivalents for Enchanting) for the recipe list when a window is open.
2. **Link harvest** — when a linked window does open, the book is stored under the GUID from
   the link, so every link that works teaches the database something.
3. **Sync** — `LINKPROF` addon messages on GUILD/PARTY/RAID. On login a member announces
   `H <guid> <skill>:<rank>:<max>,...` (rank and max only, one message). Recipe lists are
   pulled on demand with `Q <guid> <skill>` and answered in chunked `B` messages, each at
   most 250 bytes, under the client's burst limit (9 in a row, then ~1/s).

Why this is not another guild browser: there is no roster tab, no orders, no cooldowns. The
window opens *because you clicked a link*, shows that one book, and closes.

## 5. What it cannot do

- It cannot make Blizzard's own window open for a player the server cannot resolve.
- It cannot read the recipe bitmap out of the link. The bitmap is indexed in DBC order, and
  the client exposes that order only for a profession the player has. Decoding it is possible
  in principle for the twelve Forever professions, but it would still be a list of IDs, not a
  book the client will render.
- It cannot show a book from a player who does not run LinkProf and whose links never open on
  this client. The window says so instead of pretending.
- Party and raid sync work only while the group exists; there is no cross-realm directory.

### Verification status of the client-side claims

| Claim | Backed by |
| --- | --- |
| `trade:<guid>:<spell>:<skill>` opens a book when the client can resolve the GUID | OctoTradeLink's shipped behaviour on Forever (its only job is re-issuing clicks), and `GetTradeSkillListLink`'s own format |
| `IsTradeSkillLinked()` / `GetTradeSkillLine()` identify a linked window | ClassicAPI `TradeSkillUI.md`, and both Guildy and Guild Professions & Recipes read a linked book the same way |
| `GetTradeSkillRecipeLink(index)` yields `\|Henchant:` for Enchanting | ClassicAPI, and Guildy's harvest of clicked `Henchant` links |
| The bitmap cannot be decoded for a profession you do not have | ClassicAPI ("the client must know the player"), matching every addon that harvests links instead of decoding them |
| `GetProfessions`/`GetProfessionInfo` slot layout | Guildy and Nedyar both call it this way, with `GetProfessionInfo(index)` returning name, rank, max, numSpells, spellOffset, skillLine |

The 3.3.5 FrameXML mirror (`tekkub/wow-ui-source@3.3.5`) is gone, so the legacy globals could
not be read from client source directly; they were checked against ClassicAPI and against two
addons that use them in production. Every call in `LinkProf` that depends on these is wrapped
in `ns.Try` or a `pcall`, and every fallback ends in "show our own window", so a wrong
assumption degrades the feature instead of breaking the click.

## 6. Sources

- ClassicAPI, `docs/api/TradeSkillUI.md` (link format, the "client must know the player"
  sentence, bitmap order) — octowow.st/git/lightblade/ClassicAPI
- OctoTradeLink, `client_addons/OctoTradeLink/OctoTradeLink.lua` — octowow.st/git/praxis/WoW-Hybrid-gateway
- Blizzard forums: `/t/profession-chat-link-cant-be-clicked-by-others/2414017`,
  `/t/profession-link-not-working-wow-forever/2426853`
- NaowhForever PR #514 (2026-12-08) — the Link tooltip now tells players to open a chat box
  first; the underlying click path is unchanged
- Forever client UI source, branch `forever` (Gethe/wow-ui-source): `Blizzard_Professions*`,
  `Blizzard_ChatFrameBase`
- CurseForge project pages for the addons in the table
