-- ProfLink: make profession links in chat open, always.
--
-- WoW Forever builds a profession link as
--     |cffffd000|Htrade:<spellID>:<rank>:<maxRank>:<GUID>:<bits>|h[<profession>]|h|r
-- where <bits> is one bit per recipe of that profession, in DBC order (six recipes per
-- base64 character). Clicking the link asks the client to open the linker's recipe book,
-- and the client only does that once it can resolve the linker's GUID -- the client docs
-- say so verbatim: "The client must know the player who sent the link. If the client does
-- not know the player, it asks the server for the name. The link opens when the answer
-- arrives." When the answer never arrives (the linker sits on another layer or realm, or
-- the click happened in a trade channel the server does not map to a player) nothing opens.
--
-- No addon can make that native path work. What an addon can do is keep the recipe list of
-- the players it meets and render it itself, which is what this one does.

local ADDON, ns = ...

ns.addon = ADDON
ns.version = "0.6.0"

-- Strings. One language for now; every literal goes through L so a locale file can be
-- dropped in later without touching the modules.
local L = {}
ns.L = L
L.TITLE = "ProfLink"
L.REAGENTS = "Reagents"
L.TOOLS = "Tools"
L.COST = "Cost"
L.CLICK_HINT = "Click to put it in chat"
L.HELP = {
  "/pl who <text> - players and recipes matching text",
  "/pl link - put your profession link in chat",
  "/pl share - send your recipe list to the guild",
  "/pl native [seconds] - wait for the real window before ours (0-5)",
  "/pl debug - toggle debug output",
  "/pl mine - the browser: your characters and the players you have met",
  "/pl scan - read your own professions now",
  "/pl autoscan - read them once per login, on or off",
  "/pl dump - what is stored for this guild",
  "/pl items - class and slot of every recipe in the window (paste this to me)",
}

-- Chat output ---------------------------------------------------------------

local function Out(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99ProfLink|r: " .. tostring(msg))
end
ns.Out = Out

function ns.Print(fmt, ...)
  if select("#", ...) > 0 then
    Out(string.format(fmt, ...))
  else
    Out(fmt)
  end
end

function ns.Debug(fmt, ...)
  if ns.DB and ns.DB.settings and ns.DB.settings.debug then
    ns.Print("|cff888888" .. fmt .. "|r", ...)
  end
end

-- Small helpers -------------------------------------------------------------

-- pcall wrapper: the client hands out nil for values it considers secret, and a single
-- erroring API call must never take an event handler down with it.
function ns.Try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d, e, f, g, h, i, j, k
end

function ns.IsSecret(value)
  local isSecret = rawget(_G, "issecretvalue")
  if isSecret then
    local ok, result = pcall(isSecret, value)
    if ok then return result == true end
  end
  return false
end

function ns.Now()
  return time and time() or 0
end

function ns.PlayerGUID()
  return UnitGUID and UnitGUID("player") or nil
end

-- In Forever a character has a first name and a surname, unique across the region:
-- UnitName returns them as two values, and addon messages name people "First Surname".
-- A whisper sent to the first name alone reaches nobody, so the full name is what the
-- addon stores, displays and whispers to.
local function SurnameSeparator()
  local consts = rawget(_G, "Constants")
  local names = consts and rawget(consts, "CharacterNameSeparatorConsts")
  local sep = names and rawget(names, "CHARACTERNAME_SURNAME_SEPARATOR")
  return type(sep) == "string" and sep or " "
end

function ns.PlayerName()
  -- UnitNameUnmodified is the client's own answer for the player; UnitName may decorate it.
  local get = rawget(_G, "UnitNameUnmodified") or rawget(_G, "UnitName")
  if not get then return "?" end
  local name, second = ns.Try(get, "player")
  if type(name) ~= "string" or name == "" then return "?" end
  local sep = SurnameSeparator()
  if type(second) == "string" and second ~= "" and not name:find(sep, 1, true) then
    return name .. sep .. second
  end
  return name
end

-- Event bus -----------------------------------------------------------------

local handlers = {}
local frame = CreateFrame("Frame")

function ns.On(event, fn)
  handlers[event] = handlers[event] or {}
  table.insert(handlers[event], fn)
end

function ns.Fire(event, ...)
  local list = handlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], ...)
    if not ok then ns.Debug("handler for %s failed: %s", event, tostring(err)) end
  end
end

frame:SetScript("OnEvent", function(_, event, ...)
  ns.Fire(event, ...)
end)

function ns.Watch(event)
  frame:RegisterEvent(event)
end

-- Saved variables -----------------------------------------------------------

local DEFAULTS = {
  share = true,        -- announce our own professions
  nativeWait = 2,      -- seconds to give Blizzard's window before we show ours
  debug = false,
  autoscan = true,     -- read our own books once per login when one is missing
}

function ns.InitDB()
  local db = rawget(_G, "ProfLinkDB")
  if type(db) ~= "table" then db = {} end
  db.players = type(db.players) == "table" and db.players or {}
  db.mine = type(db.mine) == "table" and db.mine or {}
  db.items = type(db.items) == "table" and db.items or {}
  db.settings = type(db.settings) == "table" and db.settings or {}
  for key, value in pairs(DEFAULTS) do
    if db.settings[key] == nil then db.settings[key] = value end
  end
  rawset(_G, "ProfLinkDB", db)
  ns.DB = db
  return db
end

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  ns.InitDB()
  ns.Fire("ProfLink_Ready")
end)

ns.Watch("ADDON_LOADED")

-- The modules below hook themselves onto ProfLink_Ready so file order does not matter
-- beyond Core.lua being first.
