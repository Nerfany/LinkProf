-- What we know about other players: per GUID, per skill line, a recipe list.
--
--   LinkProfDB.players[guid] = {
--     name = "Maren", realm = "", seen = <epoch>,
--     books = {
--       [171] = { rank = 300, max = 300, ids = { 2259, ... }, ts = <epoch>, src = "scan" },
--     },
--   }
--
-- A book with no ids is still useful: it says the player has that profession and at what
-- rank, which is what the "who can make this" search needs to offer a name before the
-- recipe list has arrived.

local _, ns = ...

local Store = {}
ns.Store = Store

local function DB()
  return ns.DB or ns.InitDB()
end

local function Clean(value, maximum)
  local n = tonumber(value)
  if n and n > 0 and n == math.floor(n) and n <= maximum then return n end
  return nil
end

function Store.Player(guid)
  if not ns.Link.IsGUID(guid) then return nil end
  local player = DB().players[guid]
  -- A hand-edited or half-written save can leave a string where a record belongs.
  if type(player) ~= "table" then return nil end
  return player
end

function Store.PlayerOrNew(guid)
  local db = DB()
  local player = db.players[guid]
  if type(player) ~= "table" then
    player = { books = {} }
    db.players[guid] = player
  end
  player.books = player.books or {}
  return player
end

function Store.Remember(guid, name, realm)
  if not ns.Link.IsGUID(guid) then return end
  local player = Store.PlayerOrNew(guid)
  if type(name) == "string" and name ~= "" then player.name = name end
  if type(realm) == "string" then player.realm = realm end
  player.seen = ns.Now()
end

function Store.Name(guid)
  local player = Store.Player(guid)
  if player and player.name and player.name ~= "" then
    return player.realm and player.realm ~= "" and (player.name .. "-" .. player.realm) or player.name
  end
  -- The client may know the GUID even when we have never stored a name for it. Both spellings
  -- exist: the old global, and the namespaced one on clients that moved it.
  local info = rawget(_G, "GetPlayerInfoByGUID")
  if not info then
    local api = rawget(_G, "C_PlayerInfo")
    info = api and rawget(api, "GetPlayerInfoByGUID")
  end
  if info then
    local _, _, _, _, _, _, name, realm = ns.Try(info, guid)
    if name and name ~= "" then
      Store.Remember(guid, name, realm)
      return realm and realm ~= "" and (name .. "-" .. realm) or name
    end
  end
  return nil
end

-- Which characters are ours. The save file is account-wide, so every character that logs
-- in adds itself here and the browser can keep "my characters" apart from strangers.
function Store.MarkMine(guid, name)
  if not ns.Link.IsGUID(guid) then return end
  local db = DB()
  db.mine = type(db.mine) == "table" and db.mine or {}
  if type(name) == "string" and name ~= "" then db.mine[guid] = name end
  if db.mine[guid] == nil then db.mine[guid] = true end
end

function Store.IsMine(guid)
  local mine = DB().mine
  return type(mine) == "table" and mine[guid] ~= nil
end

-- The name to show for a GUID. The store's own record wins; then the account list, which
-- every character fills in at login; then whatever the client can still resolve. A GUID we
-- know nothing about is shortened rather than printed whole.
-- The character's name as players say it: no realm suffix and no "#guid" fallback. Used
-- wherever a name is shown or whispered to, so a link from a stranger reads as a name.
function Store.PlainName(guid)
  local player = Store.Player(guid)
  if player and type(player.name) == "string" and player.name ~= "" then return player.name end
  local name = Store.Name(guid)
  if type(name) == "string" and name ~= "" then
    return name:match("^([^%-]+)") or name
  end
  return nil
end

function Store.DisplayName(guid, player)
  player = player or Store.Player(guid)
  if player and type(player.name) == "string" and player.name ~= "" then
    return player.name
  end
  local mine = DB().mine
  if type(mine) == "table" and type(mine[guid]) == "string" and mine[guid] ~= "" then
    return mine[guid]
  end
  local name = Store.PlainName(guid)
  if name then return name end
  return "#" .. tostring(guid):sub(-6)
end

-- Forgetting someone: their books go with them. The account list is left alone - a
-- character of ours that logs in again puts itself back, and forgetting it from the list
-- should not make it stop being one of ours.
function Store.Remove(guid)
  if not ns.Link.IsGUID(guid) then return false end
  local db = DB()
  if type(db.players) ~= "table" or db.players[guid] == nil then return false end
  db.players[guid] = nil
  ns.Fire("LinkProf_StoreChanged", guid)
  return true
end

function Store.Get(guid, skill)
  local player = Store.Player(guid)
  return player and player.books and player.books[skill]
end

