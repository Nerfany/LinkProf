-- The window: a books column on the left, filters along the top, the recipe list underneath.
--
-- Blizzard's own profession window is not reachable for another player's book (see README),
-- so this rebuilds the part that matters: a heading per group with a +/- toggle, the same
-- rows underneath, and filters that narrow the list instead of replacing it.

local _, ns = ...

local UI = {}
ns.UI = UI

local WIDTH = 470             -- the recipe list, not counting the books column
local SIDEBAR = 190
local FRAME_WIDTH = WIDTH + SIDEBAR
local HEIGHT = 540
local ROW_HEIGHT = 20
local TITLE = "LinkProf"
local BORDER = { 0.6, 0.45, 0.1, 1 }

local frame, widgets, state, Build, SidebarDraw, UpdateThumb, ShowMenu, CloseMenu
local sideScroll, sideContent
local sideRows, sideTerm, sideApplied = {}, nil, nil
local SIDE_ROW = 18
local controls = {}
local menu, menuButtons, menuCount = nil, {}, 0

local ARMOR_ORDER = { "Cloth", "Leather", "Mail", "Plate" }
local SLOT_ORDER = {
  "INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_CHEST",
  "INVTYPE_WAIST", "INVTYPE_LEGS", "INVTYPE_FEET", "INVTYPE_WRIST", "INVTYPE_HAND",
  "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_CLOAK", "INVTYPE_WEAPON",
  "INVTYPE_SHIELD", "INVTYPE_HOLDABLE", "INVTYPE_RANGED", "INVTYPE_RELIC",
}

local filter = { search = "", category = nil, armor = nil, slot = nil }
UI.filter = filter

-- Filtering and grouping ----------------------------------------------------

local function Rank(list, value)
  for i = 1, #list do
    if list[i] == value then return i end
  end
  return #list + 1
end

-- The client's own word for a slot when it has one. A token it does not know must never be
-- shown: "INVTYPE_NON_EQUIP_IGNORE" is an internal name, not a slot.
local function SlotText(loc)
  if not loc then return nil end
  local name = rawget(_G, loc)
  if type(name) == "string" and name ~= "" and name ~= loc then return name end
  return ns.Item.SLOTS[loc]
end

-- The group a recipe belongs to, in the terms the profession uses: the client's subclass
-- word alone ("Plate", "Potion", "Elixir", "Explosives"), which is exactly what the native
-- window prints on its collapsible headers. An enchant has no real output item (only the
-- vellum it is sold on), so its slot comes out of the recipe name.
local categoryCache = {}
local CategoryKeyUncached
-- Starts a whisper to a character; defined below, but the window's own widgets need it.
local Tell

-- The client's own category for a recipe, by id. This is the word the profession window
-- prints on its own collapsible headers - cooking's "Agility Food", "Stamina Food",
-- "Camping" - so using it is not a guess about what a food does, it is the client's answer.
local function ClientCategory(recipeID)
  return ns.Item.ClientCategory(recipeID)
end

-- The header the window printed above this recipe when its book was scanned. That is where
-- cooking's "Agility Food" comes from: the client only answers by id while a window is open,
-- so the word has to be captured then and kept with the recipe.
local function RecordedCategory(recipeID)
  local record = ns.Item.Cached(recipeID)
  local group = type(record) == "table" and record.g or nil
  if type(group) == "string" and group ~= "" then return group end
  return nil
end

-- Cooking's sections are named after the stat a food gives, and the recipe's own
-- description is where that word lives ("Use: Increases your Agility by 10 for 15 min.").
-- A book captured from a chat link carries ids only, but once anything has scanned that
-- recipe its description is in the shared cache and the section can be read out of it.
local STAT_SECTIONS = {
  { "attack power", "Attack Power Food" },
  { "spell power", "Spell Power Food" },
  { "agility", "Agility Food" },
  { "strength", "Strength Food" },
  { "stamina", "Stamina Food" },
  { "spirit", "Spirit Food" },
  { "intellect", "Intellect Food" },
  { "healing", "Healing Food" },
  { "health", "Health Food" },
  { "mana", "Mana Food" },
}

local function StatSection(desc)
  if type(desc) ~= "string" or desc == "" then return nil end
  local lower = desc:lower()
  for _, pair in ipairs(STAT_SECTIONS) do
    if lower:find(pair[1], 1, true) then return pair[2] end
  end
  return nil
end

-- The skill line of the book being laid out is passed in, never read from state: the
-- layout is built before state is replaced, so state.skill is still the previous book's -
-- that is how cooking's sections ended up in Enchanting's filter.
local function CategoryKey(recipeID, skill)
  local item = ns.Item.For(recipeID)
  local record = ns.Item.Cached(recipeID)
  skill = skill or (state and state.skill)
  local cached = categoryCache[recipeID]
  -- Tied to the entry object, to the recorded details and to the skill line: a reloaded save
  -- file gives new entries, a book that arrives later can bring the window's header with it,
  -- and the same recipe id can be laid out under a different profession's book.
  if cached and cached.item == item and cached.record == record and cached.skill == skill then
    return cached.key
  end
  local key = CategoryKeyUncached(recipeID, item, skill)
  categoryCache[recipeID] = { item = item, record = record, skill = skill, key = key }
  return key
end

CategoryKeyUncached = function(recipeID, item, skill)
  local skillID = skill or (state and state.skill) or (state and state.book and state.book.skill)
  local skillName = skillID and ns.Data.SkillName(skillID)
  -- The header the window printed when its book was scanned: it is what the native window
  -- shows, and it is the only source that separates cooking by what a food gives you.
  local recorded = RecordedCategory(recipeID)
  if recorded then return recorded end
  -- Cooking's sections are named after the stat a food gives, and the word lives in the
  -- food's own tooltip or the recipe's description. Cooking only: an enchanting oil's
  -- tooltip says "mana" and a vellum's says "Intellect", and neither is a food. With no
  -- skill at all - a search across every book - the old behaviour stands and any stat word
  -- counts, because there is no profession to tell them apart by.
  local cooking = skillID == 185
  local foodSub = ns.Item.SubClassName(0, 5) or "Food & Drink"
  local foodItem = item and item.sub == foodSub
  if not skillID and foodItem then cooking = true end
  if cooking or not skillID then
    local details = ns.Item.Details(recipeID, state and state.book and state.book.meta)
    local section = (item and item.section) or StatSection(details and details.desc)
    -- The recipe's own tooltip is consulted for cooking only: a vellum's tooltip says
    -- "Intellect" and an oil's says "mana", and with no skill to tell them apart that
    -- would file both under a food section.
    if not section and cooking then section = StatSection(ns.Item.StatText(recipeID)) end
    if section then return section end
  end
  -- The client's category by id, when a window is open on it. A category that just repeats
  -- the profession is not a section, so it falls through to the item-based split.
  local client = ClientCategory(recipeID)
  if client and client ~= skillName then return client end
  local name = (item and item.name) or ns.Item.RecipeName(recipeID)
  local enchant = name and name:match("^Enchant%s+(%a+)%s*%-")
  if enchant and (not item or item.nonEquip) then return "Enchant " .. enchant end
  -- Asked by id, so this is the client's own word for the subclass - "Plate", "Potion",
  -- "Swords" - the same word the profession window's own filter shows, in the client's
  -- language. No string matching, and no guessing which plural a weapon uses.
  -- "Food & Drink" is the consumable subclass the client files oils and vellums under too,
  -- so it is only a category for cooking - and for a book with no skill to tell them apart.
  local skipFood = skillID and skillID ~= 185
  local sub = item and ns.Item.SubClassName(item.classID, item.subclassID)
  if sub and not (skipFood and sub == foodSub) then return sub end
  if item and item.sub and item.sub ~= "" and item.sub ~= item.type
    and not (skipFood and item.sub == foodSub) then
    return item.sub
  end
  if item and item.type and item.type ~= "" then return item.type end
  if not name then return nil end
  if enchant then return "Enchant " .. enchant end
  local prefix = name:match("^(.-)%s+%-%s+")
  if prefix and prefix ~= "" and #prefix <= 24 then return prefix end
  return nil
end
UI.CategoryKey = CategoryKey

