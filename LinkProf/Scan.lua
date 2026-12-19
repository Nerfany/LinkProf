-- Reading profession books off the client.
--
-- Two ways in:
--   * the skill list (GetProfessions / GetProfessionInfo) gives every profession the
--     character has, with its rank and max, without opening anything;
--   * an open profession window gives the recipe list. Forever keeps the 3.3.5 window
--     (GetTradeSkillLine / GetNumTradeSkills / GetTradeSkillRecipeLink, and the craft
--     window for Enchanting) next to the C_TradeSkillUI one, and the 3.3.5 calls are the
--     ones that also read a *linked* book, so they come first.
--
-- When a linked book does open (the native path worked for that click), we store it under
-- the player from the link. That is how the database fills up for people who never run
-- this addon: every link that does open teaches us their book.

local _, ns = ...

local Scan = {}
ns.Scan = Scan

local PENDING_TTL = 10  -- seconds a clicked link may take to open the window
local pending -- { guid, skill, at } of the link whose book the client was asked to open

function Scan.Pending(guid, skill)
  pending = { guid = guid, skill = skill, at = GetTime and GetTime() or 0 }
end

local function IsLinkedWindow()
  local ui = C_TradeSkillUI
  local isLinked = ui and rawget(ui, "IsTradeSkillLinked")
  if isLinked then
    local linked, name = ns.Try(isLinked)
    if linked then return true, name end
  end
  local legacy = rawget(_G, "IsTradeSkillLinked")
  if legacy then
    local linked, name = ns.Try(legacy)
    if linked then return true, name end
  end
  return false
end