-- Merges one book. A recipe list replaces an older one; a bare rank/max record never
-- wipes a recipe list that is already there.
function Store.Put(guid, skill, book)
  if not (ns.Link.IsGUID(guid) and ns.Data.IsSkill(skill) and type(book) == "table") then
    return false
  end
  local player = Store.PlayerOrNew(guid)
  local old = player.books[skill]
  local record = old or {}

  local rank, max = Clean(book.rank, 1000), Clean(book.max, 1000)
  if rank then record.rank = rank end
  if max then record.max = max end

  if type(book.ids) == "table" then
    local ids, seen = {}, {}
    for i = 1, #book.ids do
      local id = Clean(book.ids[i], 2147483647)
      if id and not seen[id] then
        ids[#ids + 1] = id
        seen[id] = true
        if #ids >= ns.Data.MAX_RECIPES then break end
      end
    end
    -- An empty list is meaningful only when it comes from a real scan; a message that
    -- lost its body must not erase what we have.
    if #ids > 0 or book.empty == true then
      record.ids = ids
      record.ts = book.ts or ns.Now()
      record.src = book.src or "sync"
    end
  end

  -- What the tooltip shows: the description, the tools and the reagents, recorded while the
  -- window was open. Kept only for ids the book still has, so a shrinking book does not
  -- carry dead entries forever, and only replaced when this update actually carried some
  -- (a sync message from an older client must not erase them).
  if type(book.meta) == "table" and record.ids then
    local keep = {}
    for _, id in ipairs(record.ids) do keep[id] = true end
    local meta, n = {}, 0
    for id, entry in pairs(book.meta) do
      if keep[id] and type(entry) == "table" and n < ns.Data.MAX_RECIPES then
        local clean = {}
        if type(entry.d) == "string" and entry.d ~= "" then clean.d = entry.d:sub(1, 400) end
        if type(entry.t) == "table" then
          local tools = {}
          for i = 1, #entry.t do
            if type(entry.t[i]) == "string" and entry.t[i] ~= "" then
              tools[#tools + 1] = entry.t[i]:sub(1, 80)
            end
          end
          if #tools > 0 then clean.t = tools end
        end
        if type(entry.r) == "table" then
          local list = {}
          for i = 1, #entry.r do
            local reagent = entry.r[i]
            if type(reagent) == "table" then
              local itemID = Clean(reagent[1], 2147483647)
              if itemID then list[#list + 1] = { itemID, Clean(reagent[2], 1000) or 1 } end
            end
          end
          if #list > 0 then clean.r = list end
        end
        if clean.d or clean.t or clean.r then
          meta[id] = clean
          n = n + 1
        end
      end
    end
    record.meta = meta
    -- Every book that carries details teaches the shared cache, so a recipe recorded by one
    -- character shows up in every other player's book that happens to contain it.
    if ns.Item and ns.Item.Learn then ns.Item.Learn(meta) end
  end

  if not record.ts then record.ts = book.ts or ns.Now() end
  if not record.src then record.src = book.src or "list" end

  player.books[skill] = record
  player.seen = ns.Now()
  ns.Fire("LinkProf_StoreChanged", guid, skill)
  return true
end

function Store.Has(guid, skill)
  local book = Store.Get(guid, skill)
  return book ~= nil and type(book.ids) == "table" and #book.ids > 0
end

function Store.Known(guid)
  local player = Store.Player(guid)
  return player ~= nil and player.books ~= nil and next(player.books) ~= nil
end

-- Every player that has at least one book with a recipe list.
function Store.PlayersWithRecipes()
  local out = {}
  for guid, player in pairs(DB().players) do
    if player.books then
      for skill, book in pairs(player.books) do
        if type(book.ids) == "table" and #book.ids > 0 then
          out[#out + 1] = { guid = guid, skill = skill, book = book, player = player }
        end
      end
    end
  end
  return out
end

-- Every book we hold, for the character picker: characters alphabetically, professions in
-- the client's own order inside each character.
function Store.AllBooks()
  local out = {}
  for guid, player in pairs(DB().players) do
    for skill, book in pairs(player.books or {}) do
      if ns.Data.IsSkill(skill) then
        out[#out + 1] = {
          guid = guid,
          skill = skill,
          book = book,
          name = Store.DisplayName(guid, player),
          realm = player.realm,
          mine = Store.IsMine(guid),
          count = type(book.ids) == "table" and #book.ids or 0,
        }
      end
    end
  end
  local order = {}
  for i, skill in ipairs(ns.Data.ORDER) do order[skill] = i end
  table.sort(out, function(a, b)
    if a.mine ~= b.mine then return a.mine end
    local an, bn = a.name:lower(), b.name:lower()
    if an ~= bn then return an < bn end
    return (order[a.skill] or 99) < (order[b.skill] or 99)
  end)
  return out
end

function Store.Count()
  local players, books, recipes = 0, 0, 0
  for _, player in pairs(DB().players) do
    players = players + 1
    for _, book in pairs(player.books or {}) do
      books = books + 1
      recipes = recipes + (type(book.ids) == "table" and #book.ids or 0)
    end
  end
  return players, books, recipes
end

-- Our own characters are marked at login, before any book is read, so the browser knows
-- which section to put them in even when nothing has been scanned yet.
ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.DB then return end
  local guid, name = ns.PlayerGUID(), ns.PlayerName()
  Store.MarkMine(guid, name)
  -- Also as a player record, so the name is there before anything is scanned.
  Store.Remember(guid, name)
end)
