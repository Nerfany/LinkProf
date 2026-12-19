local _, ns = ...

local function Print(msg)
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99ProfLink|r " .. tostring(msg))
  end
end

local function ShareLink()
  local skill = ns.Data.CurrentSkill()
  if not skill then return nil end
  return ns.Link.Build(ns.PlayerGUID(), ns.Link.SpellFor(skill), skill)
end

local function Players()
  local out = {}
  local players = ns.Store.PlayersWithRecipes()
  for i = 1, #players do
    local entry = players[i]
    out[#out + 1] = {
      name = ns.Store.Name(entry.guid) or entry.guid,
      skill = entry.skill,
      count = #entry.book.ids,
    }
  end
  table.sort(out, function(a, b)
    if a.skill ~= b.skill then return a.skill < b.skill end
    return a.name < b.name
  end)
  return out
end

local function Search(text)
  local needle = text:lower()
  local hits = {}
  local players = ns.Store.PlayersWithRecipes()
  for i = 1, #players do
    local entry = players[i]
    local name = ns.Store.Name(entry.guid) or entry.guid
    local skillName = ns.Data.SkillName(entry.skill)
    if name:lower():find(needle, 1, true) or skillName:lower():find(needle, 1, true) then
      hits[#hits + 1] = ("%s - %s (%d recipes)"):format(name, skillName, #entry.book.ids)
    else
      local found = {}
      for _, id in ipairs(entry.book.ids) do
        local recipe = ns.Try(GetSpellInfo, id)
        if recipe and recipe:lower():find(needle, 1, true) then
          found[#found + 1] = recipe
          if #found >= 3 then break end
        end
      end
      if #found > 0 then
        hits[#hits + 1] = ("%s - %s: %s"):format(name, skillName, table.concat(found, ", "))
      end
    end
  end
  return hits
end

local function Settings()
  return ns.DB and ns.DB.settings
end

-- The edit box global moved between client generations: 3.3.5 has ChatFrame1EditBox,
-- later clients expose ChatFrameEditBox, and some builds only hang it off the chat frame.
local function ChatBox()
  local box = rawget(_G, "ChatFrameEditBox")
  if box and box.Insert then return box end
  box = rawget(_G, "ChatFrame1EditBox")
  if box and box.Insert then return box end
  local frame = rawget(_G, "DEFAULT_CHAT_FRAME")
  box = frame and frame.editBox
  if box and box.Insert then return box end
  return nil
end

-- Put a link where the player can send it. ChatFrame_OpenChat is the version-agnostic
-- way in: it opens the box with the text already in it.
local function PutInChat(link)
  local open = rawget(_G, "ChatFrame_OpenChat")
  if type(open) == "function" and pcall(open, link) then return true end
  local box = ChatBox()
  if box and pcall(box.Insert, box, link) then return true end
  return false
end

-- Shared with the browser: a click on a row puts the recipe in the chat box.
ns.PutInChat = PutInChat

-- What the client actually offers, and what the open book actually holds. Every "it looks
-- the same" report so far has been one of these two: a dropdown that never got built, or a
-- book with no recorded details. This answers both in one paste.
local function Diag()
  local function kind(name) return type(rawget(_G, name)) end
  Print(("client: dropdown template=%s init=%s info=%s text=%s"):format(
    kind("UIDropDownMenuTemplate"), kind("UIDropDownMenu_Initialize"),
    kind("UIDropDownMenu_CreateInfo"), kind("UIDropDownMenu_SetText")))
  local template = rawget(_G, "UIDropDownMenuTemplate")
  if type(template) == "string" then
    local button = ns.Try(CreateFrame, "Button", "ProfLinkDiagDrop", UIParent, template)
    Print("dropdown as Button: " .. (button and "built" or "refused"))
    if button then button:Hide() end
    local frame = ns.Try(CreateFrame, "Frame", "ProfLinkDiagDropFrame", UIParent, template)
    Print("dropdown as Frame: " .. (frame and "built" or "refused"))
    if frame then frame:Hide() end
  end

  local book = ns.UI.Book()
  if not book then
    Print("no book open - open one, then /pl diag")
  else
    local recorded, cached = 0, 0
    for _ in pairs(book.meta or {}) do recorded = recorded + 1 end
    for _, id in ipairs(book.ids or {}) do
      if ns.Item.Cached(id) then cached = cached + 1 end
    end
    local sections = 0
    for _, id in ipairs(book.ids or {}) do
      if ns.UI.CategoryKey(id) then sections = sections + 1 end
    end
    Print(("%s: %d recipes, %d with recorded details, %d with a section, %d cached"):format(
      ns.Data.SkillName(book.skill), #(book.ids or {}), recorded, sections, cached))
    local id = book.ids and book.ids[1]
    if id then
      local details = ns.Item.Details(id, book.meta)
      local cost = ns.Item.Cost(id, details and details.reagents)
      Print(("sample %d %s: details=%s reagents=%d desc=%s cost=%s"):format(
        id, tostring(ns.Item.RecipeName(id)), details and "yes" or "no",
        (details and details.reagents and #details.reagents) or 0,
        details and details.desc and "yes" or "no",
        cost and tostring(cost) or "none"))
    end
  end

  -- Which filters are the client's own dropdowns and which fell back, and why.
  local controls = ns.UI.Controls and ns.UI.Controls()
  if controls then
    for _, name in ipairs({ "role", "armor", "slot", "category" }) do
      local control = controls[name]
      if control then
        Print(("filter %s: %s %s"):format(name,
          control.native and "native" or "fallback",
          control.diag and ("(" .. control.diag .. ")") or ""))
      else
        Print("filter " .. name .. ": not built")
      end
    end
  end

  Print(("shared cache: %d recipes | auctionator=%s getSellValue=%s"):format(
    ns.Item.CacheSize(), kind("Auctionator"), kind("GetSellValue")))
end

local function Handler(msg)
  local command, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  command = (command or ""):lower()

  if command == "" or command == "help" then
    Print(ns.L.TITLE .. " " .. ns.version)
    for i = 1, #ns.L.HELP do Print(ns.L.HELP[i]) end
  elseif command == "who" then
    if rest == "" then Print("usage: /pl who <text>") return end
    local hits = Search(rest)
    if #hits == 0 then
      Print(("nobody in this guild matches '%s' (yet)"):format(rest))
    else
      for i = 1, math.min(#hits, 15) do Print(hits[i]) end
      if #hits > 15 then Print(("... %d more"):format(#hits - 15)) end
    end
  elseif command == "link" then
    local link = ShareLink()
    if not link then
      Print("open a profession first, then /pl link")
    elseif PutInChat(link) then
      Print("your link is in the chat box - press Enter to send it")
    else
      Print(link)
    end
  elseif command == "share" or command == "sync" then
    ns.Sync.Announce()
    Print("sent your recipe list")
  elseif command == "native" then
    local settings = Settings()
    if not settings then Print("not loaded yet") return end
    local seconds = tonumber(rest)
    if seconds then
      seconds = math.max(0, math.min(5, seconds))
    else
      seconds = settings.nativeWait > 0 and 0 or 2
    end
    settings.nativeWait = seconds
    Print(seconds > 0 and ("waiting %.1fs for the real window"):format(seconds)
      or "showing our window immediately")
  elseif command == "mine" or command == "chars" or command == "alts" or command == "browser" then
    ns.UI.ShowBrowser()
  elseif command == "scan" then
    local ok, why = ns.Scan.Sweep()
    if not ok then Print(why or "nothing to scan") end
  elseif command == "autoscan" then
    local settings = Settings()
    if not settings then Print("not loaded yet") return end
    settings.autoscan = not settings.autoscan
    Print("autoscan " .. (settings.autoscan and "on" or "off"))
  elseif command == "debug" then
    local settings = Settings()
    if not settings then Print("not loaded yet") return end
    settings.debug = not settings.debug
    Print("debug " .. (settings.debug and "on" or "off"))
  elseif command == "items" then
    local book = ns.UI.Book()
    if not book then Print("open a profession first, then /pl items") return end
    Print(("%s: %d recipes"):format(ns.Data.SkillName(book.skill), #book.ids))
    local shown = 0
    for _, recipeID in ipairs(book.ids) do
      if shown < 60 then
        local item = ns.Item.For(recipeID)
        local name = (item and item.name) or ns.Item.RecipeName(recipeID)
        Print(("%d %s | %s(%s) | %s(%s) | %s"):format(recipeID, tostring(name),
          tostring(item and item.type), tostring(item and item.classID),
          tostring(item and item.sub), tostring(item and item.subclassID),
          tostring(item and item.loc)))
        shown = shown + 1
      end
    end
    if #book.ids > shown then Print(("... %d more"):format(#book.ids - shown)) end
  elseif command == "diag" then
    Diag()
  elseif command == "dump" then
    local players = Players()
    if #players == 0 then Print("nothing stored yet") end
    for i = 1, #players do
      local p = players[i]
      Print(("%s - %s: %d recipes"):format(p.name, ns.Data.SkillName(p.skill), p.count))
    end
  else
    Print("unknown command; /pl help")
  end
end

ns.Commands = { Handler = Handler }

if SlashCmdList then
  SLASH_PROFLINK1 = "/pl"
  SLASH_PROFLINK2 = "/proflink"
  SlashCmdList["PROFLINK"] = Handler
end
