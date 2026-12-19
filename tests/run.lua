-- Headless tests for LinkProf. Run from the repo root:
--     lua tests/run.lua
-- The client is stubbed by tests/wow.lua; everything below exercises our own logic.

local here = arg[0]:match("^(.*)/[^/]*$") or "."
local root = here .. "/.."

package.path = here .. "/?.lua;" .. package.path

local wow = dofile(here .. "/wow.lua")

local pass, fail = 0, 0
local current = "?"

local function check(condition, message)
  if condition then
    pass = pass + 1
  else
    fail = fail + 1
    io.write(("FAIL [%s] %s\n"):format(current, message or "assertion"))
  end
end

local function eq(actual, expected, message)
  check(actual == expected, ("%s: expected %s, got %s"):format(
    message or "value", tostring(expected), tostring(actual)))
end

local function test(name, fn)
  current = name
  wow.reset()
  local ok, err = pcall(fn)
  if not ok then
    fail = fail + 1
    io.write(("FAIL [%s] error: %s\n"):format(name, tostring(err)))
  end
end

-- Load the addon the way the client does: every file with the addon name as "...".
local ADDON = "LinkProf"
local FILES = {
  "Core.lua", "Data.lua", "Link.lua", "Store.lua", "Item.lua", "Scan.lua",
  "Sync.lua", "Click.lua", "UI.lua", "Commands.lua", "Entry.lua",
}

local ns = {}
local function load()
  -- The client passes (addonName, addonTable); every file writes into the same table.
  for _, file in ipairs(FILES) do
    local chunk, err = loadfile(root .. "/" .. ADDON .. "/" .. file)
    if not chunk then error(err) end
    chunk(ADDON, ns)
  end
  if not ns.Data or not ns.Store or not ns.Sync then
    error("namespace missing: Core.lua must set the second vararg")
  end
end

load()

local function ready()
  ns.DB = nil
  if ns.Item.Reset then ns.Item.Reset() end
  wow.fire("ADDON_LOADED", ADDON)
  ns.Sync.Reset()
  -- The window's state is module-level and would otherwise carry the previous test's book
  -- and its skill line into the next one.
  if ns.UI.ResetState then ns.UI.ResetState() end
end

local OWN = "Player-1-00000001"
local OTHER = "Player-1-00000002"

-- Links ---------------------------------------------------------------------

test("link: format A (spell first, bitmap)", function()
  local info = ns.Link.Parse("trade:9785:300:300:Player-1-00000002:AQID")
  check(info ~= nil, "parsed")
  eq(info.guid, OTHER, "guid")
  eq(info.skill, 164, "skill from spell")
  eq(info.spell, 9785, "spell")
  eq(info.rank, 300, "rank")
  eq(info.max, 300, "max")
  eq(info.bits, "AQID", "bits")
end)

test("link: format A without a guid", function()
  local info = ns.Link.Parse("trade:2259:0:171:0:AAAA")
  check(info ~= nil, "parsed")
  eq(info.guid, nil, "no guid")
  eq(info.skill, 171, "skill")
end)

test("link: format B (guid first)", function()
  local info = ns.Link.Parse("trade:Player-1-00000002:2259:171")
  check(info ~= nil, "parsed")
  eq(info.guid, OTHER, "guid")
  eq(info.skill, 171, "skill")
end)

test("link: wrapped in |H|h", function()
  local info = ns.Link.Parse("|cffffd000|Htrade:2259:300:300:Player-1-00000002:AAAA|h[Alchemy]|h|r")
  check(info ~= nil, "parsed")
  eq(info.guid, OTHER, "guid")
  eq(info.skill, 171, "skill")
end)

test("link: junk is refused", function()
  eq(ns.Link.Parse("item:1234:0:0:0"), nil, "item link")
  eq(ns.Link.Parse("trade:0:0:0:0"), nil, "empty trade link")
  eq(ns.Link.Parse(nil), nil, "nil")
  eq(ns.Link.Parse("trade:99999:0:0:0:AAAA"), nil, "unknown spell and no skill")
end)

test("link: build", function()
  eq(ns.Link.Build(OTHER, 2259, 171), "trade:" .. OTHER .. ":2259:171", "build")
  eq(ns.Link.Build("not-a-guid", 2259, 171), nil, "refuses a bad guid")
end)

test("link: recipe id from an enchant link", function()
  eq(ns.Link.RecipeID("|Henchant:2963|h[Enchant]|h"), 2963, "enchant")
  eq(ns.Link.RecipeID("|Hspell:13262|h[Disenchant]|h"), 13262, "spell")
  eq(ns.Link.RecipeID("nonsense"), nil, "junk")
end)

