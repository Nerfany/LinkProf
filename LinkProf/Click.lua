-- The click itself.
--
-- SetItemRef is hooked *after* the fact, never replaced: writing the global would taint
-- every chat link click. The native open is asynchronous (the client asks the server for
-- the sender and opens the book when the answer arrives), so a post-hook cannot tell
-- "will open" from "will never open" by looking at the window right away. What it can do
-- is wait a moment and then step in only when nothing opened.
--
-- Two fallbacks, in order:
--   1. re-issue the link in the GUID-first form the client opens a guild member's book
--      from directly (trade:<guid>:<spell>:<skill>), which is a different code path than
--      the bitmap link and does work when the member is reachable;
--   2. show the recipe list we already have, or ask the owner for it.

local _, ns = ...

local Click = {}
ns.Click = Click

local reissuing = false

local function After(delay, fn)
  ns.After(delay, fn)
end

-- Is the client showing the book the link asked for?
function Click.NativeShows(info)
  local ui = C_TradeSkillUI
  local isLinked = (ui and rawget(ui, "IsTradeSkillLinked")) or rawget(_G, "IsTradeSkillLinked")
  if not isLinked then return false end
  local linked, linkedName = ns.Try(isLinked)
  if not linked then return false end

  local lineName = ns.Try(rawget(_G, "GetTradeSkillLine"))
  local shownSkill = lineName and ns.Data.SkillByName(lineName) or nil
  if shownSkill and info.skill and shownSkill ~= info.skill then return false end

  if linkedName and info.guid then
    local want = ns.Store.Name(info.guid)
    if want then
      local short = want:match("^[^%-]+") or want
      if linkedName ~= want and linkedName ~= short then return false end
    end
  end
  return true
end

local function TryShortLink(info, text)
  local link = ns.Link.Build(info.guid, info.spell, info.skill)
  local setItemRef = rawget(_G, "SetItemRef")
  if not (link and setItemRef) then return false end
  reissuing = true
  local ok = pcall(setItemRef, link, text or "", "LeftButton")
  reissuing = false
  return ok
end

function Click.Fallback(info, text)
  local book = info.guid and ns.Store.Get(info.guid, info.skill) or nil
  if book and type(book.ids) == "table" and #book.ids > 0 then
    ns.UI.Show(info, book)
    return
  end

  TryShortLink(info, text)

  After(0.6, function()
    if Click.NativeShows(info) then return end
    if info.guid and ns.Sync.Known(info.guid) then
      ns.UI.ShowWaiting(info)
      ns.Sync.Request(info.guid, info.skill)
    else
      ns.UI.ShowUnknown(info, text)
    end
  end)
end

function Click.OnLink(link, text, _button)
  if reissuing then return end
  local info = ns.Link.Parse(link)
  if not info or not info.skill then return end
  -- Our own link: the native path always works for the player's own book.
  if info.guid and info.guid == ns.PlayerGUID() then return end

  -- The link carries the GUID only. The name comes from what we have stored, from the
  -- client (GetPlayerInfoByGUID answers for anyone it knows), or from the chat message that
  -- carried the link - the chat handler below records it as the message arrives.
  if info.guid then
    local known = ns.Store.PlainName(info.guid)
    if known then info.name = known end
  end

  -- If the native open does succeed, Scan attributes the window to this link.
  if info.guid then ns.Scan.Pending(info.guid, info.skill) end
  ns.Fire("LinkProf_Clicked", info)

  local wait = (ns.DB and ns.DB.settings and ns.DB.settings.nativeWait) or 2
  if wait > 0 then
    After(wait, function()
      if Click.NativeShows(info) then return end
      Click.Fallback(info, text)
    end)
  else
    Click.Fallback(info, text)
  end
end

if hooksecurefunc then
  hooksecurefunc("SetItemRef", Click.OnLink)
else
  ns.Debug("hooksecurefunc is missing: clicks cannot be observed")
end

-- A link in chat names its sender. The chat event hands over the author and the sender's
-- GUID, and that is the only place a stranger's name can be learned before we have ever
-- seen their book - a link pasted in /say, /trade or a channel is exactly that case.
-- Without it the window falls back to the GUID's tail, which is the "number" a player sees.
local CHAT_EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER",
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_RAID_WARNING", "CHAT_MSG_WHISPER", "CHAT_MSG_CHANNEL", "CHAT_MSG_TRADE",
}

-- The GUID is not in a fixed argument slot across chat events, so look for it.
local function SenderGUID(...)
  for i = 1, select("#", ...) do
    local value = select(i, ...)
    if ns.Link.IsGUID(value) then return value end
  end
end

local function ChatLink(text, author, ...)
  if type(text) ~= "string" or not text:find("|Htrade:", 1, true) then return end
  if type(author) ~= "string" or author == "" then return end
  local guid = SenderGUID(...)
  if guid then ns.Store.Remember(guid, author) end
end

for _, event in ipairs(CHAT_EVENTS) do
  ns.On(event, ChatLink)
  ns.Watch(event)
end
