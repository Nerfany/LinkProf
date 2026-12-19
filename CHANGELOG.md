# ProfLink

## 0.26.0

- First public release.
- Clicking a profession link always shows something: the native window when the server
  answers, the GUID-first `trade:<guid>:<spell>:<skill>` re-issue when the client can open
  it directly, then ProfLink's own browser from the stored book, then a request to the
  owner over addon messages.
- Recipe books are harvested from opened links, from `/pl scan`, and synced over
  GUILD/PARTY/RAID in chunked messages.
- Browser window with minimap button, profession-window button, sidebar of all books,
  search, role/category/armor/slot filters, and reagent/cost tooltips.