test("link: bitmap decoding", function()
  -- A=0, Q=16 (bit 4), I=8 (bit 3), D=3 (bits 0 and 1) -> positions 5, 10, 19, 20
  local bits = ns.Link.DecodeBits("AQID")
  eq(#bits, 4, "four bits set")
  eq(bits[1], 11, "first set bit")
  eq(bits[4], 20, "last set bit")
end)

-- Data ----------------------------------------------------------------------

test("data: names and resolution", function()
  eq(ns.Data.SkillName(171), "Alchemy", "skill name")
  eq(ns.Data.SkillByName("alchemy"), 171, "skill by name, case-insensitive")
  eq(ns.Data.ResolveSkill(2259, nil), 171, "spell only")
  eq(ns.Data.ResolveSkill(nil, 164), 164, "skill line wins")
  eq(ns.Data.IsSkill(99999), false, "unknown skill")
end)

-- Store ---------------------------------------------------------------------

test("store: put, merge, and the empty-list rule", function()
  ready()
  eq(ns.Store.Put(OTHER, 171, { rank = 300, max = 300, src = "sync" }), true, "rank only")
  eq(ns.Store.Get(OTHER, 171).rank, 300, "rank stored")
  eq(ns.Store.Has(OTHER, 171), false, "no recipes yet")

  ns.Store.Put(OTHER, 171, { ids = { 2259, 2259, 3101 }, ts = 50, src = "sync" })
  local book = ns.Store.Get(OTHER, 171)
  eq(#book.ids, 2, "duplicates dropped")
  eq(book.rank, 300, "rank survives a list update")
  eq(book.src, "sync", "source")

  ns.Store.Put(OTHER, 171, { ids = {}, src = "sync" })
  eq(#ns.Store.Get(OTHER, 171).ids, 2, "an empty message does not wipe the list")

  ns.Store.Put(OTHER, 171, { ids = {}, empty = true, src = "scan" })
  eq(#ns.Store.Get(OTHER, 171).ids, 0, "a real empty scan does")
end)

test("store: names, counting and the recipe index", function()
  ready()
  ns.Store.Remember(OTHER, "Maren", "TestRealm")
  eq(ns.Store.Name(OTHER), "Maren-TestRealm", "name with realm")
  ns.Store.Put(OTHER, 171, { ids = { 2259, 3101 }, src = "sync" })
  ns.Store.Put(OWN, 164, { ids = { 2018 }, src = "scan" })
  local players, books, recipes = ns.Store.Count()
  eq(players, 2, "players")
  eq(books, 2, "books")
  eq(recipes, 3, "recipes")
  eq(#ns.Store.PlayersWithRecipes(), 2, "index size")
end)

-- Sync ----------------------------------------------------------------------

local sent
local function capture()
  sent = {}
  _G.SendAddonMessage = function(prefix, text, channel)
    sent[#sent + 1] = { prefix = prefix, text = text, channel = channel }
  end
end

test("sync: hello marks a player as running LinkProf", function()
  ready()
  capture()
  ns.Sync.OnMessage("LINKPROF", "H " .. OTHER .. " 171:300:300,164:250:300", "GUILD", "Maren")
  eq(ns.Sync.Known(OTHER), true, "known")
  eq(ns.Store.Get(OTHER, 171).rank, 300, "alchemy rank")
  eq(ns.Store.Get(OTHER, 164).rank, 250, "blacksmithing rank")
  eq(ns.Sync.Known("Player-1-00000009"), false, "strangers are not known")
end)

test("sync: a request for our own book is answered in chunks", function()
  ready()
  ns.DB.settings.share = true
  capture()
  local ids = {}
  for i = 1, 300 do ids[i] = 1000 + i end
  ns.Store.Put(OWN, 164, { rank = 300, max = 300, ids = ids, src = "scan" })
  sent = {} -- ignore the copy the store change sent on its own
  ns.Sync.OnMessage("LINKPROF", "Q " .. OWN .. " 164", "GUILD", "Maren")
  for _ = 1, 20 do wow.clock(1000) end

  check(#sent > 1, "more than one chunk")
  local total
  local assembled = {}
  for _, message in ipairs(sent) do
    eq(#message.text <= 250, true, "chunk fits the client limit")
    eq(message.prefix, "LINKPROF", "prefix")
    eq(message.channel, "GUILD", "channel")
    local g, s, rank, max, seq, count, payload =
      message.text:match("^B (Player%-%d+%-%x+) (%d+) (%d+) (%d+) (%d+)/(%d+) (.*)$")
    check(g == OWN and tonumber(s) == 164, "header names our book")
    eq(tonumber(rank), 300, "rank")
    eq(tonumber(max), 300, "max")
    check(tonumber(seq) >= 1, "sequence number")
    total = tonumber(count)
    for word in payload:gmatch("[^,]+") do assembled[#assembled + 1] = tonumber(word) end
  end
  eq(total, #sent, "total matches the number of messages")
  eq(#assembled, 300, "all recipes reassembled")
  eq(assembled[1], 1001, "first recipe")
  eq(assembled[300], 1300, "last recipe")
end)

test("sync: a book split over several messages is reassembled", function()
  ready()
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 1/2 2259,3101", "GUILD", "Maren")
  eq(ns.Store.Has(OTHER, 171), false, "incomplete book is not stored")
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 2/2 3464", "GUILD", "Maren")
  local book = ns.Store.Get(OTHER, 171)
  eq(#book.ids, 3, "reassembled")
  eq(book.ids[3], 3464, "order kept")
end)

test("sync: malformed books are refused", function()
  ready()
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 1/1 2259,abc", "GUILD", "Maren")
  eq(ns.Store.Has(OTHER, 171), false, "non-numeric recipe")
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 3/2 2259", "GUILD", "Maren")
  eq(ns.Store.Has(OTHER, 171), false, "sequence out of range")
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 1/1 ,2259", "GUILD", "Maren")
  eq(ns.Store.Has(OTHER, 171), false, "leading comma")
  ns.Sync.OnMessage("LINKPROF", "X " .. OTHER, "GUILD", "Maren")
  eq(ns.Store.Known(OTHER), false, "unknown message kind")
end)

test("sync: a message cannot file a book under another player's guid", function()
  ready()
  ns.Store.Remember(OTHER, "Maren")
  ns.Sync.OnMessage("LINKPROF", "H " .. OTHER .. " 171:300:300", "GUILD", "Impostor")
  eq(ns.Store.Get(OTHER, 171), nil, "ignored from the wrong name")
  ns.Sync.OnMessage("LINKPROF", "H " .. OTHER .. " 171:300:300", "GUILD", "Maren")
  eq(ns.Store.Get(OTHER, 171).rank, 300, "accepted from the right name")
end)

test("sync: a refused message is retried, then dropped once stale", function()
  ready()
  ns.DB.settings.share = true
  ns.Store.Put(OWN, 171, { rank = 300, max = 300, src = "list" })
  local attempts = 0
  _G.SendAddonMessage = function() attempts = attempts + 1; return 3 end
  ns.Sync.Announce()
  eq(attempts, 1, "tried once")
  for _ = 1, 40 do wow.clock(1000) end
  check(attempts > 1, "retried while the client refused")
  local settled = attempts
  for _ = 1, 5 do wow.clock(1000) end
  eq(attempts, settled, "no retries once the queued message is stale")
end)

test("sync: our own messages are ignored", function()
  ready()
  ns.Sync.OnMessage("LINKPROF", "H " .. OWN .. " 171:300:300", "GUILD", "Tester")
  eq(ns.Store.Known(OWN), false, "own hello ignored")
end)

test("sync: announce carries rank and max only", function()
  ready()
  capture()
  ns.DB.settings.share = true
  ns.Store.Put(OWN, 171, { rank = 300, max = 300, src = "list" })
  ns.Sync.Announce()
  eq(#sent, 1, "one message")
  eq(sent[1].text, "H " .. OWN .. " 171:300:300", "payload")
end)

-- Commands ------------------------------------------------------------------

test("commands: who and dump print", function()
  ready()
  ns.Store.Remember(OTHER, "Maren")
  ns.Store.Put(OTHER, 171, { ids = { 2259 }, src = "sync" })
  _G.GetSpellInfo = function(id) return id == 2259 and "Flask of the Titans" or nil end
  ns.Commands.Handler("who flask")
  local messages = _G.DEFAULT_CHAT_FRAME.messages
  eq(#messages, 1, "one line")
  check(messages[1]:find("Maren", 1, true) ~= nil, "names the player")
  check(messages[1]:find("Flask of the Titans", 1, true) ~= nil, "names the recipe")

  _G.DEFAULT_CHAT_FRAME.messages = {}
  ns.Commands.Handler("dump")
  eq(#_G.DEFAULT_CHAT_FRAME.messages, 1, "dump line")
  ns.Commands.Handler("nonsense")
  eq(#_G.DEFAULT_CHAT_FRAME.messages, 2, "unknown command answers")
end)

-- Click ---------------------------------------------------------------------

test("scan: a pending click goes stale instead of hijacking a later window", function()
  ready()
  ns.Store.Remember(OTHER, "Maren")
  ns.Scan.Pending(OTHER, 171)
  for _ = 1, 300 do wow.clock(1000) end
  _G.IsTradeSkillLinked = function() return true, "Bob" end
  _G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
  _G.GetNumTradeSkills = function() return 1 end
  _G.GetTradeSkillInfo = function() return "Flask", "" end
  _G.GetTradeSkillRecipeLink = function() return "|Henchant:2963|h[x]|h" end
  ns.Scan.Window()
  eq(ns.Store.Has(OTHER, 171), false, "not filed under the stale click")
  _G.IsTradeSkillLinked = function() return false, nil end
end)

test("data: the name cache is rebuilt once spell data exists", function()
  local real = _G.GetSpellInfo
  _G.GetSpellInfo = function() return nil end
  eq(ns.Data.SkillByName("Smelting"), nil, "unknown before spell data")
  _G.GetSpellInfo = function(id) return id == 2656 and "Smelting" or nil end
  eq(ns.Data.SkillByName("Smelting"), 186, "known after spell data arrives")
  _G.GetSpellInfo = real
end)

test("sync: a chunk cannot downgrade the rank the others carry", function()
  ready()
  ns.Store.Remember(OTHER, "Maren")
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 1 1 2/2 3464", "GUILD", "Maren")
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 1/2 2259", "GUILD", "Maren")
  local book = ns.Store.Get(OTHER, 171)
  eq(book.rank, 300, "rank kept")
  eq(book.max, 300, "max kept")
  eq(#book.ids, 2, "both chunks")
end)

test("sync: a request flood costs one book and cannot grow the queue", function()
  ready()
  ns.DB.settings.share = true
  local ids = {}
  for i = 1, 300 do ids[i] = 1000 + i end
  ns.Store.Put(OWN, 171, { rank = 300, max = 300, ids = ids, src = "scan" })
  local sent = 0
  _G.SendAddonMessage = function() sent = sent + 1 end
  for _ = 1, 200 do ns.Sync.OnMessage("LINKPROF", "Q " .. OWN .. " 171", "GUILD", "Maren") end
  for _ = 1, 4 do wow.clock(1000) end
  check(sent <= 8, "sent " .. sent .. " messages for 200 identical requests")
end)

test("item: a recipe resolves to its output item, armor and slot", function()
  ready()
  wow.installClientData()
  wow.recipeItem[7411] = 1234
  wow.items[1234] = {
    name = "Runed Copper Belt", class = "Armor", sub = "Plate", loc = "INVTYPE_WAIST",
  }
  wow.tooltip["item:1234:0:0:0:0:0:0:0"] = { "+6 Strength", "+9 Stamina" }
  local item = ns.Item.For(7411)
  eq(item.name, "Runed Copper Belt", "item name")
  eq(item.armor, "Plate", "armor class")
  eq(item.slot, "Waist", "slot")
end)

test("item: an enchant has no item, so its name gives the slot", function()
  ready()
  wow.installClientData()
  wow.spells[1234] = "Enchant Chest - Greater Stats"
  wow.tooltip[1234] = { "+15 Intellect", "+15 Spirit" }
  local item = ns.Item.For(1234)
  eq(item.loc, "INVTYPE_CHEST", "slot from the name")
end)

test("layout: groups by category, heading first, with a count", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "A", class = "Armor", sub = "Plate" }
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "B", class = "Armor", sub = "Plate" }
  wow.recipeItem[3] = 33
  wow.items[33] = { name = "C", class = "Consumable", sub = "Elixir" }
  local layout = ns.UI.Layout({ 1, 2, 3 }, {}, {})
  eq(#layout, 5, "two headings and three rows")
  eq(layout[1].header, true, "a heading comes first")
  eq(layout[1].text, "Plate", "heading text")
  eq(layout[1].count, 2, "heading counts its rows")
  eq(layout[2].recipeID, 1, "row under its heading")
  eq(layout[4].header, true, "second heading")
  eq(layout[4].text, "Elixir", "second heading text")
end)

test("layout: a collapsed group keeps its heading and drops its rows", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "A", class = "Armor", sub = "Plate" }
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "B", class = "Armor", sub = "Plate" }
  wow.recipeItem[3] = 33
  wow.items[33] = { name = "C", class = "Consumable", sub = "Elixir" }
  local layout = ns.UI.Layout({ 1, 2, 3 }, {}, { ["Plate"] = true })
  eq(#layout, 3, "heading, one row, heading")
  eq(layout[1].collapsed, true, "marked collapsed")
  eq(layout[2].header, true, "next heading follows straight away")
  eq(layout[3].recipeID, 3, "the plate rows are gone")
end)

test("layout: a filter narrows the rows, never the headings", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "A", class = "Armor", sub = "Plate" }
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "B", class = "Armor", sub = "Plate" }
  local layout = ns.UI.Layout({ 1, 2 }, { armor = "Plate" }, {})
  eq(#layout, 3, "heading plus both rows")
end)

test("ui: the category dropdown opens and a pick filters the list", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Tank Plate", class = "Armor", sub = "Plate" }
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "Caster Robe", class = "Armor", sub = "Cloth" }

  local info = { guid = OTHER, skill = 171, name = "Maren" }
  ns.UI.Show(info, { skill = 171, ids = { 1, 2 }, name = "Maren" })
  eq(ns.UI.State(), "book", "window is up")

  -- The client's own dropdown widget, so this is what the game draws.
  local dd = wow.frames.LinkProfCategory
  eq(dd ~= nil, true, "category dropdown exists")
  eq(dd.style, "DROPDOWN", "built as a DropdownButton")
  eq(dd.text, "All categories", "and shows the current filter")

  -- What the client does when the dropdown is opened: the generator adds the rows.
  local root = dd:OpenMenu()
  eq(#root.radios, 3, "All categories, Plate and Cloth")
  eq(root.radios[1].isSelected(), true, "the current filter is the one marked")
  root.radios[3].onClick(root.radios[3].value)
  eq(ns.UI.filter.category, "Cloth", "picked Cloth")
  eq(dd.text, "Cloth", "the dropdown shows the pick")

  root = dd:OpenMenu()
  eq(root.radios[3].isSelected(), true, "and it is marked the next time it opens")
  root.radios[2].onClick(root.radios[2].value)
  eq(ns.UI.filter.category, "Plate", "picked Plate")
  eq(dd.text, "Plate", "and shows it")
end)

test("ui: the filters sit above the list, and there are no page buttons", function()
  ready()
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = { 1 }, name = "Maren" })
  local dump = {}
  for _, line in ipairs(ns.UI.LayoutDump()) do
    local label = line:match("^(%a+) ")
    dump[label] = line
  end
  check(dump.search ~= nil, "search box placed")
  local searchY = tonumber(dump.search:match("(-?%d+)$"))
  local scrollY = tonumber(dump.scroll:match("(-?%d+)$"))
  check(searchY ~= nil and scrollY ~= nil, "both placed")
  check(searchY > scrollY, "the filter row is above the list")
  eq(wow.frames.LinkProfPrev, nil, "no Prev button")
  eq(wow.frames.LinkProfNext, nil, "no Next button")
end)

test("search: a potion matches on a partial name", function()
  ready()
  wow.installClientData()
  wow.spells[1] = "Elixir of Mighty Strength"
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Elixir of Mighty Strength", class = "Trade Goods" }
  eq(ns.UI.Matches(1, { search = "elix" }), true, "prefix")
  eq(ns.UI.Matches(1, { search = "mighty" }), true, "word in the middle")
  eq(ns.UI.Matches(1, { search = "streng" }), true, "partial word")
  eq(ns.UI.Matches(1, { search = "mighty str" }), true, "every word, in any order")
  eq(ns.UI.Matches(1, { search = "mighty agi" }), false, "a missing word drops it")
end)

test("search: an enchant matches its own name, not just the effect", function()
  ready()
  wow.installClientData()
  wow.spells[1234] = "Enchant Chest - Greater Stats"
  wow.tooltip[1234] = { "+15 Intellect", "+15 Spirit" }
  eq(ns.UI.Matches(1234, { search = "greater" }), true, "effect word")
  eq(ns.UI.Matches(1234, { search = "ench chest" }), true, "two words")
  eq(ns.UI.Matches(1234, { search = "bracer" }), false, "wrong slot")
end)

test("search: the recipe name is searchable when the item is named differently", function()
  ready()
  wow.installClientData()
  wow.spells[2] = "Transmute: Titanium"
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "Titanium Bar", class = "Trade Goods" }
  eq(ns.UI.Matches(2, { search = "titanium" }), true, "item word")
  eq(ns.UI.Matches(2, { search = "transmute" }), true, "recipe word")
end)

test("filter: category is the client's subclass word alone", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Tank Plate", class = "Armor", sub = "Plate" }
  eq(ns.UI.CategoryKey(1), "Plate", "the subclass, as the native window prints it")
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "Healing Potion", class = "Consumable", sub = "Potion" }
  eq(ns.UI.Matches(1, { category = "Plate" }), true, "same category")
  eq(ns.UI.Matches(2, { category = "Plate" }), false, "other category")
end)

test("item: an enchant is named by the trade skill api, not by its spell id", function()
  ready()
  wow.installClientData()
  -- No output item, and no spell with this id: the name can only come from GetRecipeInfo.
  wow.recipes[9001] = { name = "Enchant Chest - Greater Stats" }
  eq(ns.Item.Name(9001), "Enchant Chest - Greater Stats", "named by the trade skill api")
  eq(ns.UI.Matches(9001, { search = "stat" }), true, "the name is searchable")
  eq(ns.UI.Matches(9001, { search = "agi" }), false, "and only the name")
  eq(ns.UI.CategoryKey(9001), "Enchant Chest", "grouped by the slot in the name")
end)

test("ui: enchants are grouped by the slot in their name", function()
  ready()
  wow.installClientData()
  wow.recipes[9001] = { name = "Enchant Chest - Greater Stats" }
  wow.recipes[9002] = { name = "Enchant Bracer - Superior Agility" }
  local layout = ns.UI.Layout({ 9001, 9002 }, {}, {})
  eq(layout[1] and layout[1].header, true, "a header first")
  eq(layout[1] and layout[1].text, "Enchant Chest", "chest section")
  eq(layout[2] and layout[2].recipeID, 9001, "its row")
  eq(layout[3] and layout[3].text, "Enchant Bracer", "bracer section")
  eq(layout[4] and layout[4].recipeID, 9002, "its row")
end)

test("item: an enchant sold on a vellum takes its slot and group from its name", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1234] = 4444
  wow.items[4444] = {
    name = "Enchant Chest - Greater Stats", class = "Consumable", sub = "",
    loc = "INVTYPE_NON_EQUIP_IGNORE",
  }
  wow.tooltip["item:4444:0:0:0:0:0:0:0"] = { "+15 Intellect" }
  local item = ns.Item.For(1234)
  eq(item.loc, "INVTYPE_CHEST", "slot from the name, not the vellum")
  eq(item.nonEquip, true, "flagged as a vellum")
  eq(ns.UI.CategoryKey(1234), "Enchant Chest", "group from the name")
end)

test("filter: search matches the item name, case-insensitively", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Belt of the Fallen", class = "Armor", sub = "Plate" }
  eq(ns.UI.Matches(1, { search = "fallen" }), true, "lowercase needle")
  eq(ns.UI.Matches(1, { search = "boots" }), false, "no match")
end)

test("commands: /lp link puts the link in the chat box and says so", function()
  ready()
  _G.GetTradeSkillLine = function() return nil end
  _G.GetCraftDisplaySkillLine = function() return "Enchanting" end
  local opened = nil
  _G.ChatFrame_OpenChat = function(text) opened = text end
  ns.Commands.Handler("link")
  local link = "trade:" .. OWN .. ":7411:333"
  eq(opened, link, "chat box gets the link")
  local said = false
  for _, msg in ipairs(DEFAULT_CHAT_FRAME.messages) do
    if msg:find("press Enter", 1, true) then said = true end
  end
  eq(said, true, "tells the player what happened")
  _G.ChatFrame_OpenChat = nil
end)

test("commands: /lp link without a profession says which command to use", function()
  ready()
  _G.GetTradeSkillLine = function() return nil end
  _G.GetCraftDisplaySkillLine = nil
  ns.Commands.Handler("link")
  local msg = DEFAULT_CHAT_FRAME.messages[#DEFAULT_CHAT_FRAME.messages] or ""
  eq(msg:find("open a profession first", 1, true) ~= nil, true, "explains why")
end)

test("scan: own professions are read from the skill list, holes and all", function()
  ready()
  wow.professions = { 1, nil, 3, nil, nil, nil }
  wow.professionInfo = {
    [1] = { "Alchemy", nil, 300, 300, nil, nil, 171 },
    [3] = { "Fishing", nil, 200, 300, nil, nil, 356 },
  }
  local skills = ns.Scan.OwnSkills()
  eq(#skills, 2, "two professions, not one")
  eq(skills[1].skill, 171, "alchemy first")
  eq(skills[1].rank, 300, "rank")
  eq(skills[2].skill, 356, "fishing after the hole")
end)

test("scan: own ranks are stored for this character", function()
  ready()
  wow.professions = { 1 }
  wow.professionInfo = { [1] = { "Alchemy", nil, 300, 300, nil, nil, 171 } }
  ns.Scan.Skills()
  local book = ns.Store.Get(OWN, 171)
  eq(book and book.rank, 300, "rank stored")
  eq(ns.Store.Has(OWN, 171), false, "no recipes yet")
end)

test("scan: a sweep refuses when the client cannot open a window", function()
  ready()
  wow.professions = { 1 }
  wow.professionInfo = { [1] = { "Alchemy", nil, 300, 300, nil, nil, 171 } }
  local ok, why = ns.Scan.Sweep()
  eq(ok, false, "no OpenTradeSkill in this client")
  eq(why, "this client cannot open it", "and it says so")
end)

test("store: every character's books are listed for the picker", function()
  ready()
  ns.Store.Remember(OWN, "Maren", "TestRealm")
  ns.Store.Remember(OTHER, "Altria", "TestRealm")
  ns.Store.Put(OTHER, 171, { ids = { 1, 2 }, rank = 300, max = 300 })
  ns.Store.Put(OWN, 164, { rank = 200, max = 300 })
  ns.Store.Put(OWN, 171, { ids = { 5 }, rank = 300, max = 300 })
  local entries = ns.Store.AllBooks()
  eq(#entries, 3, "three books")
  eq(entries[1].name, "Altria", "characters alphabetical")
  eq(entries[2].skill, 171, "alchemy before blacksmithing inside a character")
  eq(entries[2].count, 1, "recipe count")
  eq(entries[3].count, 0, "a rank-only book has no recipes")
end)

test("store: a corrupt save entry is replaced instead of indexed", function()
  ready()
  ns.DB.players[OTHER] = "junk"
  eq(ns.Store.Get(OTHER, 171), nil, "string entry does not crash")
  eq(ns.Store.Put(OTHER, 171, { rank = 300, max = 300 }), true, "can be replaced")
  eq(ns.Store.Get(OTHER, 171).rank, 300, "replaced")
end)

test("click: a linked window without a name is taken as opened", function()
  ready()
  _G.IsTradeSkillLinked = function() return true, nil end
  _G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
  local info = ns.Link.Parse("trade:2259:300:300:" .. OTHER .. ":AAAA")
  eq(ns.Click.NativeShows(info), true, "assume the native window won")
  _G.IsTradeSkillLinked = function() return false, nil end
end)

test("click: a link without a guid ends in the unknown window", function()
  ready()
  ns.DB.settings.nativeWait = 0
  _G.IsTradeSkillLinked = function() return false, nil end
  ns.Click.OnLink("trade:2259:300:300:AAAA", "Alchemy", "LeftButton")
  for _ = 1, 2 do wow.clock(1000) end
  eq(ns.UI.State(), "unknown", "says there is no list yet")
end)

test("click: a link that opens nothing shows the stored book", function()
  ready()
  ns.DB.settings.nativeWait = 0
  ns.Store.Remember(OTHER, "Maren")
  ns.Store.Put(OTHER, 171, { rank = 300, max = 300, ids = { 2259, 3101 }, src = "sync" })
  ns.Click.OnLink("trade:2259:300:300:" .. OTHER .. ":AAAA", "Maren - Alchemy", "LeftButton")
  local state, info = ns.UI.State()
  eq(state, "book", "shows the book")
  eq(info.guid, OTHER, "for the right player")
  eq(info.skill, 171, "and the right profession")
end)

test("click: an owner who runs LinkProf is asked for the list", function()
  ready()
  ns.DB.settings.nativeWait = 0
  ns.Store.Remember(OTHER, "Maren")
  ns.Sync.OnMessage("LINKPROF", "H " .. OTHER .. " 171:300:300", "GUILD", "Maren")
  local sent = {}
  _G.SendAddonMessage = function(_, text) sent[#sent + 1] = text end
  ns.Click.OnLink("trade:2259:300:300:" .. OTHER .. ":AAAA", "Maren - Alchemy", "LeftButton")
  for _ = 1, 2 do wow.clock(1000) end
  eq(ns.UI.State(), "waiting", "waiting window")
  local asked = false
  for _, text in ipairs(sent) do
    if text == "Q " .. OTHER .. " 171" then asked = true end
  end
  eq(asked, true, "asked the owner")
end)

test("click: a trade link in chat records who sent it", function()
  ready()
  local stranger = "Player-1-CC09"
  wow.fire("CHAT_MSG_SAY", "|Htrade:2259:300:300:" .. stranger .. ":AAAA|h[Alchemy]|h",
    "Stranger Sam", "", "", "", 0, 0, 0, "", 0, 0, stranger)
  eq(ns.Store.Name(stranger), "Stranger Sam", "the sender is remembered")
  -- A message with no link teaches nothing: the store only grows for links.
  wow.fire("CHAT_MSG_SAY", "hello", "Chatty", "", "", "", 0, 0, 0, "", 0, 0, "Player-1-CC10")
  eq(ns.Store.Name("Player-1-CC10"), nil, "plain chat is not stored")
end)

test("click: a stranger's link shows their name, not the guid's tail", function()
  ready()
  ns.DB.settings.nativeWait = 0
  local stranger = "Player-1-CC09"
  -- The client names a player it has met, which is how a stranger's link is attributed
  -- before their book has ever been stored.
  wow.playerInfo[stranger] = { name = "Stranger Sam", realm = "TestRealm" }
  _G.IsTradeSkillLinked = function() return false, nil end
  ns.Click.OnLink("trade:2259:300:300:" .. stranger .. ":AAAA", "Alchemy", "LeftButton")
  for _ = 1, 2 do wow.clock(1000) end
  local _, info = ns.UI.State()
  eq(info.name, "Stranger Sam", "the name comes from the client")
end)

test("scan: the linked window's title names the player whose book it is", function()
  ready()
  local stranger = "Player-1-CC09"
  ns.Store.Remember(stranger, nil)
  ns.Scan.Pending(stranger, 171)
  _G.IsTradeSkillLinked = function() return true, "Stranger Sam" end
  _G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
  _G.GetNumTradeSkills = function() return 1 end
  _G.GetTradeSkillInfo = function() return "Flask of the Titans", "" end
  _G.GetTradeSkillRecipeLink = function() return "|Henchant:2963|h[x]|h" end
  ns.Scan.Window()
  eq(ns.Store.Name(stranger), "Stranger Sam", "named from the window")
  _G.IsTradeSkillLinked = function() return false, nil end
end)

test("click: a native window that shows the right book is respected", function()
  ready()
  ns.Store.Remember(OTHER, "Maren")
  local info = ns.Link.Parse("trade:2259:300:300:" .. OTHER .. ":AAAA")
  _G.IsTradeSkillLinked = function() return true, "Maren" end
  _G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
  eq(ns.Click.NativeShows(info), true, "same book")
  _G.GetTradeSkillLine = function() return "Blacksmithing", 300, 300 end
  eq(ns.Click.NativeShows(info), false, "different profession")
  _G.IsTradeSkillLinked = function() return false end
  eq(ns.Click.NativeShows(info), false, "nothing linked")
end)

-- Entry points -------------------------------------------------------------

test("store: our own characters are marked, and sorted first", function()
  ready()
  ns.Store.MarkMine(OWN, "Tester")
  ns.Store.MarkMine("Player-1-00000003", "Alt")
  ns.Store.Remember(OTHER, "Zed")
  ns.Store.Put(OTHER, 171, { ids = { 2259 }, src = "sync" })
  ns.Store.Put("Player-1-00000003", 164, { ids = { 1 }, src = "scan" })
  eq(ns.Store.IsMine(OWN), true, "own guid is mine")
  eq(ns.Store.IsMine("Player-1-00000003"), true, "alt is mine")
  eq(ns.Store.IsMine(OTHER), false, "a stranger is not")
  local books = ns.Store.AllBooks()
  eq(books[1].guid, "Player-1-00000003", "an alt comes before a stranger")
  eq(books[1].mine, true, "and is flagged")
  eq(books[#books].mine, false, "the stranger is not")
end)

test("ui: the browser opens on our own book without a link", function()
  ready()
  ns.Store.MarkMine(OWN, "Tester")
  ns.Store.Put(OWN, 164, { rank = 300, max = 300, ids = { 9785, 9787 }, src = "scan" })
  ns.Store.Put(OTHER, 171, { ids = { 2259 }, src = "sync" })
  ns.UI.ShowBrowser()
  local state, info = ns.UI.State()
  eq(state, "book", "shows a book")
  eq(info.guid, OWN, "our own, not the stranger's")
  eq(info.skill, 164, "blacksmithing")
end)

test("ui: the browser with nothing stored says so instead of failing", function()
  ready()
  ns.UI.ShowBrowser()
  eq(ns.UI.State(), "browser", "a message window")
end)

test("ui: toggle opens and closes", function()
  ready()
  ns.UI.Hide()
  ns.UI.ToggleBrowser()
  check(ns.UI.IsShown(), "open after the first toggle")
  ns.UI.ToggleBrowser()
  eq(ns.UI.IsShown(), false, "closed after the second")
end)

test("entry: the minimap button opens the window", function()
  ready()
  ns.UI.Hide()
  local button = wow.frames["LinkProfMinimapButton"]
  check(button ~= nil, "button exists")
  check(button.scripts.OnClick ~= nil, "and has a click handler")
  button.scripts.OnClick(button)
  check(ns.UI.IsShown(), "the window opened")
  button.scripts.OnClick(button)
  eq(ns.UI.IsShown(), false, "and closed again")
end)

test("ui: a shorter list pulls the scroll back instead of showing nothing", function()
  ready()
  wow.installClientData()
  local ids = {}
  for i = 1, 60 do ids[i] = i end
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = ids, name = "Maren" })
  local scroll = wow.frames.LinkProfScroll
  check(scroll ~= nil, "scroll frame exists")
  -- The client sizes the frame from its anchors; the stub has to be told.
  scroll:SetHeight(340)
  scroll:SetVerticalScroll(900)
  ns.UI.Refresh()
  check((scroll:GetVerticalScroll() or 0) < 900, "pulled back into range")

  -- And switching to a book with two recipes starts at the top.
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = { 1, 2 }, name = "Maren" })
  eq(scroll:GetVerticalScroll() or 0, 0, "new book starts at the top")
end)

-- Every row of the list is a widget in the content frame, anchored at its own height.
-- The client scrolls that frame; the addon never rebinds rows to a scroll position.
local function rowStats(content)
  local shown, lowest = 0, 0
  for _, child in ipairs(content.children or {}) do
    if child.IsShown and child:IsShown() then
      shown = shown + 1
      local point = child.points and child.points[1]
      local y = point and point[3]
      if type(y) == "number" and y < lowest then lowest = y end
    end
  end
  return shown, lowest
end

local function manyIDs(n)
  local ids = {}
  for i = 1, n do ids[i] = i end
  return ids
end

test("ui: only the rows the window shows are widgets", function()
  ready()
  wow.installClientData()
  local ids = manyIDs(40)
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = ids, name = "Maren" })
  local content = wow.frames.LinkProfScrollContent
  local shown = rowStats(content)
  -- A widget per recipe is what made the frame rate drop on a 122-recipe book.
  check(shown <= 21, "a window of rows, not one per recipe: " .. shown)
  check(shown >= 18, "enough rows to fill the window: " .. shown)
  check((content:GetHeight() or 0) >= 40 * 20, "content is as tall as the list")
end)

test("ui: scrolling down moves the window, it does not empty it", function()
  ready()
  wow.installClientData()
  local ids = manyIDs(60)
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = ids, name = "Maren" })
  local scroll = wow.frames.LinkProfScroll
  local content = wow.frames.LinkProfScrollContent
  scroll:SetHeight(340)
  local before = content:GetHeight()
  scroll:SetVerticalScroll(600)
  ns.UI.Refresh()
  local shown, lowest = rowStats(content)
  check(shown >= 18, "rows are still placed after scrolling, got " .. shown)
  check(lowest <= -600, "the window shows rows from 600px down: " .. lowest)
  eq(content:GetHeight(), before, "the content did not shrink")
end)

test("ui: the scroll thumb drags with the mouse", function()
  ready()
  wow.installClientData()
  local ids = manyIDs(60)
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = ids, name = "Maren" })
  local scroll = wow.frames.LinkProfScroll
  scroll:SetHeight(340)
  scroll._cx, scroll._cy = 0, 0
  scroll:SetVerticalScroll(0)
  ns.UI.Refresh()

  local thumb
  for _, child in ipairs(scroll.children or {}) do
    if child.kind == "Button" then thumb = child end
  end
  check(thumb ~= nil, "the thumb is a frame, so it can be dragged")

  -- Grab at the top of the view, drag the cursor to the middle of it.
  wow.cursor.x, wow.cursor.y = 0, 170
  thumb.scripts.OnDragStart(thumb)
  wow.cursor.x, wow.cursor.y = 0, 0
  thumb.scripts.OnUpdate(thumb)
  local moved = scroll:GetVerticalScroll() or 0
  check(moved > 0, "dragging moves the view, got " .. moved)

  thumb.scripts.OnDragStop(thumb)
  check(thumb.scripts.OnUpdate == nil, "the drag stops tracking the cursor")
end)

test("ui: a search after scrolling puts the matches on screen", function()
  ready()
  wow.installClientData()
  wow.items[1001] = { name = "Elixir of Mighty Strength", quality = 2 }
  wow.recipeItem[1] = 1001
  local ids = manyIDs(60)
  ns.UI.Show({ guid = OTHER, skill = 171, name = "Maren" },
    { skill = 171, ids = ids, name = "Maren" })
  local scroll = wow.frames.LinkProfScroll
  scroll:SetHeight(340)
  scroll:SetVerticalScroll(600)

  ns.UI.filter.search = "elix"
  ns.UI.Refresh()
  eq(scroll:GetVerticalScroll() or 0, 0, "the view is back at the top of the matches")
  local shown = rowStats(wow.frames.LinkProfScrollContent)
  check(shown >= 1, "the match is placed, got " .. shown)

  ns.UI.filter.search = ""
  ns.UI.Refresh()
end)

test("entry: the minimap button drags around the minimap and stays there", function()
  ready()
  local button = wow.frames["LinkProfMinimapButton"]
  check(button ~= nil, "button exists")

  -- Straight east of the minimap centre: 0 degrees.
  wow.cursor.x, wow.cursor.y = 100, 0
  button.scripts.OnDragStart(button)
  button.scripts.OnUpdate(button, 0)
  button.scripts.OnDragStop(button)
  eq(ns.DB.settings.minimapAngle, 0, "angle saved")
  check(math.abs(button.point[4] - 76) < 1e-6, "anchored on the rim, east")
  check(math.abs(button.point[5]) < 1e-6, "and not above or below")

  -- Straight north: 90 degrees.
  wow.cursor.x, wow.cursor.y = 0, 100
  button.scripts.OnDragStart(button)
  button.scripts.OnUpdate(button, 0)
  button.scripts.OnDragStop(button)
  eq(ns.DB.settings.minimapAngle, 90, "angle saved again")
  check(math.abs(button.point[4]) < 1e-6, "now straight up")

  -- A reload keeps it: the saved angle is what the next placement uses.
  wow.fire("PLAYER_ENTERING_WORLD")
  check(button.point[5] > 70, "placed by the saved angle, not the default")
end)

test("entry: a drag that never moves does not overwrite the angle", function()
  ready()
  ns.DB.settings.minimapAngle = 45
  local button = wow.frames["LinkProfMinimapButton"]
  button.scripts.OnDragStart(button)
  button.scripts.OnDragStop(button)
  eq(ns.DB.settings.minimapAngle, 45, "unchanged")
end)

-- One table for every profession, so "does this group like the profession window does"
-- stays checked instead of being re-derived by hand each time.
test("ui: professions group by the client's own subclass word", function()
  ready()
  wow.installClientData()

  local nextID = 7000
  local function book(entries)
    local ids = {}
    for i, entry in ipairs(entries) do
      local id = nextID
      nextID = nextID + 1
      wow.spells[id] = entry[1]
      if entry[2] then
        local itemID = 8000 + id
        wow.items[itemID] = { name = entry[1], classID = entry[2], subclassID = entry[3] }
        wow.recipeItem[id] = itemID
      end
      ids[i] = id
    end
    local out = {}
    for _, entry in ipairs(ns.UI.Layout(ids, { search = "" }, {})) do
      if entry.header then out[#out + 1] = entry.text end
    end
    return table.concat(out, ",")
  end

  -- Alchemy, blacksmithing, jewelcrafting and tailoring make items, so the item's subclass
  -- is the client's own word for the section.
  eq(book({ { "Elixir of Mighty Strength", 0, 2 }, { "Potion of Speed", 0, 1 },
            { "Flask of the Frost Wyrm", 0, 3 } }),
    "Elixir,Potion,Flask", "alchemy")
  eq(book({ { "Saronite Plate Belt", 4, 4 }, { "Titansteel Destroyer", 2, 4 } }),
    "Plate,Swords", "blacksmithing")
  eq(book({ { "Bold Scarlet Ruby", 3, 3 }, { "Solid Sky Sapphire", 3, 2 } }),
    "Red,Blue", "jewelcrafting")
  eq(book({ { "Frostweave Robe", 4, 1 }, { "Frostweave Bag", 1, 0 } }),
    "Cloth,Container", "tailoring")

  -- Enchanting makes no item, so the slot in the recipe's own name is the section.
  eq(book({ { "Enchant Chest - Stats" }, { "Enchant Bracer - Assault" } }),
    "Enchant Chest,Enchant Bracer", "enchanting")

  -- Cooking's recipes all make one subclass, so the client's data gives one section.
  eq(book({ { "Spice Bread", 0, 5 }, { "Smoked Bear Meat", 0, 5 } }),
    "Food & Drink", "cooking")
end)

test("item: reagents come from the recipe id when the client can answer", function()
  ready()
  wow.installClientData()
  _G.C_TradeSkillUI.GetRecipeReagents = function(recipeID)
    if recipeID ~= 42 then return nil end
    return { { reagentID = 100, quantity = 2 }, { reagentID = 200, count = 3 } }
  end
  local list = ns.Item.Reagents(42)
  eq(#list, 2, "two reagents")
  eq(list[1].itemID, 100, "first id")
  eq(list[1].count, 2, "first count")
  eq(list[2].count, 3, "second count")
end)

test("item: reagents fall back to the open profession window", function()
  ready()
  wow.installClientData()
  _G.GetNumTradeSkills = function() return 2 end
  _G.GetTradeSkillInfo = function(i)
    if i == 1 then return "Enchanting", "header" end
    return "Enchant Chest - Stats", "optimal"
  end
  _G.GetTradeSkillRecipeLink = function(i)
    if i == 2 then return "|Henchant:77|h[Enchant Chest - Stats]|h" end
  end
  _G.GetTradeSkillNumReagents = function() return 1 end
  _G.GetTradeSkillReagentInfo = function() return "Soul Dust", "icon", 2, 5 end
  _G.GetTradeSkillReagentItemLink = function()
    return "|cff1eff00|Hitem:1000:0:0:0:0:0:0:0|h[Soul Dust]|h|r"
  end
  local list = ns.Item.Reagents(77)
  eq(#list, 1, "one reagent")
  eq(list[1].itemID, 1000, "id read out of the item link")
  eq(list[1].count, 2, "required")
  eq(list[1].have, 5, "what the player has")
end)

test("item: a craft's cost uses the auction price when one is offered", function()
  ready()
  wow.installClientData()
  _G.C_TradeSkillUI.GetRecipeReagents = function()
    return { { reagentID = 100, quantity = 2 }, { reagentID = 200, quantity = 1 } }
  end
  wow.items[100] = { name = "Soul Dust", sellPrice = 500 }
  wow.items[200] = { name = "Rune Thread", sellPrice = 100 }
  local cost, market = ns.Item.Cost(43)
  eq(cost, 1100, "vendor price: 2x500 + 1x100")
  eq(market, false, "no auction addon answered")

  _G.GetSellValue = function(itemID) return itemID == 100 and 1000 or 0 end
  local cost2, market2 = ns.Item.Cost(43)
  eq(cost2, 2100, "auction price for the first reagent, vendor for the second")
  eq(market2, true, "some price came from the auction house")
end)

test("ui: hovering a row shows the recipe, its reagents and the cost", function()
  ready()
  wow.installClientData()
  wow.recipes[44] = { name = "Enchant Chest - Stats", icon = "icon", quality = 2 }
  _G.C_TradeSkillUI.GetRecipeReagents = function() return { { reagentID = 100, quantity = 2 } } end
  wow.items[100] = { name = "Soul Dust", sellPrice = 500 }
  local tip = _G.GameTooltip
  tip.lines = {}
  ns.UI.RecipeTip(nil, 44)
  local text = table.concat(tip.lines, "\n")
  check(text:find("Enchant Chest") ~= nil, "the recipe's own name")
  check(text:find("Reagents") ~= nil, "the reagent heading")
  check(text:find("0/2 Soul Dust", 1, true) ~= nil, "the reagent line")
  check(text:find("10s 0c") ~= nil, "the cost of one craft")
  check(text:find("Click to put it in chat") ~= nil, "the hint")
end)

test("ui: clicking a row puts the recipe in chat", function()
  ready()
  wow.installClientData()
  wow.items[555] = { name = "Bold Scarlet Ruby",
    link = "|cffffffff|Hitem:555|h[Bold Scarlet Ruby]|h|r" }
  wow.recipeItem[42] = 555
  ns.UI.ChatRecipe(42)
  local messages = _G.DEFAULT_CHAT_FRAME.messages
  local last = messages[#messages]
  check(last and last:find("item:555") ~= nil,
    "the item link went to chat: " .. tostring(last))
end)

test("entry: the profession window gets its own button", function()
  ready()
  _G.TradeSkillFrame = wow.Frame("TradeSkillFrame")
  wow.fire("TRADE_SKILL_SHOW")
  local button = wow.frames["LinkProfTradeButton"]
  check(button ~= nil, "button exists")
  ns.Store.MarkMine(OWN, "Tester")
  ns.Store.Put(OWN, 171, { rank = 300, max = 300, ids = { 2259 }, src = "scan" })
  _G.GetTradeSkillLine = function() return "Alchemy", 300, 300 end
  button.scripts.OnClick(button)
  local state, info = ns.UI.State()
  eq(state, "book", "shows this character's book")
  eq(info.skill, 171, "the open profession")
  _G.GetTradeSkillLine = function() return "" end
  _G.TradeSkillFrame = nil
end)

test("scan: the window's descriptions, tools and reagents are stored", function()
  ready()
  wow.installClientData()
  _G.GetTradeSkillLine = function() return "Enchanting", 300, 300 end
  _G.GetNumTradeSkills = function() return 2 end
  _G.GetTradeSkillInfo = function(i)
    if i == 1 then return "Enchant Chest", "header" end
    return "Enchant Chest - Stats", "optimal"
  end
  _G.GetTradeSkillRecipeLink = function(i)
    if i == 2 then return "|Henchant:77|h[Enchant Chest - Stats]|h" end
  end
  _G.GetTradeSkillDescription = function()
    return "Permanently enchant chest armor to increase all stats."
  end
  _G.GetTradeSkillNumTools = function() return 1 end
  _G.GetTradeSkillTools = function() return "Runed Truesilver Rod", nil end
  _G.GetTradeSkillNumReagents = function() return 1 end
  _G.GetTradeSkillReagentInfo = function() return "Soul Dust", "icon", 2, 5 end
  _G.GetTradeSkillReagentItemLink = function()
    return "|cff1eff00|Hitem:1000:0:0:0:0:0:0:0|h[Soul Dust]|h|r"
  end

  check(ns.Scan.Window(), "the window was stored")
  local book = ns.Store.Get(ns.PlayerGUID(), 333)
  check(book and book.meta and book.meta[77] ~= nil, "the recipe's details were stored")
  eq(book.meta[77].d, "Permanently enchant chest armor to increase all stats.",
    "the description")
  eq(book.meta[77].t[1], "Runed Truesilver Rod", "the tool")
  eq(book.meta[77].r[1][1], 1000, "the reagent's id")
  eq(book.meta[77].r[1][2], 2, "the reagent's count")
end)

test("item: details prefer what the scan recorded", function()
  ready()
  wow.installClientData()
  wow.items[1000] = { name = "Soul Dust" }
  local details = ns.Item.Details(77, {
    [77] = { d = "grant +10 Agility.", t = { "Runed Truesilver Rod" }, r = { { 1000, 2 } } },
  })
  eq(details.desc, "grant +10 Agility.", "the recorded description")
  eq(details.tools[1], "Runed Truesilver Rod", "the recorded tool")
  eq(details.reagents[1].itemID, 1000, "the recorded reagent")
  eq(details.reagents[1].name, "Soul Dust", "the reagent's name, looked up by id")
  eq(details.reagents[1].count, 2, "the reagent's count")
end)

test("item: a food's tooltip names its section", function()
  eq(ns.Item.StatSection("Use: Increases your Agility by 10 for 15 min."), "Agility Food",
    "agility")
  eq(ns.Item.StatSection("Increases Attack Power by 40."), "Attack Power Food",
    "the longer word wins")
  eq(ns.Item.StatSection("Restores 100 health."), "Health Food", "health")
  eq(ns.Item.StatSection(""), nil, "nothing to read")
end)

test("item: a recipe recorded by one book answers for another", function()
  ready()
  wow.installClientData()
  wow.items[1000] = { name = "Soul Dust" }
  -- A book captured from a chat link carries ids only, so the shared cache is all a tooltip
  -- on it can show. Any character's scan teaches it.
  ns.Item.Learn({ [77] = { d = "grant +10 Agility.", r = { { 1000, 2 } } } })
  local details = ns.Item.Details(77, {})
  eq(details.desc, "grant +10 Agility.", "the description from the shared cache")
  eq(details.reagents[1].name, "Soul Dust", "and the reagent")
  eq(details.reagents[1].count, 2, "with its count")
  -- The newest record wins, so a rescan does not serve a stale description forever.
  ns.Item.Learn({ [77] = { d = "grant +20 Agility." } })
  eq(ns.Item.Cached(77).d, "grant +20 Agility.", "re-learned")
end)

test("ui: the client's own category is the section header", function()
  ready()
  wow.installClientData()
  wow.recipes[55] = { name = "Spice Bread", categoryID = 7 }
  wow.categories[7] = "Agility Food"
  -- Cooking has no slot and no subclass to split on; the client knows the food's stat.
  eq(ns.UI.CategoryKey(55), "Agility Food", "the client's word")
end)

test("item: the client's schematic expands a recipe no window has opened", function()
  ready()
  wow.installClientData()
  wow.items[1000] = { name = "Soul Dust" }
  wow.schematics[77] = {
    outputItemID = 2000,
    quantityMin = 1,
    reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 1000 } } } },
  }
  -- A book captured from a chat link has ids only, and this is what makes its tooltip work:
  -- the schematic answers by recipe id with the client's own reagent shape.
  local details = ns.Item.Details(77, {})
  eq(#details.reagents, 1, "one reagent from the schematic")
  eq(details.reagents[1].itemID, 1000, "its item")
  eq(details.reagents[1].count, 2, "its count")
  eq(details.reagents[1].name, "Soul Dust", "its name")
end)

test("ui: the client's category is the section a recipe lands in", function()
  ready()
  wow.installClientData()
  wow.recipes[900] = { name = "Grilled Squid", icon = "icon", quality = 1, categoryID = 7 }
  wow.categories[7] = "Agility Food"
  -- Cooking's sections are the window's own headers: no item, no subclass and no recipe name
  -- carries "Agility Food", so the client's category is the only place that word exists.
  eq(ns.UI.CategoryKey(900), "Agility Food", "the window's own header")
end)

test("ui: the window's header beats the client's coarser category", function()
  ready()
  wow.installClientData()
  wow.recipes[904] = { name = "Spider Sausage", icon = "icon", quality = 1, categoryID = 7 }
  wow.categories[7] = "Food & Drink"
  -- The client's category by id is coarse; the header the window printed is what players
  -- see, and it is what the scan recorded.
  ns.Item.Learn({ [904] = { g = "Agility Food" } })
  eq(ns.UI.CategoryKey(904), "Agility Food", "the header the window printed")
end)

test("item: food gets no role, no slot and no armor", function()
  ready()
  wow.installClientData()
  wow.recipeItem[77] = 1000
  wow.items[1000] = {
    name = "Grilled Squid", type = "Consumable", sub = "Food & Drink",
    classID = 0, subclassID = 5,
  }
  wow.tooltip["item:1000:0:0:0:0:0:0:0"] = { "Use: Increases your Agility by 10 for 15 min." }
  local item = ns.Item.For(77)
  -- "Agility" in a food's tooltip used to tag it melee, which put a Role filter on Cooking
  -- and a Slot filter on anything whose name happened to contain a slot word.
  eq(next(item.roles or {}), nil, "no roles for food")
  eq(item.loc, nil, "no equip slot")
  eq(item.armor, nil, "no armor class")
  eq(item.section, "Agility Food", "but it does name a section")
end)

test("ui: the column groups characters by guild, friends and others", function()
  ready()
  wow.installClientData()
  wow.guild = { "Guildmate" }
  wow.friends = { "Friendmate" }
  local main, guildmate = "Player-1-AA01", "Player-1-AA02"
  local friend, stranger = "Player-1-AA03", "Player-1-AA04"
  ns.Store.Remember(main, "Mainchar", "Realm")
  ns.Store.MarkMine(main, "Mainchar")
  ns.Store.Put(main, 171, { ids = { 1 } })
  ns.Store.Remember(guildmate, "Guildmate", "Realm")
  ns.Store.Put(guildmate, 164, { ids = { 2 } })
  ns.Store.Remember(friend, "Friendmate", "Realm")
  ns.Store.Put(friend, 185, { ids = { 3 } })
  ns.Store.Remember(stranger, "Stranger", "Realm")
  ns.Store.Put(stranger, 197, { ids = { 4 } })

  local rows = ns.UI.SidebarRows()
  local texts = {}
  for _, row in ipairs(rows) do texts[#texts + 1] = row.text end
  local joined = table.concat(texts, "|")
  eq(texts[1], "MY CHARACTERS", "ours first")
  eq(texts[2], "Mainchar", "our character")
  eq(texts[3], "Alchemy (1)", "and its book, with its recipe count")
  check(joined:find("GUILD", 1, true) ~= nil, "a guild section")
  check(joined:find("FRIENDS", 1, true) ~= nil, "a friends section")
  check(joined:find("OTHERS", 1, true) ~= nil, "an others section")

  -- Collapsing is remembered: the section stays, its characters go.
  ns.DB.sidebar = { ["section:mine"] = true }
  rows = ns.UI.SidebarRows()
  eq(rows[1].text, "MY CHARACTERS", "the section stays")
  eq(rows[1].collapsed, true, "and reads as shut")
  eq(rows[2].text, "GUILD", "its characters are gone")
end)

test("ui: the search finds who has a recipe", function()
  ready()
  wow.installClientData()
  wow.recipes[77] = { name = "Enchant Chest - Stats", icon = "icon", quality = 1 }
  ns.Store.Remember("Player-1-BB01", "Mainchar", "Realm")
  ns.Store.Put("Player-1-BB01", 333, { ids = { 77 } })
  ns.Store.Remember("Player-1-BB02", "Guildmate", "Realm")
  ns.Store.Put("Player-1-BB02", 333, { ids = { 77 } })
  -- One search over every book: the point is to find who to whisper, not to browse.
  local rows = ns.UI.SearchRows("stats")
  eq(#rows, 2, "both owners")
  eq(rows[1].recipeID, 77, "the recipe")
  check(rows[1].who:find("Enchanting", 1, true) ~= nil, "and the profession")
  eq(#ns.UI.SearchRows("nothing here"), 0, "no match, no rows")
end)

test("ui: Reset sits on the last filter's row, not alone", function()
  ready()
  wow.installClientData()
  -- An Enchanting book: the policy hides armor and slot, which used to leave Reset stranded.
  wow.recipes[9001] = { name = "Enchant Chest - Stats", icon = "icon", quality = 1, categoryID = 1 }
  wow.recipes[9002] = { name = "Enchant Bracer - Stats", icon = "icon", quality = 1, categoryID = 2 }
  wow.categories[1] = "Enchant Chest"
  wow.categories[2] = "Enchant Bracer"
  ns.UI.Show({ guid = OTHER, skill = 333, name = "Maren" },
    { skill = 333, ids = { 9001, 9002 }, name = "Maren" })
  local controls = ns.UI.Controls()
  check(controls.reset ~= nil, "a reset button")
  local reset = controls.reset.points[1]
  local category = controls.category.points[1]
  eq(reset[3], category[3], "same row as the last visible filter")
  check(reset[2] > category[2], "and to its right")
end)

test("ui: clearing the column's search clears the panel's too", function()
  ready()
  wow.installClientData()
  wow.recipes[77] = { name = "Enchant Weapon - Crusader", icon = "icon", quality = 1 }
  ns.Store.Remember("Player-1-DD01", "Mainchar", "Realm")
  ns.Store.Put("Player-1-DD01", 333, { ids = { 77 } })
  ns.UI.ShowBrowser()

  local controls = ns.UI.Controls()
  local side = wow.frames.LinkProfSideSearch
  check(side ~= nil, "the column has a search box")
  side:SetText("cru")
  side:GetScript("OnTextChanged")(side)
  local row = wow.frames.LinkProfSideRow1
  check(row ~= nil, "the result row is drawn")
  row:GetScript("OnClick")()
  check(controls.search:GetText():lower():find("crusader", 1, true) ~= nil,
    "clicking a result put the term in the panel's box")

  -- Deleting the term in the column has to delete it in the panel: it is the same search.
  side:SetText("")
  side:GetScript("OnTextChanged")(side)
  eq(controls.search:GetText(), "", "clearing the column cleared the panel")
end)

test("ui: right-clicking a search result whispers the player it belongs to", function()
  ready()
  wow.installClientData()
  wow.recipes[77] = { name = "Enchant Weapon - Crusader", icon = "icon", quality = 1 }
  ns.Store.Remember("Player-1-DD01", "Emurya Winterchaser", "Realm")
  ns.Store.Put("Player-1-DD01", 333, { ids = { 77 } })
  ns.UI.ShowBrowser()
  local side = wow.frames.LinkProfSideSearch
  side:SetText("cru")
  side:GetScript("OnTextChanged")(side)
  local row = wow.frames.LinkProfSideRow1
  check(row ~= nil, "the result row is drawn")
  row:GetScript("OnClick")(row, "RightButton")
  eq(wow.told, "Emurya Winterchaser", "the whisper went to the owner, full name")
end)

test("ui: right-clicking the owner's name at the top whispers them", function()
  ready()
  wow.installClientData()
  ns.Store.Remember("Player-1-DD01", "Emurya Winterchaser", "Realm")
  ns.Store.Put("Player-1-DD01", 333, { ids = { 1 } })
  ns.UI.Show({ name = "Emurya Winterchaser", skill = 333, guid = "Player-1-DD01" },
    ns.Store.Get("Player-1-DD01", 333))
  local button = wow.frames.LinkProfOwnerButton
  check(button ~= nil, "the owner name has a button")
  button:GetScript("OnClick")(button, "RightButton")
  eq(wow.told, "Emurya Winterchaser", "the whisper went to the character named there")
end)

test("ui: a sidebar row keeps one anchor when the list changes shape", function()
  ready()
  wow.installClientData()
  ns.Store.Remember("Player-1-CC01", "Mainchar", "Realm")
  ns.Store.Put("Player-1-CC01", 171, { ids = { 1 } })
  ns.UI.ShowBrowser()
  local first = wow.frames.LinkProfSideRow1
  local second = wow.frames.LinkProfSideRow2
  check(first ~= nil and second ~= nil, "rows exist")
  eq(#first.points, 1, "one anchor on the section row")
  eq(#second.points, 1, "one anchor on the character row")

  -- Collapsing replaces row 2 with the next section: a pooled row that kept its old anchor
  -- as well as its new one would sit at the average of the two, which is the drift.
  ns.DB.sidebar = { ["section:mine"] = true }
  ns.UI.Refresh()
  eq(#second.points, 1, "still one anchor after the list changed shape")
end)

test("ui: escape closes the window, like every other panel", function()
  ready()
  ns.UI.ShowBrowser()
  local found = false
  for _, name in ipairs(_G.UISpecialFrames) do
    if name == "LinkProfFrame" then found = true end
  end
  check(found, "the window is in UISpecialFrames")
  -- The client hides each frame it names, so the window's OnHide is the cleanup path.
  local win = wow.frames["LinkProfFrame"]
  check(win ~= nil and type(win:GetScript("OnHide")) == "function", "hiding it cleans up")
end)

test("ui: a click outside closes the menu and takes its catcher with it", function()
  ready()
  wow.installClientData()
  local anchor = _G.CreateFrame("Frame", "LinkProfTestAnchor", UIParent)
  local picked
  ns.UI.ShowMenu(anchor, { { text = "All roles", value = 1 }, { text = "Tank", value = 2 } },
    function(value) picked = value end, function() return 1 end)
  local menu = wow.frames.LinkProfMenu
  local catcher = wow.frames.LinkProfMenuCatcher
  check(menu ~= nil and catcher ~= nil, "the menu and its catcher exist")
  check(menu:IsShown() and catcher:IsShown(), "both are up")
  -- A click anywhere else closes the menu, and the menu's OnHide is what puts the catcher
  -- down: the two cannot disagree and leave the screen swallowing every click.
  catcher:GetScript("OnMouseDown")(catcher)
  check(not menu:IsShown(), "the menu closed")
  check(not catcher:IsShown(), "and the catcher went with it")
  eq(picked, nil, "nothing was picked")
  -- The chosen entry is the one whose radio shows as on.
  local row = wow.frames.LinkProfMenuButton1
  check(row ~= nil, "a row was built")
  eq(row.check.texCoord[1], 0.25, "the chosen row's radio is filled")
  ns.UI.CloseMenu()
  check(not catcher:IsShown(), "closing the menu puts the catcher down")
end)

test("ui: cooking hides the filters that mean nothing for food", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Grilled Squid", class = "Consumable", sub = "Food & Drink" }
  wow.tooltip["item:11:0:0:0:0:0:0:0"] = { "Use: Increases your Agility by 10 for 15 min." }
  ns.UI.Show({ guid = OTHER, skill = 185, name = "Maren" },
    { skill = 185, ids = { 1 }, name = "Maren" })
  -- D.FILTERS, read off the client's own addons: food has no armor class and no equip slot,
  -- so those two are not offered at all.
  eq(wow.frames.LinkProfArmor:IsShown(), false, "no armor filter")
  eq(wow.frames.LinkProfSlot:IsShown(), false, "no slot filter")
end)

test("ui: cooking's sections do not leak into another profession's filter", function()
  ready()
  wow.installClientData()
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Grilled Squid", class = "Consumable", sub = "Food & Drink" }
  wow.tooltip["item:11:0:0:0:0:0:0:0"] = { "Use: Increases your Agility by 10 for 15 min." }
  ns.UI.Show({ guid = OTHER, skill = 185, name = "Maren" },
    { skill = 185, ids = { 1 }, name = "Maren" })
  -- The same session then opens an Enchanting book: the filter is built from the book that
  -- is on screen, not from the skill line the previous one was laid out under.
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "Enchanted Lute", class = "Armor", sub = "Plate" }
  ns.UI.Show({ guid = OTHER, skill = 333, name = "Maren" },
    { skill = 333, ids = { 2 }, name = "Maren" })
  local options = ns.UI.Options({ 2 })
  for _, key in ipairs(options.categories) do
    check(not key:find("Food", 1, true), "no cooking section in the enchanting filter: " .. key)
  end
end)

test("ui: an enchanting oil is not a food, even after a cooking book was opened", function()
  ready()
  wow.installClientData()
  -- Cooking first: the book whose skill line used to stay behind for the next one.
  wow.recipeItem[1] = 11
  wow.items[11] = { name = "Grilled Squid", class = "Consumable", sub = "Food & Drink" }
  wow.tooltip["item:11:0:0:0:0:0:0:0"] = { "Use: Increases your Agility by 10 for 15 min." }
  ns.UI.Show({ guid = OTHER, skill = 185, name = "Maren" },
    { skill = 185, ids = { 1 }, name = "Maren" })
  eq(ns.UI.Layout({ 1 }, {}, {})[1].text, "Agility Food", "cooking still gets its section")
  -- Then Enchanting with oils: consumables the client files under Food & Drink, whose
  -- tooltips say "mana" and "spell power".
  wow.recipeItem[2] = 22
  wow.items[22] = { name = "Minor Mana Oil", class = "Consumable", sub = "Food & Drink" }
  wow.tooltip["item:22:0:0:0:0:0:0:0"] = { "Use: Restores 12 mana per 5 sec for 30 min." }
  wow.recipes[2] = { name = "Minor Mana Oil", icon = "icon" }
  ns.UI.Show({ guid = OTHER, skill = 333, name = "Maren" },
    { skill = 333, ids = { 2 }, name = "Maren" })
  local layout = ns.UI.Layout({ 2 }, {}, {})
  local header = layout[1] and layout[1].text or ""
  check(not header:find("Food", 1, true), "no food section on Enchanting: " .. header)
  for _, key in ipairs(ns.UI.Options({ 2 }).categories) do
    check(not key:find("Food", 1, true), "no food in the enchanting filter: " .. key)
  end
end)

test("ui: a book with no armor or slot hides those filters", function()
  ready()
  wow.installClientData()
  wow.recipes[903] = { name = "Basic Campfire", icon = "icon", quality = 1 }
  -- Cooking's items are food: no armor class, no equip slot, no role. Offering those three
  -- dropdowns there is offering nothing, so the book's own data decides.
  local options = ns.UI.Options({ 903 })
  eq(#options.armor, 0, "no armor classes")
  eq(#options.slot, 0, "no slots")
  eq(options.roles or 0, 0, "no roles")
end)

test("ui: a food's description names its section", function()
  ready()
  wow.installClientData()
  wow.recipes[902] = { name = "Grilled Squid", icon = "icon", quality = 1 }
  -- A book captured from a chat link has ids only, but once any character has scanned the
  -- recipe its description is in the shared cache, and that is where the stat word lives.
  ns.Item.Learn({ [902] = { d = "Use: Increases your Agility by 10 for 15 min." } })
  eq(ns.UI.CategoryKey(902), "Agility Food", "read out of the description")
end)

test("ui: a scanned book keeps the header the window printed", function()
  ready()
  wow.installClientData()
  wow.recipes[901] = { name = "Smoked Bear Meat", icon = "icon", quality = 1 }
  -- The client answers by id only while a window is open, so the header is captured at scan
  -- time and kept with the recipe; this is what a stored book's sections come from.
  ns.Item.Learn({ [901] = { g = "Strength Food" } })
  eq(ns.UI.CategoryKey(901), "Strength Food", "the recorded header")
end)

test("item: a stored reagent list is what the cost is computed from", function()
  ready()
  wow.installClientData()
  wow.items[1000] = { name = "Soul Dust", sellPrice = 500 }
  local details = ns.Item.Details(77, { [77] = { r = { { 1000, 3 } } } })
  local cost = ns.Item.Cost(77, details.reagents)
  eq(cost, 1500, "three at 5s each")
end)

test("item: the client's description is what an enchant's tooltip shows", function()
  ready()
  wow.installClientData()
  wow.descriptions[77] = "Permanently enchants boots to increase Stamina by 7."
  eq(ns.Item.Description(77), "Permanently enchants boots to increase Stamina by 7.",
    "answered by recipe id")

  -- No stored meta at all: a book captured from a chat link still gets the description,
  -- because the client answers by id.
  wow.recipes[77] = { name = "Enchant Boots - Stamina", icon = "icon", quality = 1 }
  ns.Store.Put(OTHER, 333, { ids = { 77 } })
  ns.UI.Show({ name = "Maren", skill = 333, guid = OTHER }, ns.Store.Get(OTHER, 333))
  local tip = _G.GameTooltip
  tip.lines = {}
  ns.UI.RecipeTip(nil, 77)
  local text = table.concat(tip.lines, "\n")
  check(text:find("increase Stamina by 7", 1, true) ~= nil,
    "the enchant's own words: " .. text)
end)

test("ui: a cooking book captured from a link keeps its sections on a client that never knew it", function()
  ready()
  wow.installClientData()
  -- The receiving client: no window was ever scanned here, so there is no recorded header,
  -- and the client cannot resolve the output item of a recipe it has never known.
  _G.C_TradeSkillUI.GetRecipeOutputItemData = nil
  _G.C_TradeSkillUI.GetRecipeSchematic = nil
  _G.C_TradeSkillUI.GetCategoryInfo = nil
  wow.spellInfo[9001] = {
    { leftText = "Agility Food" },
    { leftText = "Use: Increases your Agility by 10 for 15 min." },
  }
  ns.Store.Put(OTHER, 185, { name = "Maren", ids = { 9001 } })
  ns.UI.Show({ guid = OTHER, skill = 185, name = "Maren" }, ns.Store.Get(OTHER, 185))
  local layout = ns.UI.Layout({ 9001 }, {}, {})
  eq(layout[1].text, "Agility Food", "the section came from the recipe's own tooltip")
end)

test("ui: search reaches the description, not just the name", function()
  ready()
  wow.installClientData()
  wow.recipes[9002] = { name = "Grilled Squid", icon = "icon" }
  wow.spellInfo[9002] = {
    { leftText = "Grilled Squid" },
    { leftText = "Use: Increases your Strength by 10 for 15 min." },
  }
  ns.Store.Put(OTHER, 185, { name = "Maren", ids = { 9002 } })
  ns.UI.Show({ guid = OTHER, skill = 185, name = "Maren" }, ns.Store.Get(OTHER, 185))
  -- "stren" is nowhere in the food's name: it is only in what the food does.
  check(ns.UI.Matches(9002, { search = "stren" }), "a partial word from the description matches")
  eq(#ns.UI.Layout({ 9002 }, { search = "stren" }, {}), 2, "the section and its row survived")
end)

test("ui: every profession's items show their own description", function()
  -- The check the report asked for: not one profession, all twelve, each with the client
  -- answering for the item its recipe makes.
  local skills = { 171, 164, 185, 333, 202, 129, 356, 182, 165, 186, 393, 197 }
  for _, skill in ipairs(skills) do
    ready()
    wow.installClientData()
    local recipeID, itemID = 5000 + skill, 9000 + skill
    local word = "what it does for " .. tostring(ns.Data.SkillName(skill))
    wow.recipes[recipeID] = { name = "Recipe " .. skill, icon = "icon", quality = 1 }
    wow.schematics[recipeID] = { outputItemID = itemID }
    wow.items[itemID] = { name = "Item " .. skill, sellPrice = 100 }
    wow.tooltipInfo[itemID] = { { leftText = "Item " .. skill }, { leftText = word } }
    ns.Store.Put(OTHER, skill, { ids = { recipeID } })
    ns.UI.Show({ name = "Maren", skill = skill, guid = OTHER }, ns.Store.Get(OTHER, skill))
    local tip = _G.GameTooltip
    tip.lines = {}
    ns.UI.RecipeTip(nil, recipeID)
    local text = table.concat(tip.lines, "\n")
    check(text:find(word, 1, true) ~= nil,
      "skill " .. skill .. " (" .. tostring(ns.Data.SkillName(skill)) .. "): " .. text)
  end
end)

test("ui: right-clicking a book puts a profession link in chat", function()
  ready()
  wow.installClientData()
  ns.Store.Remember("Player-1-EE01", "Mainchar", "Realm")
  ns.Store.Put("Player-1-EE01", 171, { ids = { 1 } })
  ns.UI.ShowBrowser()
  local row
  for i = 1, 8 do
    local widget = wow.frames["LinkProfSideRow" .. i]
    if widget and widget.font and widget.font:GetText() == "Alchemy (1)" then row = widget end
  end
  check(row ~= nil, "the alchemy row")
  _G.ChatFrame_OpenChat = function(text) wow.opened = text end
  row:GetScript("OnClick")(row, "RightButton")
  check(wow.opened ~= nil, "the chat box opened")
  check(wow.opened:find("trade:", 1, true) ~= nil, "with a trade link")
  check(wow.opened:find("[Alchemy]", 1, true) ~= nil, "and the profession's name")
end)

test("store: forgetting a player removes them and their books", function()
  ready()
  ns.Store.Remember(OTHER, "Maren", "Realm")
  ns.Store.Put(OTHER, 171, { ids = { 1 } })
  check(ns.Store.Get(OTHER, 171) ~= nil, "the book is there")
  check(ns.Store.Remove(OTHER), "removing says it did")
  eq(ns.Store.Get(OTHER, 171), nil, "the book is gone")
  eq(ns.Store.Player(OTHER), nil, "the player is gone")
  check(not ns.Store.Remove(OTHER), "removing again is a no-op")
end)

test("ui: a character can be deleted from the list", function()
  ready()
  wow.installClientData()
  ns.Store.Remember(OTHER, "Maren", "Realm")
  ns.Store.Put(OTHER, 171, { ids = { 1 } })
  ns.UI.ShowBrowser()
  local head
  for i = 1, 8 do
    local widget = wow.frames["LinkProfSideRow" .. i]
    if widget and widget.font and widget.font:GetText() == "Maren" then head = widget end
  end
  check(head ~= nil and head.del ~= nil, "the character row has a delete button")
  head.del:GetScript("OnClick")()
  local menu = wow.frames.LinkProfMenu
  check(menu:IsShown(), "a confirmation menu is up")
  local first = wow.frames.LinkProfMenuButton1
  check(first ~= nil and first.label:GetText():find("Delete Maren", 1, true) ~= nil,
    "it names the character")
  first:GetScript("OnClick")()
  eq(ns.Store.Player(OTHER), nil, "the character is gone from the store")
end)

test("core: a character's name is a first name and a surname", function()
  ready()
  local saved = _G.UnitName
  _G.UnitName = function() return "Maren", "TestRealm" end
  eq(ns.PlayerName(), "Maren TestRealm", "both halves joined")
  -- A name that already carries the surname is not joined twice.
  _G.UnitName = function() return "Maren TestRealm" end
  eq(ns.PlayerName(), "Maren TestRealm", "already whole")
  _G.UnitName = saved
end)

test("ui: a blank line separates the description from the reagents", function()
  ready()
  wow.installClientData()
  ns.Store.MarkMine(OWN, "Tester")
  wow.recipes[44] = { name = "Enchant Chest - Stats", icon = "icon", quality = 2 }
  wow.items[100] = { name = "Soul Dust", sellPrice = 500 }
  ns.Store.Put(OWN, 333, {
    rank = 300, max = 300, ids = { 44 }, src = "scan",
    meta = {
      [44] = {
        d = "Permanently enchant chest armor to increase all stats.",
        r = { { 100, 2 } },
      },
    },
  })
  ns.UI.Show({ name = "Tester", skill = 333, guid = OWN }, ns.Store.Get(OWN, 333))
  local tip = _G.GameTooltip
  tip.lines = {}
  ns.UI.RecipeTip(nil, 44)
  local desc, header, gap
  for i, line in ipairs(tip.lines) do
    local text = tostring(line)
    if text:find("increase all stats", 1, true) then desc = i end
    if text:find("Reagents:", 1, true) then header = i end
    if text == " " then gap = i end
  end
  check(desc ~= nil, "the description line")
  check(header ~= nil, "the reagents header")
  check(gap ~= nil and gap > desc and gap < header, "a blank line between them")
end)

test("ui: an uncached item still shows its own description", function()
  ready()
  wow.tooltip[4242] = { "Healing Potion", "Use: Restores 800 health." }
  _G.GameTooltip.lines = {}
  ns.UI.ItemLines(_G.GameTooltip, 4242)
  local joined = table.concat(_G.GameTooltip.lines, "\n")
  check(joined:find("Restores 800 health", 1, true) ~= nil, "the item's description")
  check(joined:find("Healing Potion", 1, true) == nil, "the name line is skipped")
end)

test("ui: right-clicking a character starts a whisper", function()
  ready()
  wow.installClientData()
  ns.Store.Remember("Player-1-FF01", "Mainchar", "Realm")
  ns.Store.Put("Player-1-FF01", 171, { ids = { 1 } })
  ns.UI.ShowBrowser()
  local row
  for i = 1, 8 do
    local widget = wow.frames["LinkProfSideRow" .. i]
    if widget and widget.font and widget.font:GetText() == "Mainchar" then row = widget end
  end
  check(row ~= nil, "the character row")
  row:GetScript("OnClick")(row, "RightButton")
  eq(wow.told, "Mainchar", "the whisper went to that character")
end)

test("sync: a book that arrives in chat remembers who sent it", function()
  ready()
  ns.Store.Remember(OTHER, "Maren")
  ns.Sync.OnMessage("LINKPROF", "B " .. OTHER .. " 171 300 300 1/1 1,2,3", "GUILD", "Maren")
  eq(ns.Store.DisplayName(OTHER), "Maren", "the sender is the owner")
end)

test("ui: the recipe tooltip reads like the profession window", function()
  ready()
  wow.installClientData()
  ns.Store.MarkMine(OWN, "Tester")
  wow.recipes[44] = { name = "Enchant Chest - Stats", icon = "icon", quality = 2 }
  wow.items[100] = { name = "Soul Dust", sellPrice = 500 }
  ns.Store.Put(OWN, 333, {
    rank = 300, max = 300, ids = { 44 }, src = "scan",
    meta = {
      [44] = {
        d = "Permanently enchant chest armor to increase all stats.",
        t = { "Runed Truesilver Rod" },
        r = { { 100, 2 } },
      },
    },
  })
  ns.UI.Show({ name = "Tester", skill = 333, guid = OWN }, ns.Store.Get(OWN, 333))

  local tip = _G.GameTooltip
  tip.lines = {}
  ns.UI.RecipeTip(nil, 44)
  local text = table.concat(tip.lines, "\n")
  check(text:find("Enchanting: Enchant Chest - Stats", 1, true) ~= nil,
    "the window's own title: " .. text)
  check(text:find("Requires: Runed Truesilver Rod", 1, true) ~= nil, "the tools line")
  check(text:find("Reagents:") ~= nil, "the reagent heading")
  check(text:find("0/2 Soul Dust", 1, true) ~= nil, "the reagent line")
  check(text:find("increase all stats") ~= nil, "the recipe's description")
  check(text:find("10s 0c") ~= nil, "the cost of one craft")
end)

io.write(("\n%d passed, %d failed\n"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
