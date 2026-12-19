-- Addon-to-addon messages, kept deliberately small.
--
--   H <guid> <skill>:<rank>:<max>,...            "I use ProfLink and this is what I have"
--   Q <guid> <skill>                             "send me the recipe list of <guid>'s <skill>"
--   B <guid> <skill> <rank> <max> <seq>/<total> <csv>   the recipe list, chunked
--
-- Only rank/max travel on login (one message per player); recipe lists are pulled when
-- someone clicks a link, so a guild of 200 does not move 200 books on every login.
--
-- The game allows ten addon messages in a row and then one a second, per prefix, and
-- silently drops what goes past that. The queue below stays under the limit and puts a
-- refused part back instead of losing it.

local _, ns = ...

local Sync = {}
ns.Sync = Sync

Sync.PREFIX = "PROFLINK"

local MAX_TEXT = 250      -- bytes the client accepts in one addon message
local MAX_AGE = 30        -- seconds a queued message may wait before it is dropped
local BURST = 9           -- messages in a row before the limit bites
local PER_SECOND = 1.05   -- a touch over one, so a one-second retry always yields a slot
local MAX_CHUNKS = 64
local EXPIRE = 60         -- seconds an unfinished book is kept
local REQUEST_EVERY = 30  -- seconds between two requests for the same book

local queue, allowance, lastRefill, scheduled = {}, BURST, nil, false
local incoming = {}
local requested = {}
local replied = {}   -- guid:skill -> time of the last reply, so a Q flood costs one book

local function After(delay, fn)
  if C_Timer and C_Timer.After then
    C_Timer.After(delay, fn)
  elseif GetTime then
    local start = GetTime()
    local ticker = CreateFrame("Frame")
    ticker:SetScript("OnUpdate", function(self)
      if GetTime() - start >= delay then
        self:SetScript("OnUpdate", nil)
        fn()
      end
    end)
  end
end
ns.After = After

local function Channel()
  if IsInGuild and IsInGuild() then return "GUILD" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if GetNumGroupMembers and (GetNumGroupMembers() or 0) > 0 then return "PARTY" end
  return nil
end

local function RawSend(text)
  local send = (C_ChatInfo and rawget(C_ChatInfo, "SendAddonMessage")) or rawget(_G, "SendAddonMessage")
  local channel = Channel()
  if not (send and channel) then return true end
  local ok, result = pcall(send, Sync.PREFIX, text, channel)
  if not ok then return false end
  if type(result) == "number" and result ~= 0 then
    local codes = rawget(_G, "Enum") and Enum.SendAddonMessageResult or {}
    local throttle = codes.AddonMessageThrottle or 3
    local channelThrottle = codes.ChannelThrottle or 8
    local lockdown = codes.AddOnMessageLockdown
    if result == throttle or result == channelThrottle or (lockdown and result == lockdown) then
      return false
    end
  end
  return true
end

local function Pump()
  scheduled = false
  if #queue == 0 then return end
  local now = GetTime()
  allowance = math.min(BURST, allowance + (now - (lastRefill or now)) * PER_SECOND)
  lastRefill = now
  while queue[1] and allowance >= 1 do
    local item = table.remove(queue, 1)
    if now - item.at > MAX_AGE then
      -- The client refused for too long; a book that late is no longer worth sending.
    elseif not RawSend(item.text) then
      table.insert(queue, 1, item)
      allowance = 0
      break
    end
    allowance = allowance - 1
  end
  if #queue > 0 and not scheduled then
    scheduled = true
    After(1, Pump)
  end
end

local MAX_QUEUE = 300    -- entries; the cap keeps a flood from growing without bound

