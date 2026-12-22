# LinkProf

## 0.28.6

- No gameplay changes; packaging fix for WowAddons.gg: the addon zip now includes
  README, CHANGELOG and LICENSE, and lists Interface 16001 before 16002.

## 0.28.5

- Support WoW Forever 1.60.2 (Interface 16002) while keeping 1.60.1 compatibility.

## 0.28.4

- Same addon as 0.28.3; republished for CurseForge automatic packaging.

## 0.28.3

- A profession link from a stranger now shows their character name instead of the GUID's
  tail: the chat message that carried the link records its sender, the client's
  `GetPlayerInfoByGUID` answers for players it has met, and a linked window's own title
  names the player whose book is open.
- The owner line, the waiting/unknown windows and the whisper target all use that name.

## 0.28.2

- First public release.
- Clicking a profession link shows something even when the game's own window doesn't open: the native window when the server
  answers, the GUID-first `trade:<guid>:<spell>:<skill>` re-issue when the client can open
  it directly, then LinkProf's own browser from the stored book, then a request to the
  owner over addon messages.
- Recipe books are harvested from opened links, from `/lp scan`, and synced over
  GUILD/PARTY/RAID in chunked messages.
- Browser window with minimap button, profession-window button, sidebar of all books,
  search, category/armor/slot filters, and reagent/cost tooltips.