-- The client answers a recipe's description, tools and reagents by window index only, so
-- they are recorded here while the window is open. Without them the tooltip on a stored
-- book - and every book opened from someone else's link - has nothing to show but a name.
-- The group is the header the window prints above the recipe - cooking's "Agility Food",
-- "Camping" - which is the only place those words exist: no item, no subclass, no name
-- carries them.
--   { d = description, t = { toolName, ... }, r = { { itemID, count }, ... }, g = group }
local function RecipeMeta(index, api, group)
  local meta = {}
  if type(group) == "string" and group ~= "" then meta.g = group end

  local desc = api.desc and ns.Try(api.desc, index)
  if type(desc) == "string" and desc ~= "" then meta.d = desc end

  local tools = api.numTools and ns.Try(api.numTools, index)
  if type(tools) == "number" and tools > 0 and api.tools then
    local names = {}
    local list = { ns.Try(api.tools, index) }
    for i = 1, #list do
      if type(list[i]) == "string" and list[i] ~= "" then names[#names + 1] = list[i] end
    end
    if #names > 0 then meta.t = names end
  end

  local reagents = api.numReagents and ns.Try(api.numReagents, index)
  if type(reagents) == "number" and reagents > 0 and api.reagentInfo then
    local list = {}
    for r = 1, reagents do
      local itemLink = api.reagentLink and ns.Try(api.reagentLink, index, r)
      local itemID = itemLink and ns.Link.ItemID(itemLink)
      if itemID then
        local _, _, required = ns.Try(api.reagentInfo, index, r)
        list[#list + 1] = { itemID, tonumber(required) or 1 }
      end
    end
    if #list > 0 then meta.r = list end
  end

  if meta.d or meta.t or meta.r or meta.g then return meta end
  return nil
end

-- The 3.3.5 trade skill window. Returns skill, rank, max, ids, path, meta.
local function ReadTradeSkill()
  local lineName, rank, max = ns.Try(rawget(_G, "GetTradeSkillLine"))
  if type(lineName) ~= "string" or lineName == "" or lineName == "UNKNOWN" then return nil end
  local skill = ns.Data.SkillByName(lineName)
  if not skill then return nil end
  local api = {
    desc = rawget(_G, "GetTradeSkillDescription"),
    numTools = rawget(_G, "GetTradeSkillNumTools"),
    tools = rawget(_G, "GetTradeSkillTools"),
    numReagents = rawget(_G, "GetTradeSkillNumReagents"),
    reagentInfo = rawget(_G, "GetTradeSkillReagentInfo"),
    reagentLink = rawget(_G, "GetTradeSkillReagentItemLink"),
  }
  local ids, meta = {}, {}
  local count = ns.Try(rawget(_G, "GetNumTradeSkills")) or 0
  local header
  for i = 1, count do
    local rname, kind = ns.Try(rawget(_G, "GetTradeSkillInfo"), i)
    if kind == "header" or kind == "subheader" then
      header = rname
    else
      local id = ns.Link.RecipeID(ns.Try(rawget(_G, "GetTradeSkillRecipeLink"), i))
      if id then
        ids[#ids + 1] = id
        local recorded = RecipeMeta(i, api, header)
        if recorded then meta[id] = recorded end
      end
    end
  end
  if #ids == 0 then return nil end
  return skill, rank, max, ids, "GetTradeSkillLine", meta
end

-- The 3.3.5 craft window, which is where Enchanting lives.
local function ReadCraft()
  local name, rank, max = ns.Try(rawget(_G, "GetCraftDisplaySkillLine"))
  if type(name) ~= "string" or name == "" then return nil end
  local skill = ns.Data.SkillByName(name)
  if not skill then return nil end
  local api = {
    desc = rawget(_G, "GetCraftDescription"),
    numTools = rawget(_G, "GetCraftNumTools"),
    tools = rawget(_G, "GetCraftTools"),
    numReagents = rawget(_G, "GetCraftNumReagents"),
    reagentInfo = rawget(_G, "GetCraftReagentInfo"),
    reagentLink = rawget(_G, "GetCraftReagentItemLink"),
  }
  local ids, meta = {}, {}
  local count = ns.Try(rawget(_G, "GetNumCrafts")) or 0
  local header
  for i = 1, count do
    local rname, _, kind = ns.Try(rawget(_G, "GetCraftInfo"), i)
    if kind == "header" then
      header = rname
    else
      local id = ns.Link.RecipeID(ns.Try(rawget(_G, "GetCraftRecipeLink"), i))
      if id then
        ids[#ids + 1] = id
        local recorded = RecipeMeta(i, api, header)
        if recorded then meta[id] = recorded end
      end
    end
  end
  if #ids == 0 then return nil end
  return skill, rank, max, ids, "GetCraftDisplaySkillLine", meta
end

-- The modern window, for a client build where the 3.3.5 calls are gone.
local function ReadModern()
  local ui = C_TradeSkillUI
  if not ui then return nil end
  local base = ns.Try(ui.GetBaseProfessionInfo)
  if type(base) ~= "table" or not ns.Data.IsSkill(base.professionID) then return nil end
  local getAll = rawget(ui, "GetAllRecipeIDs")
  local all = getAll and ns.Try(getAll) or nil
  if type(all) ~= "table" then return nil end
  local ids, meta = {}, {}
  for i = 1, #all do
    local id = tonumber(all[i])
    if id then
      local info = ns.Try(ui.GetRecipeInfo, id)
      if type(info) ~= "table" or info.learned ~= false then
        ids[#ids + 1] = id
        local group = ns.Item.ClientCategory(id)
        if group then meta[id] = { g = group } end
      end
    end
  end
  if #ids == 0 then return nil end
  return base.professionID, base.skillLevel, base.maxSkillLevel, ids, "C_TradeSkillUI", meta
end

-- Reads the open window and stores it. Returns true when something was stored.
function Scan.Window()
  if not ns.DB then return false end
  local linked, linkedName = IsLinkedWindow()

  local skill, rank, max, ids, path, meta
  skill, rank, max, ids, path, meta = ReadTradeSkill()
  if not skill then
    skill, rank, max, ids, path, meta = ReadCraft()
  end
  if not skill then
    skill, rank, max, ids, path = ReadModern()
  end
  if not skill then return false end

  local guid
  if linked then
    -- A window opened from a link shows the book that was open before until the answer
    -- for the new one arrives, so the profession has to be the one that was clicked.
    local stale = pending and pending.at and GetTime() - pending.at > PENDING_TTL
    if not pending or stale or (pending.skill and pending.skill ~= skill) then return false end
    guid = pending.guid
    if not guid then return false end
  else
    guid = ns.PlayerGUID()
    if not guid then return false end
  end

  local stored = ns.Store.Put(guid, skill, {
    rank = rank, max = max, ids = ids, ts = ns.Now(), meta = meta,
    src = linked and "link" or "scan",
  })
  if stored then
    -- The linked window's own title names the player whose book is open; that is the one
    -- place a stranger's name shows up even when the chat event carried no GUID.
    if linked and linkedName then
      local name = tostring(linkedName):gsub("'s$", "")
      if name ~= "" then ns.Store.Remember(guid, name) end
    end
    ns.Debug("%s: %d recipes of %s (%s)", path, #ids, ns.Data.SkillName(skill), linked and "linked" or "own")
    if linked then
      -- The native window answered late, after we already showed our own copy.
      if ns.UI and ns.UI.Hide then ns.UI.Hide() end
      pending = nil
    else
      ns.Fire("LinkProf_OwnBook", skill)
    end
  end
  return stored
end

-- Rank and max of every profession this character has, without recipes.
function Scan.OwnSkills()
  local getProfessions = rawget(_G, "GetProfessions")
  local getInfo = rawget(_G, "GetProfessionInfo")
  if not (getProfessions and getInfo) then return {} end

  -- The list has holes: nil for each profession the character lacks, so ipairs stops at
  -- the first one. Collect by position instead.
  local list = { n = 0 }
  local function Collect(...)
    list.n = select("#", ...)
    for i = 1, list.n do list[i] = select(i, ...) end
  end
  Collect(ns.Try(getProfessions))

  local out = {}
  for i = 1, list.n do
    local index = list[i]
    if index then
      local info = { ns.Try(getInfo, index) }
      local name, rank, max, skillLine = info[1], info[3], info[4], info[7]
      local skill = ns.Data.IsSkill(skillLine) and skillLine or ns.Data.SkillByName(name)
      if skill then out[#out + 1] = { skill = skill, rank = rank, max = max } end
    end
  end
  return out
end

-- Rank and max of every profession this character has, stored without recipes.
function Scan.Skills()
  local guid = ns.PlayerGUID()
  if not guid then return end
  local skills = Scan.OwnSkills()
  for i = 1, #skills do
    ns.Store.Put(guid, skills[i].skill, {
      rank = skills[i].rank, max = skills[i].max, src = "list",
    })
  end
  ns.Fire("LinkProf_OwnList")
end

-- Open each profession this character has, read its list, move on. Recipes only exist in an
-- open window, so this is the only way to fill our own books without the player opening
-- every profession by hand. One window at a time, a moment apart, and the list is read
-- twice because some windows fill late.
local sweepToken = 0
local sweeping = false

function Scan.IsSweeping()
  return sweeping
end

function Scan.StopSweep()
  sweepToken = sweepToken + 1
  sweeping = false
end

local function CloseWindow()
  local hide = rawget(_G, "HideUIPanel")
  if not hide then return end
  for _, name in ipairs({ "TradeSkillFrame", "CraftFrame", "ProfessionsFrame" }) do
    local panel = rawget(_G, name)
    if panel then ns.Try(hide, panel) end
  end
end

function Scan.Sweep(onDone)
  if sweeping then return false end
  if InCombatLockdown and InCombatLockdown() then return false, "in combat" end
  local skills = Scan.OwnSkills()
  if #skills == 0 then return false, "no professions" end
  local ui = C_TradeSkillUI
  local open = ui and rawget(ui, "OpenTradeSkill")
  local timer = rawget(_G, "C_Timer")
  if not (open and timer and timer.After) then return false, "this client cannot open it" end

  sweepToken = sweepToken + 1
  local token = sweepToken
  local index = 0
  sweeping = true

  local function Step()
    if token ~= sweepToken then return end
    index = index + 1
    local entry = skills[index]
    if not entry then
      sweeping = false
      CloseWindow()
      ns.Fire("LinkProf_SweepDone")
      if onDone then onDone() end
      return
    end
    if not pcall(open, entry.skill) then
      -- Enchanting lives in the craft window, which a spell cast opens.
      local cast = rawget(_G, "CastSpellByName")
      if cast then ns.Try(cast, ns.Data.SkillName(entry.skill)) end
    end
    timer.After(0.9, function()
      if token ~= sweepToken then return end
      Scan.Window()
      timer.After(0.8, function()
        if token ~= sweepToken then return end
        Scan.Window()
        Step()
      end)
    end)
  end

  Step()
  return true
end

-- Fill the books of this character that we have never read, once per login. Off with
-- /lp autoscan off.
local announced = false

function Scan.AutoSweep()
  local settings = ns.DB and ns.DB.settings
  if not settings or settings.autoscan == false then return end
  local guid = ns.PlayerGUID()
  if not guid then return end
  local skills = Scan.OwnSkills()
  local missing = 0
  for i = 1, #skills do
    if not ns.Store.Has(guid, skills[i].skill) then missing = missing + 1 end
  end
  if missing == 0 then return end
  if not announced then
    announced = true
    ns.Print("reading your %d profession(s) once - each window opens for a second", missing)
  end
  Scan.Sweep()
end

ns.On("LinkProf_Ready", function()
  Scan.Skills()
end)

ns.On("PLAYER_ENTERING_WORLD", function()
  Scan.Skills()
  local timer = rawget(_G, "C_Timer")
  if timer and timer.After then
    -- late enough that the profession windows are not fighting the loading screen
    timer.After(6, function() Scan.AutoSweep() end)
  end
end)

ns.On("SKILL_LINES_CHANGED", function()
  Scan.Skills()
end)

ns.On("SPELLS_CHANGED", function()
  Scan.Skills()
end)

ns.On("TRADE_SKILL_SHOW", function()
  Scan.Window()
end)

ns.On("TRADE_SKILL_LIST_UPDATE", function()
  Scan.Window()
end)

ns.On("TRADE_SKILL_CLOSE", function()
  Scan.Skills()
end)

ns.On("CRAFT_SHOW", function()
  Scan.Window()
end)

ns.On("CRAFT_UPDATE", function()
  Scan.Window()
end)

ns.On("CRAFT_CLOSE", function()
  Scan.Skills()
end)

ns.Watch("PLAYER_ENTERING_WORLD")
ns.Watch("SKILL_LINES_CHANGED")
ns.Watch("SPELLS_CHANGED")
ns.Watch("TRADE_SKILL_SHOW")
ns.Watch("TRADE_SKILL_LIST_UPDATE")
ns.Watch("TRADE_SKILL_CLOSE")
ns.Watch("CRAFT_SHOW")
ns.Watch("CRAFT_UPDATE")
ns.Watch("CRAFT_CLOSE")