local function Enqueue(text)
  if type(text) ~= "string" or #text > MAX_TEXT then return false end
  if #queue >= MAX_QUEUE then return false end
  queue[#queue + 1] = { text = text, at = GetTime() }
  if not scheduled then Pump() end
  return true
end

-- Outgoing ------------------------------------------------------------------

local function BookChunks(guid, skill, rank, max, ids)
  local header = ("B %s %d %d %d "):format(guid, skill, rank or 0, max or 0)
  local room = MAX_TEXT - #header - 8 -- "64/64 " is the widest sequence header
  if room < 8 then return nil end

  local parts, part = {}, ""
  for i = 1, #ids do
    local word = tostring(ids[i])
    if #part > 0 and #part + 1 + #word > room then
      parts[#parts + 1] = part
      part = ""
    end
    part = (#part == 0) and word or (part .. "," .. word)
  end
  if #part > 0 then parts[#parts + 1] = part end
  if #parts == 0 then parts[1] = "" end
  if #parts > MAX_CHUNKS then return nil end

  local out = {}
  for i = 1, #parts do
    out[i] = header .. i .. "/" .. #parts .. " " .. parts[i]
  end
  return out
end

function Sync.Announce()
  local db = ns.DB
  if not (db and db.settings and db.settings.share) then return end
  local guid = ns.PlayerGUID()
  if not guid then return end
  local player = ns.Store.Player(guid)
  if not player then return end

  local parts = {}
  for _, skill in ipairs(ns.Data.ORDER) do
    local book = player.books and player.books[skill]
    if book and book.rank then
      parts[#parts + 1] = ("%d:%d:%d"):format(skill, book.rank or 0, book.max or 0)
    end
  end
  if #parts == 0 then return end
  Enqueue(("H %s %s"):format(guid, table.concat(parts, ",")))
end

function Sync.Request(guid, skill)
  if not (ns.Link.IsGUID(guid) and ns.Data.IsSkill(skill)) then return false end
  local key = guid .. ":" .. skill
  local now = GetTime()
  if requested[key] and now - requested[key] < REQUEST_EVERY then return false end
  requested[key] = now
  return Enqueue(("Q %s %d"):format(guid, skill))
end

local function Reply(guid, skill)
  local book = ns.Store.Get(guid, skill)
  if not book or type(book.ids) ~= "table" or #book.ids == 0 then
    return false
  end
  local key = guid .. ":" .. skill
  local now = GetTime()
  if replied[key] and now - replied[key] < 5 then return true end
  replied[key] = now
  local chunks = BookChunks(guid, skill, book.rank, book.max, book.ids)
  if not chunks then return false end
  for i = 1, #chunks do Enqueue(chunks[i]) end
  return true
end

-- Incoming ------------------------------------------------------------------

-- A message names a GUID, and the client hands us the sender's name. When both are known
-- they have to agree, so a peer cannot file a book under somebody else's GUID.
local function Matches(guid, sender)
  local known = ns.Store.Name(guid)
  if not known or type(sender) ~= "string" then return true end
  local short = known:match("^[^%-]+") or known
  return short == sender
end

local function ParseHello(text, sender)
  local guid, books = text:match("^H (Player%-%d+%-%x+) (.*)$")
  if not guid then return end
  if guid == ns.PlayerGUID() then return end
  if not Matches(guid, sender) then return end
  local player = ns.Store.PlayerOrNew(guid)
  player.pl = true
  for entry in books:gmatch("[^,]+") do
    local skill, rank, max = entry:match("^(%d+):(%d+):(%d+)$")
    skill, rank, max = tonumber(skill), tonumber(rank), tonumber(max)
    if skill and ns.Data.IsSkill(skill) then
      ns.Store.Put(guid, skill, { rank = rank, max = max, src = "sync" })
    end
  end
end

local function ParseRequest(text)
  local guid, skill = text:match("^Q (Player%-%d+%-%x+) (%d+)$")
  if not guid then return end
  skill = tonumber(skill)
  if not ns.Data.IsSkill(skill) then return end
  if guid ~= ns.PlayerGUID() then return end
  local db = ns.DB
  if not (db and db.settings and db.settings.share) then return end
  Reply(guid, skill)
end

local function ParseBook(text, sender)
  local guid, skill, rank, max, seq, total, body =
    text:match("^B (Player%-%d+%-%x+) (%d+) (%d+) (%d+) (%d+)/(%d+) (.*)$")
  if not guid then return end
  if not Matches(guid, sender) then return end
  skill, rank, max, seq, total = tonumber(skill), tonumber(rank), tonumber(max), tonumber(seq), tonumber(total)
  if not (ns.Data.IsSkill(skill) and seq and total) then return end
  if seq < 1 or total < 1 or seq > total or total > MAX_CHUNKS then return end
  if guid == ns.PlayerGUID() then return end
  -- The sender is the character the book belongs to, and a guid alone displays as "#589FAC".
  -- A book that arrives without a name is a book nobody can whisper.
  if sender then ns.Store.Remember(guid, sender) end

  -- Only digits and single commas: anything else is not a recipe list.
  if body ~= "" and (body:find("[^%d,]") or body:find(",,", 1, true)
      or body:sub(1, 1) == "," or body:sub(-1) == ",") then
    return
  end

  local key = guid .. ":" .. skill
  local message = incoming[key]
  if message and (message.total ~= total or GetTime() - message.at > EXPIRE) then
    message = nil
  end
  if not message then
    message = { guid = guid, skill = skill, rank = rank, max = max, total = total,
      parts = {}, count = 0, at = GetTime() }
    incoming[key] = message
  end
  if message.parts[seq] then return end
  -- Every chunk repeats rank/max, but a chunk can arrive out of order or be stale; never
  -- let one downgrade the pair the others agree on.
  message.rank = math.max(message.rank or 0, rank or 0)
  message.max = math.max(message.max or 0, max or 0)

  local ids = {}
  for word in body:gmatch("[^,]+") do
    local id = tonumber(word)
    if not id then return end
    ids[#ids + 1] = id
  end
  if message.count + #ids > ns.Data.MAX_RECIPES then incoming[key] = nil return end

  message.parts[seq] = ids
  message.count = message.count + #ids
  for i = 1, total do
    if not message.parts[i] then return end
  end

  local all, seen = {}, {}
  for i = 1, total do
    for _, id in ipairs(message.parts[i]) do
      if not seen[id] then
        seen[id] = true
        all[#all + 1] = id
      end
    end
  end
  incoming[key] = nil

  ns.Store.Put(guid, skill, {
    rank = message.rank, max = message.max, ids = all, ts = ns.Now(), src = "sync",
  })
  ns.Debug("received %d recipes of %s from %s", #all, ns.Data.SkillName(skill), tostring(ns.Store.Name(guid)))
end

function Sync.OnMessage(prefix, text, channel, sender)
  if prefix ~= Sync.PREFIX or type(text) ~= "string" then return end
  if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" then return end
  if #text > MAX_TEXT then return end
  if sender == ns.PlayerName() then return end
  local kind = text:sub(1, 1)
  if kind == "H" then
    ParseHello(text, sender)
  elseif kind == "Q" then
    ParseRequest(text)
  elseif kind == "B" then
    ParseBook(text, sender)
  end
end

-- Drops queued and half-received books. Used by /reload and by the tests.
function Sync.Reset()
  queue, allowance, lastRefill, scheduled = {}, BURST, nil, false
  incoming, requested, replied = {}, {}, {}
end

function Sync.Known(guid)
  local player = ns.Store.Player(guid)
  return player ~= nil and player.pl == true
end

ns.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
  local ok, err = pcall(Sync.OnMessage, prefix, text, channel, sender)
  if not ok then ns.Debug("sync message failed: %s", tostring(err)) end
end)

ns.On("PLAYER_LOGIN", function()
  local register = C_ChatInfo and rawget(C_ChatInfo, "RegisterAddonMessagePrefix")
    or rawget(_G, "RegisterAddonMessagePrefix")
  if register then ns.Try(register, Sync.PREFIX) end
end)

ns.On("PLAYER_ENTERING_WORLD", function()
  Sync.Announce()
end)

ns.On("ProfLink_OwnList", function()
  Sync.Announce()
end)

ns.On("ProfLink_OwnBook", function()
  Sync.Announce()
end)

ns.On("ProfLink_StoreChanged", function(guid, skill)
  local db = ns.DB
  if not (db and db.settings and db.settings.share) then return end
  if guid == ns.PlayerGUID() and skill then
    local book = ns.Store.Get(guid, skill)
    if book and type(book.ids) == "table" and #book.ids > 0 then
      local chunks = BookChunks(guid, skill, book.rank, book.max, book.ids)
      if chunks then
        for i = 1, #chunks do Enqueue(chunks[i]) end
      end
    end
  end
end)

ns.Watch("CHAT_MSG_ADDON")
ns.Watch("PLAYER_LOGIN")