-- Which values this book actually offers. Built from the whole book, never from the
-- filtered rows, so picking one value cannot empty another dropdown.
local function Options(ids, skill)
  local armor, armorSeen = {}, {}
  local slot, slotSeen = {}, {}
  local categories, seen = {}, {}
  for _, recipeID in ipairs(ids) do
    local item = ns.Item.For(recipeID)
    local key = CategoryKey(recipeID, skill) or "Other"
    if item then
      if item.armor and not armorSeen[item.armor] then
        armorSeen[item.armor] = true
        armor[#armor + 1] = item.armor
      end
      if item.loc and not slotSeen[item.loc] then
        slotSeen[item.loc] = true
        slot[#slot + 1] = item.loc
      end
    end
    if not seen[key] then
      seen[key] = true
      categories[#categories + 1] = key
    end
  end
  table.sort(armor, function(a, b) return Rank(ARMOR_ORDER, a) < Rank(ARMOR_ORDER, b) end)
  table.sort(slot, function(a, b) return Rank(SLOT_ORDER, a) < Rank(SLOT_ORDER, b) end)
  return { armor = armor, slot = slot, categories = categories }
end

UI.Options = Options
UI.ShowMenu = function(...) return ShowMenu(...) end
UI.CloseMenu = function() CloseMenu() end

local function Present(list, value)
  for i = 1, #list do
    if list[i] == value then return true end
  end
  return false
end

-- Does this recipe survive the filter?
--
-- A row is only dropped when the client says it does not match. When there is no data at
-- all - a recipe the client has never resolved - the row is kept, because a filter that
-- silently hides things is worse than one that shows a little extra.
function UI.Matches(recipeID, f, skill)
  f = f or filter
  local item = ns.Item.For(recipeID)
  if f.armor and item and item.armor ~= f.armor then return false end
  if f.slot and item and item.loc ~= f.slot then return false end
  if f.category and (CategoryKey(recipeID, skill) or "Other") ~= f.category then return false end
  if f.search and f.search ~= "" then
    local text = ns.Item.Search(recipeID)
    -- The section a recipe is filed under is part of what it is: searching "agility" finds
    -- everything under Agility Food, even a food whose name never says the word.
    local key = CategoryKey(recipeID, skill)
    if key then text = text .. " " .. key:lower() end
    -- Every word must appear, in any order: "mighty str" finds the elixir.
    for word in f.search:gmatch("%S+") do
      if not text:find(word, 1, true) then return false end
    end
  end
  return true
end

-- The list as it will be drawn: a heading per group, then its rows. Pure, so the tests can
-- check the shape without a client.
function UI.Layout(ids, f, collapsed, skill)
  collapsed = collapsed or {}
  local out, groups = {}, {}
  for _, recipeID in ipairs(ids) do
    if UI.Matches(recipeID, f, skill) then
      local key = CategoryKey(recipeID, skill) or "Other"
      local group = groups[key]
      if not group then
        group = {
          header = true, key = key, text = key, count = 0,
          collapsed = collapsed[key] == true,
        }
        groups[key] = group
        out[#out + 1] = group
      end
      group.count = group.count + 1
      if not group.collapsed then out[#out + 1] = { recipeID = recipeID } end
    end
  end
  return out
end

local function FilterSummary()
  local parts = {}
  if filter.category then parts[#parts + 1] = filter.category end
  if filter.armor then parts[#parts + 1] = filter.armor end
  if filter.slot then parts[#parts + 1] = SlotText(filter.slot) or filter.slot end
  if filter.search and filter.search ~= "" then
    parts[#parts + 1] = '"' .. filter.search .. '"'
  end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

-- Widgets -------------------------------------------------------------------

-- Solid fill, whichever way this client spells it. SetColorTexture is the modern call;
-- 3.3.5 only has SetTexture(r, g, b, a). If both fail the caller falls back to a texture
-- file, which every client has.
local function Solid(texture, r, g, b, a)
  if texture.SetColorTexture then
    if pcall(texture.SetColorTexture, texture, r, g, b, a) then return true end
  end
  return pcall(texture.SetTexture, texture, r, g, b, a)
end

-- Modern clients only give a frame SetBackdrop when it was created with this template.
local function BackdropTemplate()
  if rawget(_G, "BackdropTemplateMixin") then return "BackdropTemplate" end
  return nil
end

local function Fill(parent, r, g, b, a)
  local texture = parent:CreateTexture(nil, "BACKGROUND")
  texture:SetAllPoints(parent)
  if not Solid(texture, r, g, b, a) then
    texture:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
    texture:SetVertexColor(r, g, b, a)
  end
  return texture
end

local function MakeLabel(parent, template, text, x, y)
  local label = parent:CreateFontString(nil, "OVERLAY", template)
  label:SetPoint("TOPLEFT", x, y)
  label:SetText(text or "")
  return label
end

local function MakeButton(parent, name, text, width)
  local button = ns.Try(CreateFrame, "Button", name, parent, "UIPanelButtonTemplate")
  if not button then return nil end
  button:SetWidth(width or 56)
  button:SetHeight(18)
  button:SetText(text)
  return button
end

-- A select box: the client's own dropdown. DropdownButton with WowStyle1DropdownTemplate
-- is the widget this client ships and the one every modern addon here uses - Happy Camper's
-- language picker is exactly this, which is the look that was asked for. The button draws
-- itself, SetupMenu builds the rows, OverrideText shows the current value: nothing below
-- draws a box or a list by hand unless the client refuses the template outright.
-- Every search box gets one: hidden until there is something to clear, inside the box at
-- the right end, and it drops focus so the caret is not left blinking in an empty box.
local function AddClearButton(box)
  if not box then return nil end
  local clear = ns.Try(CreateFrame, "Button", nil, box)
  if not clear then return nil end
  clear:SetWidth(12)
  clear:SetHeight(12)
  clear:SetPoint("RIGHT", -4, 0)
  local glyph = clear:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  glyph:SetPoint("CENTER", 0, 0)
  glyph:SetText("\195\151")
  glyph:SetTextColor(0.55, 0.55, 0.55)
  clear:SetScript("OnEnter", function() glyph:SetTextColor(1, 1, 1) end)
  clear:SetScript("OnLeave", function() glyph:SetTextColor(0.55, 0.55, 0.55) end)
  clear:SetScript("OnClick", function()
    box:SetText("")
    box:ClearFocus()
  end)
  clear:Hide()
  clear.update = function(text)
    if text and text ~= "" then clear:Show() else clear:Hide() end
  end
  return clear
end

local function Select(parent, name, x, y, width, entries, current, setter)
  local dd = ns.Try(CreateFrame, "DropdownButton", name, parent, "WowStyle1DropdownTemplate")
  if dd and dd.SetupMenu then
    dd:SetWidth(width)
    -- Every control on a filter row is 22 tall, so the rows line up: the template's own
    -- height is taller than an edit box and left the dropdowns sitting lower than Search.
    dd:SetHeight(22)
    dd:SetPoint("TOPLEFT", x, y)
    dd.label = function(value)
      if dd.OverrideText then dd:OverrideText(tostring(value)) end
    end
    dd:SetupMenu(function(_, root)
      if not (root and root.CreateRadio) then return end
      for _, entry in ipairs(entries()) do
        -- Lua 5.1 reuses the loop variable, so every row needs its own copy of the pair or
        -- all of them end up pointing at the last entry.
        local text, value = entry.text, entry.value
        root:CreateRadio(text,
          -- current() is the text on the button, which is what the row marks.
          function() return current() == text end,
          function()
            setter(value)
            dd.label(current())
          end,
          value)
      end
    end)
    dd.label(current())
    dd.native = true
    return dd
  end

  -- The fallback: a flat bar with the current value on the left and an arrow on the right,
  -- which is what a select box looks like, instead of a red panel button.
  local box = ns.Try(CreateFrame, "Button", name, parent, BackdropTemplate())
  if not box then return nil end
  box:SetWidth(width)
  box:SetHeight(22)
  box:SetPoint("TOPLEFT", x, y)
  if box.SetBackdrop then
    box:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 10,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    box:SetBackdropColor(0.03, 0.03, 0.04, 0.9)
    if box.SetBackdropBorderColor then
      box:SetBackdropBorderColor(0.55, 0.45, 0.2, 1)
    end
  else
    Fill(box, 0.03, 0.03, 0.04, 0.9)
  end

  local text = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", 6, 0)
  text:SetJustifyH("LEFT")
  text:SetTextColor(1, 1, 1)

  -- The whole bar lights up on hover, which is what makes a flat box read as a control.
  local hover = box:CreateTexture(nil, "HIGHLIGHT")
  hover:SetTexture("Interface\\Buttons\\WHITE8X8")
  hover:SetBlendMode("ADD")
  hover:SetVertexColor(0.25, 0.2, 0.1, 1)
  hover:SetAllPoints(box)

  local arrow = box:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
  arrow:SetWidth(12)
  arrow:SetHeight(12)
  arrow:SetPoint("RIGHT", -5, 0)

  box.label = function(value) text:SetText(tostring(value)) end
  box.label(current())
  box.native = false
  box:SetScript("OnClick", function()
    -- Same toggle: the box that opened the menu closes it.
    if menu and menu.IsShown and menu:IsShown() and menu.anchor == box then
      CloseMenu()
      return
    end
    ShowMenu(box, entries(), function(value)
      setter(value)
      box.label(current())
    end, current)
  end)
  return box
end

-- D.FILTERS says which filters a profession has at all; absent means all four.
local function Allowed(skill, name)
  local policy = ns.Data.FILTERS and ns.Data.FILTERS[skill]
  if not policy then return true end
  return policy[name] ~= false
end

local function OptionsOf()
  return (state and state.options) or { armor = {}, slot = {}, categories = {} }
end

local function SyncButtons()
  local skill = state and state.skill
  local options = OptionsOf()
  if controls.armor then controls.armor.label(filter.armor or "All armor") end
  if controls.slot then controls.slot.label(SlotText(filter.slot) or "All slots") end
  if controls.category then controls.category.label(filter.category or "All categories") end
  -- A filter is offered when the profession has that dimension at all (D.FILTERS, read off
  -- the client's own addons) and when this book has at least two values to choose between.
  -- One value is not a filter: it can only be picked or unpicked, and both leave the list
  -- as it was.
  local function Offer(control, count)
    if not control then return end
    if (count or 0) >= 2 then control:Show() else control:Hide() end
  end
  Offer(controls.armor, Allowed(skill, "armor") and #options.armor or 0)
  Offer(controls.slot, Allowed(skill, "slot") and #options.slot or 0)
  Offer(controls.category, #options.categories)

  -- Flow the visible controls left to right, wrapping, with Reset last. Placing them at fixed
  -- coordinates left Reset stranded on a row of its own whenever a profession hid the two
  -- filters that would have shared it, which is every Enchanting book.
  local WIDTHS = { search = 166, category = 110, armor = 90, slot = 100, reset = 56 }
  local limit = WIDTH - 24
  local x, y = 0, -72
  local function Next(width)
    if x + width > limit then x, y = 0, y - 30 end
    local at = SIDEBAR + 12 + x
    x = x + width + 8
    return at, y
  end
  local function Move(control, width)
    if not control or not control.IsShown or not control:IsShown() then return end
    local at, rowY = Next(width)
    control:ClearAllPoints()
    control:SetPoint("TOPLEFT", at, rowY)
  end

  local at, rowY = Next(WIDTHS.search)
  if controls.searchLabel then
    controls.searchLabel:ClearAllPoints()
    controls.searchLabel:SetPoint("TOPLEFT", at, rowY - 5)
  end
  if controls.search then
    controls.search:ClearAllPoints()
    controls.search:SetPoint("TOPLEFT", at + 46, rowY)
  end
  Move(controls.category, WIDTHS.category)
  Move(controls.armor, WIDTHS.armor)
  Move(controls.slot, WIDTHS.slot)
  Move(controls.reset, WIDTHS.reset)

  controls.armorCount = #options.armor
  controls.slotCount = #options.slot
  controls.categoryCount = #options.categories
end

local function ValueEntries(prefix, values, text)
  local entries = { { value = "all", text = prefix } }
  for _, value in ipairs(values) do
    entries[#entries + 1] = { value = value, text = text and text(value) or value }
  end
  return entries
end

-- One popup, rebuilt on open. Buttons are pooled so opening a menu allocates nothing.
ShowMenu = function(anchor, entries, onPick, current)
  if not menu then
    menu = ns.Try(CreateFrame, "Frame", "LinkProfMenu", UIParent)
    if not menu then return end
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetWidth(170)
    menu:EnableMouse(true)
    menu:Hide()
    -- Escape closes it, the way the client closes its own panels. A full-screen click
    -- catcher was tried here and it is the wrong tool: it sits above the window, so it eats
    -- every click on the screen - and because it closed through a local that is not declared
    -- yet at this point, its handler errored and the catcher stayed up for good.
    local special = rawget(_G, "UISpecialFrames")
    if type(special) == "table" then
      local found = false
      for _, name in ipairs(special) do
        if name == "LinkProfMenu" then found = true end
      end
      if not found then table.insert(special, "LinkProfMenu") end
    end
    -- A click anywhere else closes the list, which is what a select box does. The catcher
    -- sits one frame level below the menu so the rows stay clickable, and it hides itself
    -- from the menu's OnHide, so the two can never disagree about being up.
    local catcher = ns.Try(CreateFrame, "Frame", "LinkProfMenuCatcher", UIParent)
    if catcher then
      catcher:SetAllPoints(UIParent)
      catcher:SetFrameStrata("FULLSCREEN_DIALOG")
      catcher:SetFrameLevel(1)
      catcher:EnableMouse(true)
      catcher:Hide()
      catcher:SetScript("OnMouseDown", function() menu:Hide() end)
      menu.catcher = catcher
      menu:SetFrameLevel(2)
      menu:SetScript("OnHide", function() catcher:Hide() end)
    end
    Fill(menu, 0, 0, 0, 0.95)
    if menu.SetBackdrop then
      menu:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
      })
      if menu.SetBackdropBorderColor then
        menu:SetBackdropBorderColor(BORDER[1], BORDER[2], BORDER[3], 1)
      end
    end
  end

  local selected = current and current() or nil
  for i, entry in ipairs(entries) do
    local row = menuButtons[i]
    if not row then
      -- A menu row, the way the client's own dropdowns draw one: a highlight over the whole
      -- row on hover, a check column on the left, small highlight text. Not a panel button.
      row = ns.Try(CreateFrame, "Button", "LinkProfMenuButton" .. i, menu)
      if not row then return end
      row:SetWidth(164)
      row:SetHeight(20)
      row:SetPoint("TOPLEFT", 3, -3 - (i - 1) * 20)
      local hover = row:CreateTexture(nil, "HIGHLIGHT")
      hover:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
      hover:SetBlendMode("ADD")
      hover:SetAllPoints(row)
      -- The circle a native dropdown shows next to the chosen entry, not a tick: the
      -- UI-RadioButton sheet holds both states side by side in its top row.
      local check = row:CreateTexture(nil, "ARTWORK")
      check:SetTexture("Interface\\Buttons\\UI-RadioButton")
      check:SetWidth(16)
      check:SetHeight(16)
      check:SetPoint("LEFT", 3, 0)
      check:SetTexCoord(0, 0.25, 0, 0.5)
      row.check = check
      local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      label:SetPoint("LEFT", 20, 0)
      label:SetJustifyH("LEFT")
      row.label = label
      menuButtons[i] = row
    end
    row.label:SetText(entry.text)
    local chosen = selected ~= nil and entry.value == selected
    if chosen then
      row.check:SetTexCoord(0.25, 0.5, 0, 0.5)
      row.label:SetTextColor(1, 0.82, 0.4)
    else
      row.check:SetTexCoord(0, 0.25, 0, 0.5)
      row.label:SetTextColor(1, 1, 1)
    end
    row.check:SetShown(true)
    row:SetScript("OnClick", function()
      menu:Hide()
      onPick(entry.value)
    end)
    row:Show()
  end
  for i = #entries + 1, menuCount do menuButtons[i]:Hide() end
  menuCount = #entries

  menu:SetHeight(menuCount * 20 + 6)
  menu:ClearAllPoints()

  -- Below the button, which is where a select box puts its list. When the list would run
  -- off the bottom of the screen it opens upward instead; a menu half off screen is worse
  -- than one on the unexpected side.
  local above = false
  local screen = rawget(_G, "UIParent")
  if anchor.GetBottom and screen and screen.GetHeight then
    local bottom = anchor:GetBottom()
    local height = screen:GetHeight()
    if type(bottom) == "number" and type(height) == "number" then
      above = bottom - menuCount * 20 - 6 < 0
    end
  end
  if above then
    menu:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2)
  else
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  end
  menu.anchor = anchor
  if menu.catcher then menu.catcher:Show() end
  menu:Show()
end

CloseMenu = function()
  if menu then menu:Hide() end
end

-- Collapsed groups, per profession, kept in the saved variables so they survive a logout.
local function Collapsed(skill)
  skill = skill or 0
  local db = ns.DB or ns.InitDB()
  db.collapsed = type(db.collapsed) == "table" and db.collapsed or {}
  local list = db.collapsed[skill]
  if type(list) ~= "table" then
    list = {}
    db.collapsed[skill] = list
  end
  return list
end

-- Scrolling -----------------------------------------------------------------

-- A scroll frame with a thin thumb on its right edge and the mouse wheel wired up. The
-- client's UIPanelScrollFrameTemplate draws a scrollbar whose arrows and track do not fit
-- a panel this narrow, so the thumb is drawn by hand.
-- How far the view can travel, and how tall the thumb is in that travel.
local function ScrollMetrics(scroll)
  local contentH = (scroll.child and scroll.child:GetHeight()) or 0
  local viewH = scroll:GetHeight() or 0
  local range = math.max(0, contentH - viewH)
  local thumbH = 0
  if range > 0 then
    thumbH = math.max(18, viewH * viewH / contentH)
    if thumbH > viewH then thumbH = viewH end
  end
  return range, thumbH, viewH
end

UpdateThumb = function(scroll)
  if not (scroll and scroll.thumb) then return end
  local range, thumbH, viewH = ScrollMetrics(scroll)
  if range <= 0 then
    scroll.thumb:Hide()
    return
  end
  scroll.thumb:Show()
  scroll.thumb:SetHeight(thumbH)
  local offset = (scroll.GetVerticalScroll and scroll:GetVerticalScroll()) or 0
  if offset < 0 then offset = 0 elseif offset > range then offset = range end
  scroll.thumb:ClearAllPoints()
  scroll.thumb:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 4,
    -math.floor((offset / range) * (viewH - thumbH)))
end

local function ScrollArea(parent, name)
  local scroll = ns.Try(CreateFrame, "ScrollFrame", name, parent)
  if not scroll then return nil end
  local content = ns.Try(CreateFrame, "Frame", name .. "Content", scroll)
  if not content then return nil end
  if scroll.SetScrollChild then scroll:SetScrollChild(content) end
  scroll.child = content

  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local contentH = (self.child and self.child:GetHeight()) or 0
    local viewH = self:GetHeight() or 0
    local range = contentH - viewH
    if range < 0 then range = 0 end
    local top = ((self.GetVerticalScroll and self:GetVerticalScroll()) or 0)
      - delta * ROW_HEIGHT * 3
    if top < 0 then top = 0 end
    if top > range then top = range end
    if self.SetVerticalScroll then self:SetVerticalScroll(top) end
    UpdateThumb(self)
    if self.onScroll then self.onScroll() end
  end)

  local track = scroll:CreateTexture(nil, "BACKGROUND")
  track:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 4, 0)
  track:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 4, 0)
  track:SetWidth(8)
  if not Solid(track, 0, 0, 0, 0.55) then
    track:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
    track:SetVertexColor(0, 0, 0, 0.55)
  end

  -- A button, not a texture: the thumb has to be draggable, and only a frame takes mouse
  -- input. The visible part is a texture inside it.
  local thumb = ns.Try(CreateFrame, "Button", nil, scroll)
  if not thumb then return nil end
  thumb:SetWidth(8)
  thumb:RegisterForDrag("LeftButton")
  -- Where the cursor is, measured down from the top of the view. Both handlers need it.
  local function CursorFromTop()
    local cursor = rawget(_G, "GetCursorPosition")
    if not (cursor and scroll.GetCenter) then return nil end
    local _, y = cursor()
    if not y then return nil end
    local scale = (scroll.GetEffectiveScale and scroll:GetEffectiveScale()) or 1
    if scale == 0 then scale = 1 end
    local _, cy = scroll:GetCenter()
    if not cy then return nil end
    return ((scroll:GetHeight() or 0) / 2) - ((y / scale) - cy)
  end

  thumb:SetScript("OnDragStart", function(self)
    local range, thumbH, viewH = ScrollMetrics(scroll)
    local travel = viewH - thumbH
    local fromTop = CursorFromTop()
    if range <= 0 or travel <= 0 or not fromTop then return end
    local offset = (scroll.GetVerticalScroll and scroll:GetVerticalScroll()) or 0
    if offset > range then offset = range elseif offset < 0 then offset = 0 end
    -- Keep the cursor at the same place on the thumb it grabbed.
    self.grab = fromTop - (offset / range) * travel
    if self.grab < 0 then self.grab = 0 elseif self.grab > thumbH then self.grab = thumbH end

    self:SetScript("OnUpdate", function()
      local range2, thumbH2, viewH2 = ScrollMetrics(scroll)
      local travel2 = viewH2 - thumbH2
      local now = CursorFromTop()
      if range2 <= 0 or travel2 <= 0 or not now then return end
      local want = now - (self.grab or 0)
      if want < 0 then want = 0 elseif want > travel2 then want = travel2 end
      if scroll.SetVerticalScroll then scroll:SetVerticalScroll(want / travel2 * range2) end
      UpdateThumb(scroll)
      if scroll.onScroll then scroll.onScroll() end
    end)
  end)
  thumb:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

  local fill = thumb:CreateTexture(nil, "OVERLAY")
  fill:SetAllPoints(thumb)
  if not Solid(fill, BORDER[1], BORDER[2], BORDER[3], 0.9) then
    fill:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
    fill:SetVertexColor(BORDER[1], BORDER[2], BORDER[3], 0.9)
  end

  scroll.track, scroll.thumb = track, thumb
  return scroll
end

-- Rows ----------------------------------------------------------------------

-- A row slot holds both shapes: a heading and an item row. Only one is ever shown.
-- Only the rows the window can show exist as widgets. A book can hold hundreds of
-- recipes, and every widget is a texture plus three font strings that the client lays out
-- on every frame, so keeping one per recipe was what ate the frame rate. The slots are
-- anchored at their real position in the content frame, which means scrolling moves them
-- with the content and a scroll only changes which recipe each slot holds.
local SLOTS = 20
local slots = {}

-- Recipe names and icons never change, so the client is asked once per recipe.
local labels = {}
local tags = {}

local function RecipeInfo(recipeID)
  local cached = labels[recipeID]
  if cached then return cached[1], cached[2], cached[3] end
  local ui = C_TradeSkillUI
  local getInfo = ui and rawget(ui, "GetRecipeInfo")
  if not getInfo then return nil, nil, nil end
  local info = ns.Try(getInfo, recipeID)
  if type(info) ~= "table" then return nil, nil, nil end
  local name, icon, quality = info.name or info.recipeName, info.icon or info.iconTexture,
    info.quality
  if name or icon then labels[recipeID] = { name, icon, quality } end
  return name, icon, quality
end

local function Slot(index)
  local w = slots[index]
  if w then return w end

  local header = ns.Try(CreateFrame, "Button", nil, widgets.content)
  if not header then return nil end
  header:SetHeight(ROW_HEIGHT)
  header:RegisterForClicks("LeftButtonUp")

  local arrow = header:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(14, 14)
  arrow:SetPoint("LEFT", 2, 0)

  local text = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  text:SetPoint("LEFT", 20, 0)
  text:SetJustifyH("LEFT")
  text:SetTextColor(1, 0.82, 0.4)
  header:Hide()

  local row = ns.Try(CreateFrame, "Frame", nil, widgets.content)
  if not row then return nil end
  row:SetHeight(ROW_HEIGHT)
  row:EnableMouse(true)
  -- The row knows which recipe it holds, so the handlers are installed once and the
  -- recipe is read at the moment of the hover or click.
  row:SetScript("OnEnter", function(self)
    if self.recipeID then UI.RecipeTip(self, self.recipeID) end
  end)
  row:SetScript("OnLeave", function()
    local tip = rawget(_G, "GameTooltip")
    if tip and tip.Hide then tip:Hide() end
  end)
  row:SetScript("OnMouseUp", function(self, button)
    if button == "LeftButton" and self.recipeID then UI.ChatRecipe(self.recipeID) end
  end)

  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(16, 16)
  icon:SetPoint("LEFT", 2, 0)

  local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  name:SetPoint("LEFT", 24, 0)
  name:SetWidth(250)
  name:SetJustifyH("LEFT")

  local tag = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  tag:SetPoint("LEFT", 280, 0)
  tag:SetWidth(140)
  tag:SetJustifyH("LEFT")
  tag:SetTextColor(0.6, 0.6, 0.6)
  row:Hide()

  w = {
    header = header, arrow = arrow, headerText = text,
    row = row, icon = icon, name = name, tag = tag,
  }
  slots[index] = w
  return w
end

-- Put a widget at its place in the list. The content frame is the whole list, so this is
-- an absolute position in it, not an offset from the scroll.
local function Place(frame, contentIndex)
  local y = (contentIndex - 1) * ROW_HEIGHT
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", 0, -y)
  frame:SetPoint("TOPRIGHT", 0, -y)
end

local function TagText(recipeID)
  local item = ns.Item.For(recipeID)
  if not item then return "" end
  local cached = tags[recipeID]
  if cached and cached.done == item.done then return cached.text end
  local parts = {}
  if item.armor then parts[#parts + 1] = item.armor end
  local slot = SlotText(item.loc)
  if slot then parts[#parts + 1] = slot end
  local text = table.concat(parts, " · ")
  if item.done then tags[recipeID] = { done = item.done, text = text } end
  return text
end

local function Bind(w, entry, contentIndex)
  local shape = entry.header and "header" or "row"
  if w.index ~= contentIndex or w.shape ~= shape then
    w.index, w.shape = contentIndex, shape
    Place(entry.header and w.header or w.row, contentIndex)
  end
  w.header:Hide()
  w.row:Hide()
  if entry.header then
    w.arrow:SetTexture(entry.collapsed
      and "Interface\\Buttons\\UI-PlusButton"
      or "Interface\\Buttons\\UI-MinusButton")
    w.headerText:SetText(("%s  (%d)"):format(entry.text, entry.count))
    w.header:SetScript("OnClick", function()
      local list = Collapsed(state and state.skill)
      list[entry.key] = not list[entry.key]
      UI.Refresh()
    end)
    w.header:Show()
  else
    local name, icon, quality = RecipeInfo(entry.recipeID)
    w.row.recipeID = entry.recipeID
    w.icon:SetTexture(icon)
    w.name:SetText(name or tostring(entry.recipeID))
    w.name:SetTextColor(1, 1, 1)
    w.tag:SetText(TagText(entry.recipeID))
    if quality then
      local r, g, b = ns.Try(GetItemQualityColor, quality)
      if r then w.name:SetTextColor(r, g, b) end
    end
    w.row:Show()
  end
end

local function SyncScroll()
  local scroll = widgets and widgets.scroll
  if not scroll then return end
  -- A filter can shorten the list under the scroll position that was there before, which
  -- would leave an empty window: pull the view back to the last row.
  local range = ScrollMetrics(scroll)
  local offset = (scroll.GetVerticalScroll and scroll:GetVerticalScroll()) or 0
  if offset > range and scroll.SetVerticalScroll then
    scroll:SetVerticalScroll(range)
  end
  UpdateThumb(scroll)
end

-- Rebind the window of slots to the rows the scroll is showing.
local function Render()
  if not (state and state.layout and widgets and widgets.content) then return end
  local layout = state.layout
  local scroll = widgets.scroll
  widgets.content:SetHeight(math.max(#layout * ROW_HEIGHT, 1))

  -- Clamp before choosing the window: a filter can shorten the list under a scroll
  -- position that is now past its end, and binding from there would show nothing.
  local top = 0
  if scroll and scroll.GetVerticalScroll then
    top = ns.Try(scroll.GetVerticalScroll, scroll) or 0
    local range = ScrollMetrics(scroll)
    if top > range then
      top = range
      if scroll.SetVerticalScroll then scroll:SetVerticalScroll(top) end
    elseif top < 0 then
      top = 0
      if scroll.SetVerticalScroll then scroll:SetVerticalScroll(top) end
    end
  end
  local first = math.floor(top / ROW_HEIGHT) + 1
  if first < 1 then first = 1 end

  for i = 1, SLOTS do
    local w = Slot(i)
    local contentIndex = first + i - 1
    local entry = layout[contentIndex]
    if w then
      if entry then
        Bind(w, entry, contentIndex)
      else
        w.header:Hide()
        w.row:Hide()
        w.index, w.shape = nil, nil
      end
    end
  end
  SyncScroll()
end

-- Drawing -------------------------------------------------------------------

local function Draw(book, source, info)
  local skill = (info and info.skill) or book.skill or (state and state.skill)
  -- Recorded before Options: the category of every recipe is decided by the skill line, and
  -- reading it from state here would see the previous book - that is how cooking's
  -- "Agility Food" sections ended up in Enchanting's category filter.
  local options = Options(book.ids, skill)
  -- A value that no longer exists in this book would show an empty list; drop it.
  if filter.armor and not Present(options.armor, filter.armor) then filter.armor = nil end
  if filter.slot and not Present(options.slot, filter.slot) then filter.slot = nil end
  if filter.category and not Present(options.categories, filter.category) then
    filter.category = nil
  end

  local layout = UI.Layout(book.ids, filter, Collapsed(skill), skill)
  local shown = 0
  for i = 1, #layout do
    if layout[i].header then shown = shown + layout[i].count end
  end

  -- A different book starts at the top; the same book keeps its place.
  if state and state.book ~= book and widgets and widgets.scroll then
    if widgets.scroll.SetVerticalScroll then widgets.scroll:SetVerticalScroll(0) end
  end

  state = {
    mode = "book",
    info = info or (state and state.info),
    book = book,
    skill = skill,
    source = source,
    layout = layout,
    shown = shown,
    options = options,
  }

  widgets.profession:SetText(book.label or ns.Data.SkillName(skill) or "Recipes")
  local owner = book.name or (info and info.name)
  if not owner and info and info.guid then owner = ns.Store.PlainName(info.guid) end
  owner = owner or "unknown"
  if source == "ask" then owner = owner .. "  (asked, waiting for the reply)" end
  widgets.owner:SetText(owner)
  if widgets.ownerButton then widgets.ownerButton.character = owner end

  local parts = { ("%d of %d recipes"):format(shown, #book.ids) }
  local summary = FilterSummary()
  if summary then parts[#parts + 1] = "filter: " .. summary end
  if source then parts[#parts + 1] = source end
  widgets.status:SetText(table.concat(parts, "  ·  "))

  SyncButtons()
  SyncScroll()
  if SidebarDraw then SidebarDraw() end
  frame:Show()
  Render()
end

function UI.Refresh()
  if state and state.book and widgets then
    Draw(state.book, state.source, state.info)
  end
end

-- A window with no list: what we are doing, and why there is nothing to show yet.
local function Message(mode, info, label, owner, text)
  if not Build() then return end
  state = {
    mode = mode, info = info, book = nil, layout = {},
    options = { armor = {}, slot = {}, categories = {} },
  }
  widgets.profession:SetText(label or "")
  widgets.owner:SetText(owner or "")
  if widgets.ownerButton then widgets.ownerButton.character = owner end
  widgets.status:SetText(text or "")
  SyncButtons()
  SyncScroll()
  if SidebarDraw then SidebarDraw() end
  frame:Show()
  Render()
end

local function Reset()
  sideApplied = nil
  filter.search = ""
  filter.category = nil
  filter.armor = nil
  filter.slot = nil
  if controls.search then controls.search:SetText("") end
  CloseMenu()
  UI.Refresh()
end

-- The window -----------------------------------------------------------------

local function MakeWindow()
  local win = ns.Try(CreateFrame, "Frame", "LinkProfFrame", UIParent, BackdropTemplate())
  if not win then return nil end
  win:SetWidth(FRAME_WIDTH)
  win:SetHeight(HEIGHT)
  win:SetPoint("CENTER")
  win:SetFrameStrata("DIALOG")
  win:SetClampedToScreen(true)
  win:EnableMouse(true)
  win:SetMovable(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", function(self) self:StartMoving() end)
  win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  -- Escape closes it the way it closes every other panel: the client walks UISpecialFrames
  -- on ESC and hides each frame it names. The frame's own OnHide does the cleanup, so this
  -- and the close button end up in exactly the same state.
  local special = rawget(_G, "UISpecialFrames")
  if type(special) == "table" then
    local found = false
    for _, name in ipairs(special) do
      if name == "LinkProfFrame" then found = true end
    end
    if not found then table.insert(special, "LinkProfFrame") end
  end

  Fill(win, 0.02, 0.02, 0.03, 0.94)

  if win.SetBackdrop then
    -- The background is one stretched quad, not a 16px tile: tiling a 660x540 panel is
    -- about 1400 quads redrawn every frame, and the fill behind it already covers it.
    win:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = false, edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    if win.SetBackdropColor then win:SetBackdropColor(0, 0, 0, 0.9) end
    if win.SetBackdropBorderColor then
      win:SetBackdropBorderColor(BORDER[1], BORDER[2], BORDER[3], 1)
    end
  end

  -- Title strip, so the window reads as a panel and not as floating text.
  local strip = win:CreateTexture(nil, "BORDER")
  strip:SetPoint("TOPLEFT", 3, -3)
  strip:SetPoint("TOPRIGHT", -3, -3)
  strip:SetHeight(24)
  if not Solid(strip, 0.32, 0.23, 0.07, 0.95) then
    strip:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
    strip:SetVertexColor(0.32, 0.23, 0.07, 0.95)
  end

  local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 10, -8)
  title:SetText(TITLE)
  title:SetTextColor(1, 0.85, 0.4)

  local close = ns.Try(CreateFrame, "Button", nil, win, "UIPanelCloseButton")
  if close then close:SetPoint("TOPRIGHT", -6, -2) end

  -- A dropdown's list is its own frame and outlives the window, so closing the window has
  -- to close it: otherwise the options stay on screen with nothing behind them.
  win:SetScript("OnHide", function()
    CloseMenu()
    ns.Try(rawget(_G, "CloseDropDownMenus"))
  end)

  win:Hide()
  return win
end

local function ScrollBy(amount)
  local scroll = widgets and widgets.scroll
  if not scroll or not scroll.GetVerticalScroll or not scroll.SetVerticalScroll then return end
  local contentH = (widgets.content and widgets.content:GetHeight()) or 0
  local viewH = scroll:GetHeight() or 0
  local range = math.max(0, contentH - viewH)
  local top = (ns.Try(scroll.GetVerticalScroll, scroll) or 0) + amount
  if top < 0 then top = 0 end
  if top > range then top = range end
  scroll:SetVerticalScroll(top)
  SyncScroll()
  Render()
end

function Build()
  if frame then return frame end
  frame = MakeWindow()
  if not frame then return nil end

  widgets = {
    profession = MakeLabel(frame, "GameFontHighlight", "", SIDEBAR + 12, -32),
    owner = MakeLabel(frame, "GameFontNormalSmall", "", SIDEBAR + 12, -50),
    status = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"),
    slots = {},
  }
  widgets.status:SetPoint("BOTTOMLEFT", SIDEBAR + 12, 14)
  widgets.status:SetTextColor(0.8, 0.8, 0.8)

  -- The owner's name is also the button that starts a whisper to them: right-clicking the
  -- name at the top of the window is the same gesture as right-clicking them in the list.
  local ownerButton = ns.Try(CreateFrame, "Button", "LinkProfOwnerButton", frame)
  if ownerButton then
    ownerButton:SetPoint("TOPLEFT", SIDEBAR + 12, -50)
    ownerButton:SetWidth(260)
    ownerButton:SetHeight(14)
    ownerButton:RegisterForClicks("RightButtonUp")
    ownerButton:SetScript("OnClick", function(self, button)
      if button == "RightButton" then Tell(self.character) end
    end)
    widgets.ownerButton = ownerButton
  end

  -- Filters, along the top, in the order they are used.
  local searchLabel = MakeLabel(frame, "GameFontNormalSmall", "Search", SIDEBAR + 12, -77)
  searchLabel:SetWidth(44)

  local search = ns.Try(CreateFrame, "EditBox", nil, frame, "InputBoxTemplate")
  if search then
    search:SetPoint("TOPLEFT", SIDEBAR + 58, -72)
    search:SetWidth(120)
    search:SetHeight(20)
    search:SetAutoFocus(false)
    search:SetMaxLetters(30)
    search:SetScript("OnTextChanged", function(self)
      local text = self:GetText() or ""
      filter.search = text:lower()
      if controls.searchClear then controls.searchClear.update(text) end
      UI.Refresh()
    end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    controls.search = search
    controls.searchClear = AddClearButton(search)
    controls.searchLabel = searchLabel
  end

  controls.category = Select(frame, "LinkProfCategory", SIDEBAR + 300, -72, 110, function()
    return ValueEntries("All categories", OptionsOf().categories)
  end, function() return filter.category or "All categories" end,
    function(value) filter.category = (value ~= "all") and value or nil; UI.Refresh() end)

  controls.armor = Select(frame, "LinkProfArmor", SIDEBAR + 12, -104, 90, function()
    return ValueEntries("All armor", OptionsOf().armor)
  end, function() return filter.armor or "All armor" end,
    function(value) filter.armor = (value ~= "all") and value or nil; UI.Refresh() end)

  controls.slot = Select(frame, "LinkProfSlot", SIDEBAR + 122, -104, 100, function()
    return ValueEntries("All slots", OptionsOf().slot, SlotText)
  end, function() return SlotText(filter.slot) or "All slots" end,
    function(value) filter.slot = (value ~= "all") and value or nil; UI.Refresh() end)

  local reset = MakeButton(frame, nil, "Reset", 56)
  if reset then
    reset:SetPoint("TOPLEFT", SIDEBAR + 242, -104)
    reset:SetHeight(22)
    reset:SetScript("OnClick", Reset)
    controls.reset = reset
  end

  local scroll = ScrollArea(frame, "LinkProfScroll")
  if not scroll then return nil end
  scroll:SetPoint("TOPLEFT", SIDEBAR + 12, -140)
  scroll:SetPoint("BOTTOMRIGHT", -26, 34)
  scroll.child:SetWidth(WIDTH - 40)
  scroll.onScroll = Render
  widgets.scroll, widgets.content = scroll, scroll.child

  -- The sidebar: every book we hold. It is the only way in that needs no chat link, so it
  -- is on screen whenever the window is.
  -- Find a recipe anywhere: who has it, in which profession. That is the question the addon
  -- exists to answer, so it sits above the column that lists the owners.
  local sideSearch = ns.Try(CreateFrame, "EditBox", "LinkProfSideSearch", frame,
    "InputBoxTemplate")
  if sideSearch then
    sideSearch:SetPoint("TOPLEFT", 8, -34)
    sideSearch:SetWidth(SIDEBAR - 30)
    sideSearch:SetHeight(18)
    sideSearch:SetAutoFocus(false)
    sideSearch:SetMaxLetters(24)
    sideSearch:SetScript("OnTextChanged", function(self)
      local text = self:GetText() or ""
      sideTerm = text:lower()
      if controls.sideClear then controls.sideClear.update(text) end
      -- The panel's search follows the column's: the term typed here is what opened the book
      -- on the right, so clearing it here has to clear it there too. Only when it is still
      -- the term this column applied - a term typed in the panel itself is the player's.
      if sideTerm == "" then
        if sideApplied and filter.search == sideApplied then
          filter.search = nil
          if controls.search then controls.search:SetText("") end
          if controls.searchClear then controls.searchClear.update("") end
          UI.Refresh()
        end
        sideApplied = nil
      end
      if SidebarDraw then SidebarDraw() end
    end)
    sideSearch:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    controls.sideSearch = sideSearch
    controls.sideClear = AddClearButton(sideSearch)
  end

  local side = ScrollArea(frame, "LinkProfSideScroll")
  if side then
    side:SetPoint("TOPLEFT", 8, -58)
    side:SetPoint("TOPRIGHT", -(WIDTH + 22), -58)
    side:SetPoint("BOTTOMLEFT", 8, 34)
    side.child:SetWidth(SIDEBAR - 40)
    sideScroll, sideContent = side, side.child

    local divider = frame:CreateTexture(nil, "BORDER")
    widgets.divider = divider
    -- Offsets are from the named corner, not absolute coordinates: anchoring BOTTOMRIGHT
    -- to the frame's own bottom-right corner put the texture off the window entirely.
    divider:SetPoint("TOPLEFT", frame, "TOPLEFT", SIDEBAR - 6, -34)
    divider:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", SIDEBAR - 4, 34)
    if not Solid(divider, 0.6, 0.45, 0.1, 0.35) then
      divider:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
      divider:SetVertexColor(0.6, 0.45, 0.1, 0.35)
    end
  end

  SyncButtons()
  return frame
end

-- The books column -----------------------------------------------------------

-- One row per book, under the character that owns it, ours in their own section.
-- Guild and friends, read from the client when it answers: the column is grouped the way
-- a player thinks of their contacts, not by whoever happened to link first.
local function SocialSets()
  local guild, friends = {}, {}
  local isInGuild = rawget(_G, "IsInGuild")
  if isInGuild and ns.Try(isInGuild) then
    local count = ns.Try(rawget(_G, "GetNumGuildMembers")) or 0
    local get = rawget(_G, "GetGuildRosterInfo")
    for i = 1, count do
      local name = ns.Try(get, i)
      if type(name) == "string" and name ~= "" then guild[name:lower()] = true end
    end
  end
  local api = rawget(_G, "C_FriendList")
  local countFn = (api and rawget(api, "GetNumFriends")) or rawget(_G, "GetNumFriends")
  local infoFn = (api and rawget(api, "GetFriendInfo")) or rawget(_G, "GetFriendInfo")
  local count = ns.Try(countFn) or 0
  for i = 1, count do
    local info = ns.Try(infoFn, i)
    local name = type(info) == "table" and info.name or info
    if type(name) == "string" and name ~= "" then friends[name:lower()] = true end
  end
  return guild, friends
end

-- What is collapsed, kept in the saved variables so the column opens the way it was left.
local function SidebarState()
  local db = ns.DB or ns.InitDB()
  db.sidebar = type(db.sidebar) == "table" and db.sidebar or {}
  return db.sidebar
end

local function ToggleSidebar(key)
  local collapsed = SidebarState()
  collapsed[key] = not collapsed[key]
  if SidebarDraw then SidebarDraw() end
end

-- Every recipe that matches, across every book we hold: the question "who can make this"
-- is the one the addon exists to answer, and answering it per book means opening each one.
local function SearchRows(term)
  local rows = {}
  local books = ns.Store.AllBooks()
  local lower = term:lower()
  for i = 1, #books do
    local entry = books[i]
    local ids = (entry.book and entry.book.ids) or {}
    for j = 1, #ids do
      local id = ids[j]
      local text = ns.Item.Search(id)
      if text ~= "" and text:find(lower, 1, true) then
        rows[#rows + 1] = {
          kind = "result", text = ns.Item.RecipeName(id) or ("#" .. tostring(id)),
          who = (entry.name or "?") .. " - " .. ns.Data.SkillName(entry.skill),
          guid = entry.guid, skill = entry.skill, book = entry.book,
          name = entry.name, recipeID = id,
        }
        -- A column of five hundred rows is not a search result, it is a dump.
        if #rows >= 120 then return rows end
      end
    end
  end
  return rows
end

local function SidebarRows()
  local books = ns.Store.AllBooks()
  local guild, friends = SocialSets()
  local groups, order = {}, {}
  for i = 1, #books do
    local entry = books[i]
    local group = groups[entry.guid]
    if not group then
      local lower = (entry.name or ""):lower()
      local section = "others"
      if entry.mine then
        section = "mine"
      elseif guild[lower] then
        section = "guild"
      elseif friends[lower] then
        section = "friends"
      end
      group = { guid = entry.guid, name = entry.name, section = section, books = {} }
      groups[entry.guid] = group
      order[#order + 1] = group
    end
    group.books[#group.books + 1] = entry
  end

  local collapsed = SidebarState()
  local rows = {}
  local SECTIONS = {
    { key = "mine", label = "MY CHARACTERS" },
    { key = "guild", label = "GUILD" },
    { key = "friends", label = "FRIENDS" },
    { key = "others", label = "OTHERS" },
  }
  for _, section in ipairs(SECTIONS) do
    local list = {}
    for i = 1, #order do
      if order[i].section == section.key then list[#list + 1] = order[i] end
    end
    if #list > 0 then
      local sectionKey = "section:" .. section.key
      rows[#rows + 1] = {
        kind = "section", text = section.label, key = sectionKey,
        collapsed = collapsed[sectionKey] and true or false,
      }
      if not collapsed[sectionKey] then
        for i = 1, #list do
          local group = list[i]
          local charKey = "char:" .. tostring(group.guid)
          rows[#rows + 1] = {
            kind = "head", text = group.name or "?", key = charKey,
            collapsed = collapsed[charKey] and true or false, guid = group.guid,
          }
          if not collapsed[charKey] then
            for j = 1, #group.books do
              local entry = group.books[j]
              local text = ns.Data.SkillName(entry.skill)
              if entry.count > 0 then text = text .. (" (%d)"):format(entry.count) end
              rows[#rows + 1] = {
                kind = "book", text = text, guid = entry.guid,
                skill = entry.skill, book = entry.book, name = group.name,
              }
            end
          end
        end
      end
    end
  end
  return rows
end

-- Starting a whisper, the way the client does it: ChatFrameUtil on modern clients,
-- ChatFrame_SendTell on this one, and opening the box as the last resort.
Tell = function(name)
  if type(name) ~= "string" or name == "" or name:sub(1, 1) == "#" then return end
  local util = rawget(_G, "ChatFrameUtil")
  local send = (util and rawget(util, "SendTell")) or rawget(_G, "ChatFrame_SendTell")
  if send and pcall(send, name) then return end
  local open = rawget(_G, "ChatFrame_OpenChat")
  if open then ns.Try(open, "/w " .. name .. " ") end
end

-- Right-clicking a book puts a profession link in the chat box, so it can be pasted into
-- guild chat or a whisper. The link is the addon's own form, which is the only one that can
-- describe a book that belongs to someone else - the client can only link the window it has
-- open, on the character you are on.
local function ShareBook(row)
  local spell = ns.Link.SpellFor(row.skill)
  local body = spell and ns.Link.Build(row.guid, spell, row.skill)
  local open = rawget(_G, "ChatFrame_OpenChat")
  if not (body and open) then return end
  ns.Try(open, ("|cffffd000|H%s|h[%s]|h|r"):format(body, ns.Data.SkillName(row.skill) or "?"))
end

SidebarDraw = function()
  if not sideContent then return end
  local rows
  if sideTerm and #sideTerm >= 2 then
    rows = SearchRows(sideTerm)
  else
    rows = SidebarRows()
  end
  local selectedGUID = state and state.info and state.info.guid
  local selectedSkill = state and state.skill
  local y = 0

  for i = 1, #rows do
    local row = rows[i]
    local widget = sideRows[i]
    if not widget then
      widget = ns.Try(CreateFrame, "Button", "LinkProfSideRow" .. i, sideContent)
      if not widget then return end
      widget:SetWidth(SIDEBAR - 40)
      -- Right-click shares; a button only listens for the left one until told otherwise.
      widget:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      local arrow = widget:CreateTexture(nil, "ARTWORK")
      arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
      arrow:SetWidth(12)
      arrow:SetHeight(12)
      widget.arrow = arrow
      local icon = widget:CreateTexture(nil, "ARTWORK")
      icon:SetWidth(16)
      icon:SetHeight(16)
      widget.icon = icon
      local font = widget:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      font:SetJustifyH("LEFT")
      widget.font = font
      local sub = widget:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      sub:SetJustifyH("LEFT")
      widget.sub = sub
      -- Forgetting a character: a small x on their row. It has to be its own button - the
      -- row's own click is the collapse toggle, and a row that is also a delete button
      -- would be deleted by the first click on it.
      local del = ns.Try(CreateFrame, "Button", nil, widget)
      if del then
        del:SetWidth(16)
        del:SetHeight(16)
        del:SetPoint("TOPRIGHT", widget, "TOPRIGHT", -2, 0)
        del:RegisterForClicks("LeftButtonUp")
        local mark = del:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        mark:SetPoint("CENTER", 0, 0)
        mark:SetText("x")
        mark:SetTextColor(0.7, 0.55, 0.55)
        del:Hide()
      end
      widget.del = del
      sideRows[i] = widget
    end

    -- A pooled row is re-anchored every draw, and SetPoint adds a second anchor instead of
    -- moving the first: without this, a row that changes kind keeps both and drifts.
    widget:ClearAllPoints()
    widget.arrow:ClearAllPoints()
    widget.icon:ClearAllPoints()
    widget.font:ClearAllPoints()
    widget.sub:ClearAllPoints()
    widget.arrow:Hide()
    widget.icon:Hide()
    widget.sub:Hide()
    if widget.del then widget.del:Hide() end
    widget.font:SetTextColor(0.85, 0.85, 0.85)

    local height = SIDE_ROW
    if row.kind == "section" or row.kind == "head" then
      -- Blizzard's own tree toggle: the plus/minus buttons the client uses wherever a list
      -- opens out, rather than a cropped chat arrow that reads as a flag.
      widget.arrow:SetTexture(row.collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
        or "Interface\\Buttons\\UI-MinusButton-Up")
      widget.arrow:SetWidth(14)
      widget.arrow:SetHeight(14)
      widget.arrow:SetPoint("TOPLEFT", row.kind == "section" and 0 or 6, -2)
      widget.arrow:Show()
      widget.font:SetPoint("TOPLEFT", row.kind == "section" and 17 or 24, -2)
      widget.font:SetText(row.text)
      widget.font:SetTextColor(row.kind == "section" and 0.7 or 1,
        row.kind == "section" and 0.6 or 0.85, row.kind == "section" and 0.3 or 0.4)
      widget:SetScript("OnClick", function(_, button)
        -- A character is someone to talk to: right-clicking one starts the whisper.
        if button == "RightButton" and row.kind == "head" then
          Tell(row.text)
          return
        end
        ToggleSidebar(row.key)
      end)
      if row.kind == "head" and widget.del then
        widget.del:Show()
        widget.del:SetScript("OnClick", function()
          local name = row.text or "?"
          ShowMenu(widget.del, {
            { text = "Delete " .. name, value = "delete" },
            { text = "Cancel", value = "cancel" },
          }, function(pick)
            if pick ~= "delete" then return end
            ns.Store.Remove(row.guid)
            if state and state.info and state.info.guid == row.guid then state = nil end
            UI.ShowBrowser()
          end)
        end)
      end
    elseif row.kind == "result" then
      -- Two lines: the recipe on top, the owner under it. Side by side they overlapped in a
      -- 190px column and neither could be read.
      height = 28
      widget.font:SetPoint("TOPLEFT", 4, -2)
      widget.font:SetText(row.text)
      widget.font:SetTextColor(1, 1, 1)
      widget.sub:SetPoint("TOPLEFT", 4, -15)
      widget.sub:SetText(row.who)
      widget.sub:Show()
      widget:SetScript("OnClick", function(_, button)
        -- A search hit belongs to somebody: right-clicking it starts the whisper.
        if button == "RightButton" then
          Tell(row.name)
          return
        end
        -- Reset first: another filter (a role, a slot) would hide the recipe the row names.
        Reset()
        UI.Show({ name = row.name, skill = row.skill, guid = row.guid }, row.book)
        filter.search = (row.text or ""):lower()
        sideApplied = filter.search
        if controls.search then controls.search:SetText(row.text or "") end
        UI.Refresh()
      end)
    else
      widget.icon:SetPoint("TOPLEFT", 18, -1)
      widget.icon:SetTexture((ns.Data.ICONS or {})[row.skill])
      widget.icon:Show()
      widget.font:SetPoint("TOPLEFT", 38, -2)
      widget.font:SetText(row.text)
      if selectedGUID == row.guid and selectedSkill == row.skill then
        widget.font:SetTextColor(1, 0.85, 0.4)
      end
      widget:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
          ShareBook(row)
          return
        end
        UI.Show({ name = row.name, skill = row.skill, guid = row.guid }, row.book)
      end)
    end

    widget:SetHeight(height)
    widget:SetPoint("TOPLEFT", 4, -y)
    widget:Show()
    y = y + height + 1
  end

  for i = #rows + 1, #sideRows do sideRows[i]:Hide() end
  sideContent:SetHeight(math.max(y, 1))
  if sideScroll and sideScroll.SetVerticalScroll then
    sideScroll:SetVerticalScroll(0)
  end
  UpdateThumb(sideScroll)
end

-- Opening and closing --------------------------------------------------------

function UI.Show(info, book)
  if not Build() then return end
  CloseMenu()
  Draw(book, book.source, info)
end

-- The browser: the window with the books column, no chat link needed. This is what the
-- minimap button and /lp mine open.
function UI.ShowBrowser()
  if not Build() then return end
  CloseMenu()

  -- Whatever is on screen stays, as long as it is still in the store: clicking the minimap
  -- button should not throw away the book you were reading.
  if state and state.book and state.info and state.info.guid then
    local current = ns.Store.Get(state.info.guid, state.skill)
    if current then
      Draw(current, state.source, state.info)
      return
    end
  end

  local books = ns.Store.AllBooks()
  local pick
  for i = 1, #books do
    if books[i].mine and books[i].count > 0 then
      pick = books[i]
      break
    end
  end
  if not pick and #books > 0 then pick = books[1] end
  if pick then
    UI.Show({ name = pick.name, skill = pick.skill, guid = pick.guid }, pick.book)
    return
  end

  Message("browser", nil, TITLE, "",
    "nothing stored yet - open one of your professions once, or click a profession link")
end

function UI.ToggleBrowser()
  if not Build() then return end
  if frame:IsShown() then
    UI.Hide()
  else
    UI.ShowBrowser()
  end
end

-- The profession window's own button: this character's book, or the browser when there is
-- nothing read yet.
function UI.OpenOwn()
  local skill
  local get = rawget(_G, "GetTradeSkillLine")
  local line = get and ns.Try(get) or nil
  if type(line) == "string" and line ~= "" then skill = ns.Data.SkillByName(line) end
  local guid = ns.PlayerGUID()
  local book = guid and skill and ns.Store.Get(guid, skill)
  if book then
    UI.Show({ name = ns.PlayerName(), skill = skill, guid = guid }, book)
    return
  end
  UI.ShowBrowser()
end

local function OwnerName(info)
  local name = info and info.name
  if not name and info and info.guid then name = ns.Store.PlainName(info.guid) end
  return name or "that player"
end

function UI.ShowWaiting(info)
  CloseMenu()
  Message("waiting", info, ns.Data.SkillName(info and info.skill),
    OwnerName(info),
    "asked for the recipe list - the window fills in when the reply arrives")
end

function UI.ShowUnknown(info)
  CloseMenu()
  Message("unknown", info, ns.Data.SkillName(info and info.skill),
    OwnerName(info),
    "nothing stored for this profession yet. If they run LinkProf, click again while they "
    .. "are online; otherwise ask them to send the list.")
end

function UI.Hide()
  CloseMenu()
  if frame then frame:Hide() end
end

-- What this client actually supports, for /lp debug.
function UI.Diagnostics()
  local probe = frame and frame:CreateTexture(nil, "BACKGROUND")
  return ("ui: backdrop=%s colortexture=%s template=%s dropdown=%s"):format(
    tostring(frame ~= nil and frame.SetBackdrop ~= nil),
    tostring(probe ~= nil and probe.SetColorTexture ~= nil),
    tostring(BackdropTemplate() ~= nil),
    tostring(ns.Try(CreateFrame, "DropdownButton", nil, UIParent,
      "WowStyle1DropdownTemplate") ~= nil))
end

function UI.IsShown()
  return frame ~= nil and frame:IsShown()
end

-- The book on screen, for /lp items.
function UI.Controls()
  return controls
end

function UI.Book()
  return state and state.book
end

-- What the window is currently doing, and for whom. Used by the tests.
function UI.State()
  if not frame or not frame:IsShown() or not state then return nil end
  return state.mode, state.info
end

-- Where the widgets sit, so a layout change can be checked without a client.
function UI.LayoutDump()
  local out = {}
  if not frame then return out end
  local function Add(label, widget)
    -- The first anchor is the one that says where the widget starts.
    local point = widget and widget.points and widget.points[1]
    if not point then return end
    local parts = { label }
    for i = 1, 5 do
      local value = point[i]
      if value ~= nil then parts[#parts + 1] = tostring(value) end
    end
    out[#out + 1] = table.concat(parts, " ")
  end
  Add("profession", widgets.profession)
  Add("owner", widgets.owner)
  Add("status", widgets.status)
  Add("scroll", widgets.scroll)
  Add("divider", widgets.divider)
  Add("thumb", widgets.scroll and widgets.scroll.thumb)
  Add("search", controls.search)
  Add("category", controls.category)
  Add("armor", controls.armor)
  Add("slot", controls.slot)
  return out
end

UI.Build = Build
UI.ScrollBy = ScrollBy

-- Forget the window: the tests call this between cases, and a reload must not keep the
-- previous book's skill line or its cached sections around.
function UI.ResetState()
  state = nil
  filter.search, filter.category, filter.armor, filter.slot = "", nil, nil, nil
  for key in pairs(categoryCache) do categoryCache[key] = nil end
  for key in pairs(tags) do tags[key] = nil end
  sideTerm, sideApplied = nil, nil
end

-- What a recipe costs, on the row it belongs to ---------------------------------

local function Money(copper)
  if type(copper) ~= "number" or copper <= 0 then return nil end
  local gold = math.floor(copper / 10000)
  local silver = math.floor((copper % 10000) / 100)
  local rest = copper % 100
  local parts = {}
  if gold > 0 then parts[#parts + 1] = gold .. "g" end
  if silver > 0 or gold > 0 then parts[#parts + 1] = silver .. "s" end
  parts[#parts + 1] = rest .. "c"
  return table.concat(parts, " ")
end
UI.Money = Money

-- The tooltip the native profession window shows, in the same order and the same words:
-- "<Profession>: <recipe>", the tools it needs, its reagents (green when the player has
-- enough, red when not), then the recipe's own description. The item it makes comes right
-- after the title, because a stored book is often for a recipe the player cannot open.
-- The cost of one craft is ours: prices from an auction addon when one answers
-- GetSellValue, the vendor price otherwise, which is why the line says which it used.
-- The produced item's own tooltip, copied in line by line. What a food actually does
-- ("Increases your Agility by 10 for 15 min.") lives there and nowhere else in the recipe,
-- and SetHyperlink would replace the lines already on our tooltip instead of adding to it.
local scratchTip
local function Scratch()
  if scratchTip then return scratchTip end
  local tip = ns.Try(CreateFrame, "GameTooltip", "LinkProfScratchTip", UIParent)
  if not tip then return nil end
  ns.Try(tip.SetOwner, tip, UIParent, "ANCHOR_NONE")
  scratchTip = tip
  return tip
end

-- The client's headless tooltip data: the lines a tooltip would show, without a frame at
-- all. C_TooltipInfo is what the client's own ForeverArtisan addons read, and it answers for
-- items the cache has never seen - which is every potion and flask in a book that arrived
-- from somebody else's link.
local function TooltipLines(itemID, link)
  local info = rawget(_G, "C_TooltipInfo")
  if not info then return nil end
  local get = rawget(info, "GetItemByID")
  local data = get and ns.Try(get, itemID)
  if not (type(data) == "table" and type(data.lines) == "table" and #data.lines > 0) then
    get = link and rawget(info, "GetHyperlink")
    data = get and ns.Try(get, link)
  end
  if type(data) == "table" and type(data.lines) == "table" and #data.lines > 0 then
    return data.lines
  end
  return nil
end

function UI.ItemLines(tip, itemID)
  if not (tip and itemID) then return false end
  local link = select(2, ns.Try(GetItemInfo, itemID))
  local lines = TooltipLines(itemID, link)
  if lines then
    -- Line 1 is the item's own name, which the recipe tooltip already printed.
    for i = 2, #lines do
      local line = lines[i]
      local left = line and line.leftText
      if type(left) == "string" and left ~= "" and not ns.IsSecret(left) then
        local right = line.rightText
        if type(right) == "string" and right ~= "" and not ns.IsSecret(right) then
          tip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
        else
          tip:AddLine(left, 1, 1, 1, true)
        end
      end
    end
    return true
  end
  -- Older clients only answer through a tooltip frame, and the engine lays a tooltip's lines
  -- out when it is shown, so it is shown and hidden around the read.
  local scratch = Scratch()
  if not scratch then return false end
  ns.Try(scratch.ClearLines, scratch)
  ns.Try(scratch.SetOwner, scratch, rawget(_G, "UIParent") or tip, "ANCHOR_NONE")
  if type(scratch.SetItemByID) == "function" then
    ns.Try(scratch.SetItemByID, scratch, itemID)
  elseif link then
    ns.Try(scratch.SetHyperlink, scratch, link)
  else
    return false
  end
  ns.Try(scratch.Show, scratch)
  local count = ns.Try(scratch.NumLines, scratch) or 0
  ns.Try(scratch.Hide, scratch)
  if count < 1 then return false end
  -- Line 1 is the item's own name, which the recipe tooltip already printed.
  for i = 2, count do
    local left = rawget(_G, "LinkProfScratchTipTextLeft" .. i)
    local right = rawget(_G, "LinkProfScratchTipTextRight" .. i)
    local text = left and ns.Try(left.GetText, left)
    if type(text) == "string" and text ~= "" then
      local other = right and ns.Try(right.GetText, right)
      if type(other) == "string" and other ~= "" then
        tip:AddDoubleLine(text, other, 1, 1, 1, 1, 1, 1)
      else
        tip:AddLine(text, 1, 1, 1, true)
      end
    end
  end
  return true
end

function UI.RecipeTip(anchor, recipeID)
  local tip = rawget(_G, "GameTooltip")
  if not (tip and tip.SetOwner) then return false end
  tip:SetOwner(anchor, "ANCHOR_RIGHT")

  local name = ns.Item.RecipeName(recipeID) or tostring(recipeID)
  local skill = state and ((state.skill) or (state.book and state.book.skill))
  local skillName = skill and ns.Data.SkillName(skill)
  tip:AddLine(skillName and (skillName .. ": " .. name) or name, 1, 0.82, 0.4)

  local item = ns.Item.For(recipeID)
  if item and item.itemID then
    local link = select(2, ns.Try(GetItemInfo, item.itemID))
    tip:AddLine(link or item.name or "", 1, 1, 1)
    -- Then the item's own tooltip: what the food gives you, what the potion does.
    UI.ItemLines(tip, item.itemID)
  end

  local details = ns.Item.Details(recipeID, state and state.book and state.book.meta)
  -- What the recipe does, before anything about its cost: "Permanently enchants boots to
  -- increase Stamina by 7." An enchant has no item, so without this the tooltip said nothing
  -- about the enchant itself.
  local description = (details and details.desc) or ns.Item.Description(recipeID)
  if description then tip:AddLine(description, 0.9, 0.9, 0.9, true) end
  if details then
    -- "Requires:" in red, the description under it, then the reagents: the order the
    -- profession window uses, so the tooltip reads like the one players already know.
    if details.tools and #details.tools > 0 then
      tip:AddLine((ns.L.REQUIRES or "Requires") .. ": " .. table.concat(details.tools, ", "),
        1, 0.3, 0.3)
    end
    if details.reagents and #details.reagents > 0 then
      -- A blank line between what the recipe does and what it eats. Without it the reagent
      -- block runs straight out of the description and the tooltip reads as one blob.
      tip:AddLine(" ", 1, 1, 1)
      tip:AddLine((ns.L.REAGENTS or "Reagents") .. ":", 1, 1, 1)
      -- One row per reagent: "0/2 Soul Dust" on the left and what one of it costs on the
      -- right, so a player can see where the craft's cost actually comes from.
      for _, reagent in ipairs(details.reagents) do
        local need = reagent.count or 1
        -- The count is the viewer's own bags, so "0" is the truth when they have none.
        local have = tonumber(reagent.have) or 0
        local name = reagent.name or ("#" .. tostring(reagent.itemID))
        local label = ("%d/%d %s"):format(have, need, name)
        local r, g, b = 1, 1, 1
        if have then
          if have >= need then r, g, b = 0.5, 0.9, 0.5 else r, g, b = 0.9, 0.4, 0.4 end
        end
        local unit = ns.Item.Price(reagent.itemID)
        local money = unit and Money(unit)
        tip:AddDoubleLine(label, money and (money .. " " .. (ns.L.EACH or "each")) or "",
          r, g, b, 0.9, 0.8, 0.5)
      end
    end
  end

  local cost, market = ns.Item.Cost(recipeID, details and details.reagents)
  local money = cost and cost > 0 and Money(cost) or nil
  if money and money ~= "" then
    tip:AddDoubleLine(ns.L.COST or "To craft", money, 1, 1, 1,
      market and 0.5 or 0.8, market and 0.9 or 0.8, market and 0.5 or 0.5)
    -- Profit is what the native window shows next to the cost, and it is the number a
    -- crafter actually looks at: what the made item sells for minus what it costs to make.
    local made = item and item.itemID and ns.Item.Price(item.itemID)
    local profit = made and cost and (made - cost) or nil
    if profit then
      tip:AddDoubleLine(ns.L.PROFIT or "Profit", Money(profit) or "", 1, 1, 1,
        profit >= 0 and 0.5 or 0.9, profit >= 0 and 0.9 or 0.5, 0.5)
    end
  end
  tip:AddLine(ns.L.CLICK_HINT or "Click to put it in chat", 0.6, 0.6, 0.6)
  tip:Show()
  return true
end

-- The best link the client can give for a recipe: the item it makes, else the recipe's own
-- link, else its name.
function UI.RecipeLink(recipeID)
  if not recipeID then return nil end
  local item = ns.Item.For(recipeID)
  if item and item.itemID then
    local link = select(2, ns.Try(GetItemInfo, item.itemID))
    if type(link) == "string" then return link end
  end
  local ui = rawget(_G, "C_TradeSkillUI")
  local get = ui and rawget(ui, "GetRecipeLink")
  if get then
    local link = ns.Try(get, recipeID)
    if type(link) == "string" and link ~= "" then return link end
  end
  local spellLink = ns.Try(rawget(_G, "GetSpellLink"), recipeID)
  if type(spellLink) == "string" and spellLink ~= "" then return spellLink end
  return ns.Item.RecipeName(recipeID)
end

function UI.ChatRecipe(recipeID)
  local link = UI.RecipeLink(recipeID)
  if not link then return false end
  if ns.PutInChat and ns.PutInChat(link) then return true end
  if ns.Print then ns.Print(link) end
  return false
end

-- Accessors for the harness: the column and the search are pure functions of the saved books
-- plus the client's roster, and testing them through widgets would test the widgets instead.
UI.SidebarRows = SidebarRows
UI.SearchRows = SearchRows
