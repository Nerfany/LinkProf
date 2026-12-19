# LinkProf

## 0.28.2

- First public release.
- Clicking a profession link shows something even when the game's own window doesn't open: the native window when the server
  answers, the GUID-first `trade:<guid>:<spell>:<skill>` re-issue when the client can open
  it directly, then LinkProf's own browser from the stored book, then a request to the
  owner over addon messages.
- Recipe books are harvested from opened links, from `/lp scan`, and synced over
  GUILD/PARTY/RAID in chunked messages.
- Browser window with minimap button, profession-window button, sidebar of all books,
  search, role/category/armor/slot filters, and reagent/cost tooltips.
