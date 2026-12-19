-- Just enough of the client to load the addon: frames, events, the few globals the code
-- touches. Everything here is a stub, so tests exercise our logic, not the client's.

local wow = {}
_G.wow = wow

local now = 1000
wow.now = now
wow.time = function() return now end

wow.clock = function(ms)
  now = now + (ms or 0) / 1000
  wow.now = now
  wow.timers.fire()
end

local listeners = {}
wow.events = listeners

local timers = {}
wow.timers = timers

local function Frame(name)
  local f = {}
  f.shown = true
  f.scripts = {}
  f.events = {}
  f.name = name
  function f:RegisterEvent(e) self.events[e] = true end
  function f:UnregisterAllEvents() self.events = {} end
  function f:RegisterAllEvents() self.all = true end
  function f:SetScript(kind, fn) self.scripts[kind] = fn end
  function f:GetScript(kind) return self.scripts[kind] end
  -- OnHide/OnShow fire the way the client fires them: a handler that is only ever run by
  -- hand is a handler that hides nothing in a test.
  function f:Hide()
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function f:Show()
    self.shown = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  function f:IsShown() return self.shown end
  function f:SetPoint(point, a, b, c, d)
    self.point = { point, a, b, c, d }
    self.points = self.points or {}
    self.points[#self.points + 1] = self.point
  end
  function f:ClearAllPoints() self.points = {} end
  function f:SetSize(w, h) self._w, self._h = w, h end
  function f:SetWidth(w) self._w = w end
  function f:SetAllPoints() end
  function f:SetHeight(h) self._h = h end
  function f:GetWidth() return self._w or 0 end
  function f:GetHeight() return self._h or 0 end
  function f:SetFrameStrata() end
  function f:SetFrameLevel(level) self._level = level end
  function f:GetFrameLevel() return self._level or 1 end
  function f:GetCenter() return self._cx or 0, self._cy or 0 end
  function f:GetEffectiveScale() return self._scale or 1 end
  function f:SetToplevel() end
  function f:SetClampedToScreen() end
  function f:EnableMouse() end
  function f:EnableMouseWheel() end
  function f:SetMovable() end
  function f:RegisterForDrag() end
  function f:SetBackdrop() end
  function f:RegisterForClicks() end
  function f:SetScrollChild() end
  function f:GetVerticalScroll() return self._scroll or 0 end
  function f:SetVerticalScroll(value) self._scroll = value end
  function f:GetVerticalScrollRange() return self._range or 0 end
  function f:SetVerticalScrollRange(value) self._range = value end
  function f:SetBackdropColor() end
  function f:SetBackdropBorderColor() end
  function f:SetAlpha() end
  function f:SetText(t) self.text = t end
  function f:GetText() return self.text or "" end
  function f:SetAutoFocus() end
  function f:SetMaxLetters() end
  function f:ClearFocus() end
  function f:CreateFontString()
    local s = { text = "" }
    function s:SetText(t) self.text = t end
    function s:GetText() return self.text end
    function s:SetTextColor() end
    function s:ClearAllPoints() self.points = {} end
    function s:SetPoint(point, a, b)
      self.points = self.points or {}
      self.points[#self.points + 1] = { point, a, b }
    end
    function s:SetWidth() end
    function s:SetJustifyH() end
    function s:SetWordWrap() end
    function s:Show() self.shown = true end
    function s:Hide() self.shown = false end
    function s:IsShown() return self.shown end
    return s
  end
  function f:CreateTexture()
    local t = {}
    function t:SetSize() end
    function t:ClearAllPoints() self.points = {} end
    function t:SetPoint(point, a, b)
      self.points = self.points or {}
      self.points[#self.points + 1] = { point, a, b }
    end
    function t:SetTexture(v) self.texture = v end
    function t:SetHeight() end
    function t:SetWidth() end
    function t:SetVertexColor() end
    function t:SetAllPoints() end
    function t:SetBlendMode() end
    function t:SetTexCoord(a, b, c, d) self.texCoord = { a, b, c, d } end
    function t:GetTexCoord() return self.texCoord end
    function t:SetShown(v) self.shown = v and true or false end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    function t:IsShown() return self.shown end
    return t
  end
  return f
end
wow.Frame = Frame
wow.frames = {}
local frameCount = 0

-- Named frames land in wow.frames so wow.fire can walk them. Frames survive reset()
-- because the addon registers its event frame once, at load.
function _G.CreateFrame(kind, name, parent, template)
  local f = Frame(name)
  f.kind = kind
  f.parent = parent
  f.template = template
  if parent then
    parent.children = parent.children or {}
    parent.children[#parent.children + 1] = f
  end
  -- The dropdown template hands its frame a Text region, and that region is how a frame
  -- announces it is a dropdown: UIDropDownMenu_SetText writes into it. A stub without it
  -- is a frame that merely looks like one.
  if template == "UIDropDownMenuTemplate" then
    f.Text = f:CreateFontString()
  end
  -- The client's own dropdown widget: the button draws itself, SetupMenu keeps the generator
  -- that builds the rows when it opens, and OverrideText is the text on the button.
  if template == "WowStyle1DropdownTemplate" then
    f.style = "DROPDOWN"
    function f:SetupMenu(generator) self.generator = generator end
    function f:OverrideText(text) self.text = text end
    -- What the client does on click: the generator is called with the menu root, and the
    -- root is what the rows are added to.
    function f:OpenMenu()
      local root = { radios = {} }
      function root:CreateRadio(text, isSelected, onClick, value)
        self.radios[#self.radios + 1] = {
          text = text, isSelected = isSelected, onClick = onClick, value = value,
        }
      end
      self.generator(self, root)
      self.root = root
      return root
    end
  end
  if kind == "GameTooltip" then
    -- A tooltip whose lines come from wow.tooltip[link or spell id]. Item.lua reads the
    -- text regions back by name, exactly like the client lays them out.
    local label = name or "anonTip"
    f.lines = {}
    function f:SetOwner() end
    function f:NumLines() return #self.lines end
    function f:Fill(key)
      local lines = wow.tooltip[key] or {}
      self.lines = lines
      for i = 1, #lines do
        local text = lines[i]
        _G[label .. "TextLeft" .. i] = { GetText = function() return text end }
      end
    end
    function f:SetHyperlink(key) self:Fill(key) end
    function f:SetSpellByID(key) self:Fill(key) end
    -- The client renders an item the cache has never seen; the stub does the same lookup.
    function f:SetItemByID(key) self:Fill(key) end
    return f
  end
  if name then
    wow.frames[name] = f
  elseif kind == "Frame" then
    frameCount = frameCount + 1
    wow.frames["anon" .. frameCount] = f
  end
  return f
end

_G.UIParent = Frame("UIParent")
_G.Minimap = Frame("Minimap")
function _G.Minimap:GetWidth() return 140 end
function _G.Minimap:GetCenter() return 0, 0 end
function _G.Minimap:GetEffectiveScale() return 1 end
wow.recipes = {}
wow.cursor = { x = 0, y = 0 }
_G.GetCursorPosition = function() return wow.cursor.x, wow.cursor.y end
_G.UISpecialFrames = {}
_G.BackdropTemplateMixin = {}
_G.GameFontNormalLarge = {}
_G.GameFontHighlightSmall = {}
_G.GameFontNormal = {}
_G.UIPanelCloseButton = "UIPanelCloseButton"

-- The client's dropdown widget. UIDropDownMenu_AddButton finds its menu through a global,
-- exactly like 3.3.5 does, so the stub has to set the same one.
_G.UIDropDownMenuTemplate = "UIDropDownMenuTemplate"
_G.UIDropDownMenu_CreateInfo = function() return {} end
_G.UIDropDownMenu_Initialize = function(frame, init, style)
  frame.init = init
  frame.style = style
  frame.buttons = {}
  _G.UIDROPDOWNMENU_INIT_MENU = frame
end
_G.UIDropDownMenu_AddButton = function(info)
  local frame = _G.UIDROPDOWNMENU_INIT_MENU
  if not frame or not frame.buttons then return end
  frame.buttons[#frame.buttons + 1] = info
end
_G.UIDropDownMenu_SetWidth = function(frame, width) frame.width = width end
_G.UIDropDownMenu_SetText = function(frame, text) frame.text = text end

_G.GameTooltip = {
  lines = {},
  SetOwner = function(self) self.owner = true end,
  SetHyperlink = function() end,
  Show = function(self) self.shown = true end,
  Hide = function(self) self.shown = false end,
  AddLine = function(self, text) self.lines[#self.lines + 1] = tostring(text) end,
  AddDoubleLine = function(self, left, right)
    self.lines[#self.lines + 1] = tostring(left) .. " | " .. tostring(right)
  end,
}

-- The client's headless tooltip data: what ForeverArtisan reads instead of a tooltip frame.
wow.tooltipInfo = {}
-- The recipe's own tooltip. This is how a client that has never known a recipe still answers
-- for what the food gives: "Use: Increases your Agility by 10 for 15 min."
wow.spellInfo = {}
_G.C_TooltipInfo = {
  GetItemByID = function(itemID) return { lines = wow.tooltipInfo[itemID] or {} } end,
  GetHyperlink = function(link) return { lines = wow.tooltipInfo[link] or {} } end,
  GetSpellByID = function(spellID) return { lines = wow.spellInfo[spellID] or {} } end,
  GetCraftSpell = function(recipeID) return { lines = wow.spellInfo[recipeID] or {} } end,
}

_G.DEFAULT_CHAT_FRAME = {
  messages = {},
  AddMessage = function(self, msg) self.messages[#self.messages + 1] = msg end,
}

_G.ChatFrame_AddMessageEventFilter = function() end

_G.time = function() return now end
_G.C_Timer = {
  After = function(delay, callback)
    timers[#timers + 1] = { at = now + delay, callback = callback }
  end,
}

function timers.fire()
  local ran = true
  while ran do
    ran = false
    for i = 1, #timers do
      local timer = timers[i]
      if timer and timer.at <= now then
        timers[i] = nil
        ran = true
        timer.callback()
      end
    end
  end
end

-- Event plumbing: Fire(event, ...) calls every frame registered for it.
function wow.fire(event, ...)
  for _, frame in pairs(wow.frames) do
    if frame.events and frame.events[event] and frame.scripts.OnEvent then
      frame.scripts.OnEvent(frame, event, ...)
    end
  end
end

-- The client API surface the addon reads.
_G.GetTime = function() return now end
_G.GetServerTime = function() return now end
_G.UnitName = function() return "Tester", nil end
_G.UnitGUID = function() return "Player-1-00000001" end
_G.GetRealmName = function() return "TestRealm" end
_G.GetNormalizedRealmName = function() return "TestRealm" end
_G.GetLocale = function() return "enUS" end
_G.GetBuildInfo = function() return "1.0.0", "16001" end
_G.IsInGuild = function() return true end
_G.IsInRaid = function() return false end
_G.IsInGroup = function() return false end
_G.GetNumGroupMembers = function() return 0 end
_G.GetRaidNumMembers = function() return 0 end
_G.GetNumRaidMembers = function() return 0 end
_G.GetNumPartyMembers = function() return 0 end
_G.GetRaidRosterInfo = function() end
_G.UnitIsUnit = function() return false end
_G.UnitIsConnected = function() return true end
_G.UnitIsAFK = function() return false end
_G.UnitIsDND = function() return false end
_G.UnitLevel = function() return 60 end
_G.GetGuildRosterMOTD = function() return "" end
_G.SendAddonMessage = function() end
_G.GetChannelName = function() return "" end
_G.GetChannelList = function() return {} end
_G.IsTradeSkillLinked = function() return false, nil end
_G.GetTradeSkillLine = function() return "" end
-- Holes are real: a profession the character lacks is nil, so the list cannot be ipairs'd.
_G.GetProfessions = function()
  local p = wow.professions or {}
  return p[1], p[2], p[3], p[4], p[5], p[6]
end
_G.GetProfessionInfo = function(index)
  local info = (wow.professionInfo or {})[index]
  if not info then return nil end
  return info[1], info[2], info[3], info[4], info[5], info[6], info[7]
end
_G.GetProfessionSkillLine = function() return nil end
_G.GetSpellInfo = function() return nil end
_G.GetItemInfo = function() return nil end
_G.hooksecurefunc = function() end
_G.SlashCmdList = {}
_G.C_TradeSkillUI = nil

-- Client data for the item/filter tests: what a recipe makes, and what that item is.
wow.tooltip = {}
wow.items = {}
-- GUID -> { name, realm }: what the client knows about a player it has met.
wow.playerInfo = {}
wow.schematics = {}
wow.categories = {}
wow.recipeItem = {}
wow.spells = {}

function wow.installClientData()
  _G.C_TradeSkillUI = _G.C_TradeSkillUI or {}
  _G.C_TradeSkillUI.GetRecipeOutputItemData = function(recipeID)
    local itemID = wow.recipeItem[recipeID]
    if not itemID then return nil end
    return { itemID = itemID }
  end
  _G.GetItemInfo = function(itemID)
    local item = wow.items[itemID]
    if not item then return nil end
    return item.name, item.link, item.quality, item.ilvl, item.req,
      item.class, item.sub, item.stack, item.loc, item.texture, item.sellPrice
  end
  -- The client answers class and subclass by id, without the item being cached. The order
  -- is the one the client documents: id, type, subtype, equipLoc, icon, classID, subclassID.
  _G.GetItemInfoInstant = function(itemID)
    local item = wow.items[itemID]
    if not item then return nil end
    return itemID, item.type, item.sub, item.loc, item.texture,
      item.classID, item.subclassID
  end
  local CLASS_NAMES = {
    [0] = "Consumable", [1] = "Container", [2] = "Weapon", [3] = "Gem",
    [4] = "Armor", [5] = "Reagent", [7] = "Miscellaneous", [16] = "Glyph",
  }
  local SUB_NAMES = {
    [0] = { [1] = "Potion", [2] = "Elixir", [3] = "Flask", [5] = "Food & Drink",
            [6] = "Item Enhancement", [7] = "Bandage" },
    [2] = { [1] = "Axe", [4] = "Swords", [7] = "Daggers" },
    [3] = { [1] = "Meta", [2] = "Blue", [3] = "Red", [6] = "Meta" },
    [4] = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" },
    [16] = { [1] = "Warrior", [2] = "Paladin", [8] = "Mage" },
  }
  _G.GetItemClassInfo = function(classID)
    return CLASS_NAMES[classID]
  end
  _G.GetItemSubClassInfo = function(classID, subclassID)
    return (SUB_NAMES[classID] or {})[subclassID]
  end
  _G.GetSpellInfo = function(spellID)
    return wow.spells[spellID]
  end
  -- Starting a whisper is how a character in the column is reached.
  _G.ChatFrame_SendTell = function(name) wow.told = name end

  -- The client names a player from their GUID, for anyone it has met - the only way a
  -- stranger's name is known when no chat message carried it.
  _G.GetPlayerInfoByGUID = function(guid)
    local player = wow.playerInfo[guid]
    if not player then return nil end
    return nil, nil, nil, nil, nil, nil, player.name, player.realm
  end

  -- Who the player knows: the column groups characters by these. IsInGuild is left to the
  -- base stubs - it decides the sync channel, and the grouping reads the roster instead.
  _G.GetNumGuildMembers = function() return #(wow.guild or {}) end
  _G.GetGuildRosterInfo = function(index) return (wow.guild or {})[index] end
  _G.GetNumFriends = function() return #(wow.friends or {}) end
  _G.GetFriendInfo = function(index) return (wow.friends or {})[index] end

  -- The trade skill API is what names a recipe in the client: a recipe id is not a spell
  -- id, so GetSpellInfo knows nothing about it.
  _G.C_TradeSkillUI.GetRecipeInfo = function(recipeID)
    local recipe = wow.recipes[recipeID]
    if not recipe then return nil end
    return { name = recipe.name, icon = recipe.icon, quality = recipe.quality,
      categoryID = recipe.categoryID }
  end
  -- What the recipe does, in the client's words: the enchant's effect, the food's buff.
  _G.C_TradeSkillUI.GetRecipeDescription = function(recipeID)
    return (wow.descriptions or {})[recipeID]
  end
  -- The client's category names are the profession window's own section headers.
  _G.C_TradeSkillUI.GetCategoryInfo = function(categoryID)
    local name = wow.categories[categoryID]
    if not name then return nil end
    return { name = name }
  end
  -- The schematic is what the profession window draws its reagent list from, and it answers
  -- by recipe id: no window has to be open, and the shape is the client's own
  -- { reagentSlotSchematics = { { quantityRequired, reagents = { { itemID } } } } }.
  _G.C_TradeSkillUI.GetRecipeSchematic = function(recipeID)
    return wow.schematics[recipeID]
  end
end

function wow.reset()
  listeners = {}
  wow.events = listeners
  -- Clear in place: the table carries the fire() method.
  for i = #timers, 1, -1 do timers[i] = nil end
  now = 1000
  wow.now = now
  DEFAULT_CHAT_FRAME.messages = {}
  _G.LinkProfDB = nil
  for key in pairs(wow.tooltip) do wow.tooltip[key] = nil end
  _G.GameTooltip.lines = {}
  _G.GetSellValue = nil
  for key in pairs(wow.items) do wow.items[key] = nil end
  for key in pairs(wow.recipeItem) do wow.recipeItem[key] = nil end
  for key in pairs(wow.spells) do wow.spells[key] = nil end
  for key in pairs(wow.recipes) do wow.recipes[key] = nil end
  for key in pairs(wow.schematics) do wow.schematics[key] = nil end
  for key in pairs(wow.categories) do wow.categories[key] = nil end
  wow.guild, wow.friends = nil, nil
  for key in pairs(wow.playerInfo) do wow.playerInfo[key] = nil end
  wow.descriptions = {}
  wow.tooltipInfo = {}
  wow.spellInfo = {}
  wow.told = nil
  -- The character's professions leak between tests otherwise: a test that sets them and
  -- fires SKILL_LINES_CHANGED leaves a rank-only book behind for every later test.
  wow.professions = nil
  wow.professionInfo = nil
end

return wow
