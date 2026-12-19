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

-- Chat links also arrive as plain text in the frames; nothing to do there, but a link in
-- the chat log can teach us a name for a GUID the client no longer knows.
ns.On("CHAT_MSG_GUILD", function(text, author, _, _, _, _, _, _, _, _, _, guid)
  if type(text) ~= "string" or not text:find("|Htrade:", 1, true) then return end
  if ns.Link.IsGUID(guid) and author then ns.Store.Remember(guid, author) end
end)

ns.Watch("CHAT_MSG_GUILD")
