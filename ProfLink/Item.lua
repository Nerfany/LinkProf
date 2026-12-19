-- Recipe -> the item it makes -> what that item is for.
--
-- A recipe id alone cannot be filtered: "Belt of the Fallen" says nothing about whether it
-- is plate or cloth, tanking or caster gear. The client knows, so this module resolves the
-- output item once per item id and keeps the answer in ProfLinkDB.items. Everything here is
-- best effort: a recipe whose item the client has never seen simply has no filter data and
-- shows up only when no filter is active.

local _, ns = ...

local Item = {}
ns.Item = Item

local SLOTS = {
  INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder",
  INVTYPE_BODY = "Shirt", INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest",
  INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet",
  INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_FINGER = "Finger",
  INVTYPE_TRINKET = "Trinket", INVTYPE_CLOAK = "Back", INVTYPE_WEAPON = "Weapon",
  INVTYPE_2HWEAPON = "Weapon", INVTYPE_WEAPONMAINHAND = "Weapon",
  INVTYPE_WEAPONOFFHAND = "Offhand", INVTYPE_SHIELD = "Shield", INVTYPE_HOLDABLE = "Offhand",
  INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged", INVTYPE_THROWN = "Ranged",
  INVTYPE_RELIC = "Relic", INVTYPE_TABARD = "Tabard", INVTYPE_AMMO = "Ammo",
}
Item.SLOTS = SLOTS

local ARMOR = { Cloth = true, Leather = true, Mail = true, Plate = true }
Item.ARMOR = ARMOR

local ROLES = { "tank", "healer", "caster", "melee" }
Item.ROLES = ROLES

-- Stat words, in the client's own language where it offers one.
local function Word(key, fallback)
  local value = rawget(_G, key)
  if type(value) == "string" and value ~= "" then return value:lower() end
  return fallback and fallback:lower() or nil
end

local function Words()
  return {
    intellect = Word("ITEM_MOD_INTELLECT_SHORT", "intellect"),
    spirit = Word("ITEM_MOD_SPIRIT_SHORT", "spirit"),
    stamina = Word("ITEM_MOD_STAMINA_SHORT", "stamina"),
    strength = Word("ITEM_MOD_STRENGTH_SHORT", "strength"),
    agility = Word("ITEM_MOD_AGILITY_SHORT", "agility"),
    defense = Word("ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "defense"),
    dodge = Word("ITEM_MOD_DODGE_RATING_SHORT", "dodge"),
    parry = Word("ITEM_MOD_PARRY_RATING_SHORT", "parry"),
    block = Word("ITEM_MOD_BLOCK_RATING_SHORT", "block"),
    spellpower = Word("ITEM_MOD_SPELL_POWER_SHORT", "spell power"),
    mp5 = Word("ITEM_MOD_POWER_REGEN0_SHORT", "mana per 5"),
    mana = "mana",
    attackpower = Word("ITEM_MOD_ATTACK_POWER_SHORT", "attack power"),
  }
end

local function Has(text, word)
  return word and word ~= "" and text:find(word, 1, true) ~= nil
end

-- Which roles does this text describe? An item can serve more than one: MP5 is worn by
-- every shaman spec as much as by healers, so it tags both. Pure, so it is testable.
local ROLE_ORDER = { "tank", "healer", "caster", "melee" }
Item.ROLE_ORDER = ROLE_ORDER

function Item.Tags(text)
  local tags = {}
  if type(text) ~= "string" or text == "" then return tags end
  text = text:lower()
  local w = Words()
  local tank = Has(text, w.defense) or Has(text, w.dodge)
    or Has(text, w.parry) or Has(text, w.block)
  local intellect = Has(text, w.intellect)
  local spirit = Has(text, w.spirit)
  local mp5 = Has(text, w.mp5) or Has(text, w.mana)
  local spell = Has(text, w.spellpower)
  local strength = Has(text, w.strength)
  local agility = Has(text, w.agility)
  local attack = Has(text, w.attackpower)
  local physical = strength or agility or attack

  if tank then tags.tank = true end
  if intellect or spell then tags.caster = true end
  if mp5 then
    tags.healer = true
    tags.caster = true
  end
  if (intellect and spirit) or (spirit and not physical) then tags.healer = true end
  -- Strength on tank gear is normal; it must not also put the item under melee.
  if physical and not tank then tags.melee = true end
  return tags
end

-- The first role in priority order, for the one-word tag on the row.
function Item.Primary(tags)
  for i = 1, #ROLE_ORDER do
    if tags[ROLE_ORDER[i]] then return ROLE_ORDER[i] end
  end
  return nil
end

function Item.Classify(text)
  return Item.Primary(Item.Tags(text))
end

-- "Enchant Chest - Greater Stats" -> INVTYPE_CHEST. Enchants have no output item, so the
-- slot has to come out of the recipe name.
local ENCHANT_SLOTS = {
  { "chest", "INVTYPE_CHEST" }, { "bracer", "INVTYPE_WRIST" },
  { "glove", "INVTYPE_HAND" }, { "boot", "INVTYPE_FEET" },
  { "cloak", "INVTYPE_CLOAK" }, { "shield", "INVTYPE_SHIELD" },
  { "weapon", "INVTYPE_WEAPON" }, { "head", "INVTYPE_HEAD" },
  { "leg", "INVTYPE_LEGS" }, { "shoulder", "INVTYPE_SHOULDER" },
  { "waist", "INVTYPE_WAIST" }, { "ring", "INVTYPE_FINGER" },
  { "off-hand", "INVTYPE_HOLDABLE" }, { "off hand", "INVTYPE_HOLDABLE" },
}
function Item.SlotFromName(name)
  if type(name) ~= "string" then return nil end
  local lower = name:lower()
  for i = 1, #ENCHANT_SLOTS do
    if lower:find(ENCHANT_SLOTS[i][1], 1, true) then return ENCHANT_SLOTS[i][2] end
  end
  return nil
end

-- The item a recipe makes. Two client generations of the same answer.
function Item.ItemID(recipeID)
  if not recipeID then return nil end
  local ui = C_TradeSkillUI
  if not ui then return nil end
  local getOutput = rawget(ui, "GetRecipeOutputItemData")
  if getOutput then
    local output = ns.Try(getOutput, recipeID)
    if type(output) == "table" and output.itemID then return output.itemID end
  end
  local getSchematic = rawget(ui, "GetRecipeSchematic")
  if getSchematic then
    local schematic = ns.Try(getSchematic, recipeID, false)
    if type(schematic) == "table" and schematic.outputItemID then
      return schematic.outputItemID
    end
  end
  return nil
end

-- The client's headless tooltip data: the lines a tooltip would draw, with no frame at all.
-- C_TooltipInfo answers for items and spells the cache has never seen, which is every
-- consumable in a book that arrived from somebody else's chat link. The frame path below
-- only answers once a tooltip has been shown, and a tooltip that was never shown has no
-- lines - that is why a link-captured cooking book had no sections on the receiving client.
local function InfoText(getName, arg)
  local info = rawget(_G, "C_TooltipInfo")
  local get = info and rawget(info, getName)
  if not get or arg == nil then return nil end
  local data = ns.Try(get, arg)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local parts = {}
  for _, line in ipairs(data.lines) do
    local left = type(line) == "table" and line.leftText or nil
    if type(left) == "string" and left ~= "" and not ns.IsSecret(left) then
      parts[#parts + 1] = left
    end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, "\n")
end

-- Tooltip text, for the stats an item carries.
local scanTip
local function ScanLines(setup)
  if not GameTooltip then return nil end
  if not scanTip then
    local template = "GameTooltipTemplate"
    scanTip = ns.Try(CreateFrame, "GameTooltip", "ProfLinkScanTip", UIParent, template)
  end
  if not scanTip then return nil end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  if not ns.Try(setup, scanTip) then return nil end
  local parts = {}
  local lines = scanTip.NumLines and ns.Try(scanTip.NumLines, scanTip) or 0
  for i = 1, lines do
    local region = _G["ProfLinkScanTipTextLeft" .. i]
    if region then
      local value = ns.Try(region.GetText, region)
      if type(value) == "string" and value ~= "" then parts[#parts + 1] = value end
    end
  end
  scanTip:Hide()
  if #parts == 0 then return nil end
  return table.concat(parts, "\n")
end

local function DB()
  return ns.DB or ns.InitDB()
end

-- The recipe's own tooltip, which the client can always render: it carries the produced
-- item's lines ("Use: Increases Intellect by 45") even when the item itself has never been
-- cached, which is exactly the case for a consumable in someone else's book.
local function ScanRecipe(recipeID)
  local text = ScanLines(function(tip)
    if tip.SetCraftSpell then
      tip:SetCraftSpell(recipeID)
      return true
    end
    tip:SetSpellByID(recipeID)
    return true
  end)
  if text then return text end
  return ScanLines(function(tip)
    tip:SetSpellByID(recipeID)
    return true
  end)
end

-- What the client can still say about an item or a recipe when the cache knows neither.
-- The headless path comes first; the frame path is only a fallback for older clients.
function Item.ItemText(itemID)
  if not itemID then return nil end
  return InfoText("GetItemByID", itemID) or ScanLines(function(tip)
    tip:SetHyperlink("item:" .. itemID .. ":0:0:0:0:0:0:0")
    return true
  end)
end

function Item.RecipeText(recipeID)
  if not recipeID then return nil end
  return InfoText("GetCraftSpell", recipeID)
    or InfoText("GetSpellByID", recipeID)
    or ScanRecipe(recipeID)
end

-- The stat words a recipe carries: the item it makes first, then the recipe itself. Cooking's
-- sections are named after these words, and on a client that has never known the recipe the
-- output item cannot be resolved at all - the recipe's own tooltip still answers by id.
function Item.StatText(recipeID)
  if not recipeID then return nil end
  local parts = {}
  local itemText = Item.ItemText(Item.ItemID(recipeID))
  if itemText then parts[#parts + 1] = itemText end
  local recipeText = Item.RecipeText(recipeID)
  if recipeText then parts[#parts + 1] = recipeText end
  if #parts == 0 then return nil end
  return table.concat(parts, "\n")
end

local function Merge(a, b)
  local out = {}
  for key in pairs(a or {}) do out[key] = true end
  for key in pairs(b or {}) do out[key] = true end
  return out
end

-- A healer's throughput stat is spell power or Intellect, so on anything that is not
-- equippable gear the caster tag also means "a healer can use it" (flasks, elixirs,
-- spellpower enchants). On gear the two stay apart: an Intellect robe is not a healer item,
-- a Spirit robe is.
local function Widen(entry)
  local roles = entry.roles
  if roles and roles.caster and entry.type ~= "Armor" and entry.type ~= "Weapon" then
    roles.healer = true
  end
  return entry
end

local function Empty(t)
  for _ in pairs(t or {}) do return false end
  return true
end

-- Everything a search should look at, lowercased once. A recipe's own name is kept as well
-- as the item it makes: "Transmute: Titanium" makes "Titanium Bar", and a player typing
-- either word means the same recipe.
local function SearchText(entry)
  local parts = {}
  if entry.name then parts[#parts + 1] = entry.name:lower() end
  if entry.recipeName and entry.recipeName ~= entry.name then
    parts[#parts + 1] = entry.recipeName:lower()
  end
  -- What the recipe does, not only what it is called. A Strength food is named "Grilled
  -- Squid"; the word strength is in the tooltip ("Use: Increases your Strength by 10")
  -- and in the recipe's own description. Both are searched, and the result is cached on the
  -- entry so a keystroke does not ask the client again.
  if entry.searchDesc then
    parts[#parts + 1] = entry.searchDesc
  else
    local bits = {}
    local details = Item.Details(entry.recipeID)
    if type(details and details.desc) == "string" then
      bits[#bits + 1] = details.desc:lower()
    end
    local tooltip = Item.StatText(entry.recipeID)
    if type(tooltip) == "string" then bits[#bits + 1] = tooltip:lower() end
    if #bits > 0 then
      entry.searchDesc = table.concat(bits, " ")
      parts[#parts + 1] = entry.searchDesc
    end
  end
  return table.concat(parts, " ")
end

-- A food's section is named after the stat it gives, and the item's own tooltip is where
-- that word is written: "Increases your Agility by 10 for 15 min." The recipe's description
-- says nothing for food, so this is the only source a stored book has.
local STAT_WORDS = {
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

function Item.StatSection(text)
  if type(text) ~= "string" or text == "" then return nil end
  local lower = text:lower()
  for _, pair in ipairs(STAT_WORDS) do
    if lower:find(pair[1], 1, true) then return pair[2] end
  end
  return nil
end

function Item.Search(recipeID)
  local entry = Item.For(recipeID)
  if not entry then return "" end
  return SearchText(entry)
end

local function Cache()
  local db = DB()
  db.items = type(db.items) == "table" and db.items or {}
  return db.items
end

-- The client's item tables answer by id, without the item ever being cached:
-- itemID, itemType, itemSubType, equipLoc, icon, classID, subclassID. That is what makes
-- another player's consumables classifiable at all - GetItemInfo returns nothing for them.
local function Instant(itemID)
  if not itemID then return nil end
  local api = rawget(_G, "C_Item")
  local get = (api and rawget(api, "GetItemInfoInstant")) or rawget(_G, "GetItemInfoInstant")
  local _, _, _, loc, _, classID, subclassID = ns.Try(get, itemID)
  return classID, subclassID, loc
end

local function ItemCall(name)
  local api = rawget(_G, "C_Item")
  return (api and rawget(api, name)) or rawget(_G, name)
end

-- Localized, and the same words the profession window groups by.
function Item.ClassName(classID)
  if not classID then return nil end
  return ns.Try(ItemCall("GetItemClassInfo"), classID)
end

-- The client's own category for a recipe, by id: the word the profession window prints on
-- its collapsible header - "Agility Food", "Stamina Food", "Camping". No item, no subclass
-- and no recipe name carries those words, so this is the only source that has them.
function Item.ClientCategory(recipeID)
  if not recipeID then return nil end
  local ui = rawget(_G, "C_TradeSkillUI")
  local getInfo = ui and rawget(ui, "GetRecipeInfo")
  local getCat = ui and rawget(ui, "GetCategoryInfo")
  if not (getInfo and getCat) then return nil end
  local info = ns.Try(getInfo, recipeID)
  if type(info) ~= "table" or not info.categoryID then return nil end
  local cat = ns.Try(getCat, info.categoryID)
  local name = type(cat) == "table" and cat.name or nil
  if type(name) ~= "string" or name == "" then return nil end
  return name
end

function Item.SubClassName(classID, subclassID)
  if not classID or not subclassID then return nil end
  local name = ns.Try(ItemCall("GetItemSubClassInfo"), classID, subclassID)
  if type(name) == "string" and name ~= "" then return name end
  return nil
end

-- The recipe's own name. A recipe id is not a spell id, so GetSpellInfo knows nothing
-- about it in this client: the trade skill API is the one that can answer, and it is the
-- same name the native profession window prints. Everything downstream - search, the group
-- headers, the slot read out of "Enchant Chest - ..." - hangs off this, so it is cached.
local recipeNames = {}

function Item.RecipeName(recipeID)
  if not recipeID then return nil end
  local cached = recipeNames[recipeID]
  if cached then return cached end
  local name
  local ui = rawget(_G, "C_TradeSkillUI")
  local getInfo = ui and rawget(ui, "GetRecipeInfo")
  if getInfo then
    local info = ns.Try(getInfo, recipeID)
    if type(info) == "table" then name = info.name or info.recipeName end
  end
  if type(name) ~= "string" or name == "" then
    name = select(1, ns.Try(GetSpellInfo, recipeID))
  end
  if type(name) == "string" and name ~= "" then
    -- Only successes are kept: a recipe the client cannot name yet may be namable later.
    recipeNames[recipeID] = name
    return name
  end
  return nil
end

-- Everything known about one recipe's output, cached by item id.
--   { itemID, name, type, sub, classID, subclassID, loc, slot, armor, role, done }
function Item.For(recipeID)
  if not recipeID then return nil end
  local cache = Cache()
  local itemID = Item.ItemID(recipeID)
  local entry

  if itemID then
    entry = cache[itemID]
    if not entry then
      entry = { itemID = itemID }
      cache[itemID] = entry
    end
    if entry.done and not entry.roles then entry.done = false end
    -- A food cached before sections were read from tooltips is recomputed once.
    if entry.done and entry.sub == "Food & Drink" and not entry.section then entry.done = false end
    if not entry.done then
      local name, _, _, _, _, itemType, itemSub, _, equipLoc = ns.Try(GetItemInfo, itemID)
      local classID, subclassID, instantLoc = Instant(itemID)
      if not equipLoc then equipLoc = instantLoc end
      if name or classID then
        entry.name = name
        entry.recipeName = Item.RecipeName(recipeID)
        entry.classID, entry.subclassID = classID, subclassID
        entry.type = itemType or Item.ClassName(classID)
        entry.sub = itemSub or Item.SubClassName(classID, subclassID)
        local loc = equipLoc
        -- The client returns "" for items that cannot be equipped, and "" is truthy, so an
        -- empty string used to be stored as an equip slot - that is what put a Slot filter
        -- with one junk value on Cooking.
        if loc == "" then loc = nil end
        if loc and loc:find("^INVTYPE_NON_EQUIP") then
          -- The vellum an enchant is sold on is not where the enchant goes. Drop the token
          -- and let the name answer instead, or the row reads "INVTYPE_NON_EQUIP_IGNORE".
          entry.nonEquip = true
          loc = nil
        end
        -- Reading a slot out of the name is an enchant trick: the vellum is not where the
        -- enchant goes. Doing it for every item gave food and potions slots they do not
        -- have ("Leg of X" is a leg, not a leg slot), which is a filter full of nonsense.
        if not loc and name and (entry.nonEquip or name:find("^Enchant")) then
          loc = Item.SlotFromName(name)
        end
        entry.loc = loc
        entry.slot = SLOTS[loc or ""]
        if ARMOR[itemSub or ""] then entry.armor = itemSub end
        local text = Item.ItemText(itemID)
        -- Food is the one thing whose stat words say nothing about who wants it: "Increases
        -- your Agility" tagged a squid as melee, which is what put a Role filter on Cooking.
        -- Everything else keeps its tags, because an elixir that gives Spirit really is for
        -- healers and a flask of spell power really is for casters.
        local food = entry.sub == "Food & Drink"
        entry.roles = food and {} or Merge(Item.Tags(text), Item.Tags(ScanRecipe(recipeID)))
        -- Only food: a vellum's tooltip also says "Intellect", and that is not a section.
        entry.section = entry.sub == "Food & Drink" and Item.StatSection(text) or nil
        Widen(entry)
        entry.role = Item.Primary(entry.roles)
        -- Nothing readable anywhere: the row must still be reachable, so the filter keeps
        -- it and the tag says why.
        entry.unknown = Empty(entry.roles)
        entry.done = true
      end
    end
    return entry
  end

  -- No output item: an enchant, or a recipe the client has not cached yet.
  local name = Item.RecipeName(recipeID)
  entry = cache["r" .. recipeID]
  if not entry then
    entry = { recipeID = recipeID }
    cache["r" .. recipeID] = entry
  end
  if not entry.done then
    entry.name = name
    entry.recipeName = name
    entry.loc = Item.SlotFromName(name)
    entry.slot = SLOTS[entry.loc or ""]
    entry.roles = Item.Tags(ScanRecipe(recipeID))
    Widen(entry)
    entry.role = Item.Primary(entry.roles)
    entry.unknown = Empty(entry.roles)
    entry.done = (name ~= nil)
  end
  return entry
end

function Item.Role(recipeID)
  local entry = Item.For(recipeID)
  return entry and entry.role or nil
end

function Item.Slot(recipeID)
  local entry = Item.For(recipeID)
  return entry and entry.slot or nil
end

function Item.Armor(recipeID)
  local entry = Item.For(recipeID)
  return entry and entry.armor or nil
end

function Item.Name(recipeID)
  local entry = Item.For(recipeID)
  if entry and entry.name then return entry.name end
  return Item.RecipeName(recipeID)
end

-- What a recipe costs ---------------------------------------------------------

-- Reagents for one recipe, by id. The 3.3.5 client only answers per index inside the open
-- window, so the by-id call is tried first and the window is searched as the fallback; a
-- book stored from a link has no window, and then this returns nothing rather than guessing.
--   { { itemID, count, name, have }, ... }
local reagents = {}

-- The client's schematic is the answer the profession window itself draws from, and it
-- answers by recipe id: a book captured from a chat link can be expanded without that
-- recipe's window ever having been open on this character.
--   { reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 10940 } } } } }
local function ReagentsFromSchematic(recipeID)
  local ui = rawget(_G, "C_TradeSkillUI")
  local get = ui and rawget(ui, "GetRecipeSchematic")
  if not get then return nil end
  local schematic = ns.Try(get, recipeID, false)
  if type(schematic) ~= "table" then return nil end
  local out = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local first = type(slot.reagents) == "table" and slot.reagents[1] or nil
    local itemID = type(first) == "table" and (first.itemID or first.reagentID) or nil
    if itemID then
      out[#out + 1] = { itemID = itemID, count = tonumber(slot.quantityRequired) or 1 }
    end
  end
  if #out == 0 then return nil end
  return out
end

-- Ids only from the client, so the name and the player's own count are filled in here.
local function Enrich(list)
  for _, reagent in ipairs(list) do
    if not reagent.name then
      reagent.name = select(1, ns.Try(GetItemInfo, reagent.itemID))
    end
    if reagent.have == nil then
      local count = ns.Try(GetItemCount, reagent.itemID)
      if type(count) == "number" then reagent.have = count end
    end
  end
  return list
end

-- The schematic only: the answer the client gives by recipe id, with no guessing from a
-- window that may be showing a different profession. This is the one a tooltip may trust
-- over a book's own record.
function Item.Schematic(recipeID)
  if not recipeID then return nil end
  local list = ReagentsFromSchematic(recipeID)
  return list and Enrich(list) or nil
end

local function ReagentsByID(recipeID)
  local schematic = Item.Schematic(recipeID)
  if schematic then return schematic end
  local ui = rawget(_G, "C_TradeSkillUI")
  local get = ui and rawget(ui, "GetRecipeReagents")
  if not get then return nil end
  local list = ns.Try(get, recipeID)
  if type(list) ~= "table" then return nil end
  local out = {}
  for _, reagent in ipairs(list) do
    if type(reagent) == "table" then
      local id = reagent.reagentID or reagent.itemID or reagent.id
      local count = reagent.quantity or reagent.count or reagent.numRequired
      if id then out[#out + 1] = { itemID = id, count = tonumber(count) or 1 } end
    elseif type(reagent) == "number" then
      out[#out + 1] = { itemID = reagent, count = 1 }
    end
  end
  if #out == 0 then return nil end
  return Enrich(out)
end

local function ReagentsFromWindow(recipeID)
  local numRecipes = rawget(_G, "GetNumTradeSkills")
  if type(numRecipes) ~= "function" then return nil end
  local total = ns.Try(numRecipes) or 0
  for index = 1, total do
    local kind = select(2, ns.Try(rawget(_G, "GetTradeSkillInfo"), index))
    if kind ~= "header" then
      local link = ns.Try(rawget(_G, "GetTradeSkillRecipeLink"), index)
      if link and ns.Link.RecipeID(link) == recipeID then
        local numReagents = rawget(_G, "GetTradeSkillNumReagents")
        local count = numReagents and (ns.Try(numReagents, index) or 0) or 0
        local out = {}
        for i = 1, count do
          local name, _, required, available =
            ns.Try(rawget(_G, "GetTradeSkillReagentInfo"), index, i)
          local itemLink = ns.Try(rawget(_G, "GetTradeSkillReagentItemLink"), index, i)
          out[#out + 1] = {
            itemID = ns.Link.ItemID(itemLink),
            name = name,
            count = required or 1,
            have = available,
          }
        end
        if #out == 0 then return nil end
        return out
      end
    end
  end
  return nil
end

function Item.Reagents(recipeID)
  if not recipeID then return nil end
  local cached = reagents[recipeID]
  if cached then return cached end
  local list = ReagentsByID(recipeID) or ReagentsFromWindow(recipeID)
  if list then reagents[recipeID] = list end
  return list
end

-- What the recipe does, in the client's own words: "Permanently enchants boots to increase
-- Stamina by 7." The client's own GuildProfessionsRecipes calls it with an empty schematic
-- and a nil quality, so those two arguments are part of the call, not decoration.
local function DescriptionByID(recipeID)
  local ui = rawget(_G, "C_TradeSkillUI")
  local get = (ui and rawget(ui, "GetRecipeDescription")) or rawget(_G, "GetRecipeDescription")
  local text = get and ns.Try(get, recipeID, {}, nil)
  if type(text) == "string" and text ~= "" then return text end
  -- A recipe id is not a spell id on every client, but where it is, the spell carries the
  -- same description the window shows.
  local spell = rawget(_G, "C_Spell")
  local desc = (spell and rawget(spell, "GetSpellDescription")) or rawget(_G, "GetSpellDescription")
  text = desc and ns.Try(desc, recipeID)
  if type(text) == "string" and text ~= "" then return text end
  return nil
end

Item.Description = DescriptionByID

local function ToolsByID(recipeID)
  local ui = rawget(_G, "C_TradeSkillUI")
  local get = (ui and rawget(ui, "GetRecipeTools")) or rawget(_G, "GetRecipeTools")
  if not get then return nil end
  local list = ns.Try(get, recipeID)
  if type(list) ~= "table" then return nil end
  local names = {}
  for _, tool in ipairs(list) do
    if type(tool) == "string" then
      if tool ~= "" then names[#names + 1] = tool end
    elseif type(tool) == "table" then
      local name = tool.name or tool.toolName
      if type(name) == "string" and name ~= "" then names[#names + 1] = name end
    end
  end
  if #names == 0 then return nil end
  return names
end

-- Everything the profession window's tooltip shows for one recipe. The scan records it next
-- to the ids because the client answers these by window index only, and a book opened from
-- a link has no window to ask.
--   { desc = string, tools = { name, ... }, reagents = { { itemID, count, name, have }, ... } }
function Item.Details(recipeID, meta)
  if not recipeID then return nil end
  local out = {}
  -- The client by recipe id first: that is the window's own source, and it works for a book
  -- captured from a chat link that no character has ever opened a window for.
  out.reagents = Item.Schematic(recipeID)
  out.desc = DescriptionByID(recipeID)
  out.tools = ToolsByID(recipeID)
  -- Then whatever a scan recorded, for the fields the client will not answer by id.
  local stored = (type(meta) == "table" and meta[recipeID]) or Item.Cached(recipeID)
  if type(stored) == "table" then
    if type(meta) == "table" then Item.Remember(recipeID, stored) end
    out.desc = out.desc or stored.d
    out.tools = out.tools or stored.t
    if not out.reagents and type(stored.r) == "table" and #stored.r > 0 then
      local list = {}
      for _, reagent in ipairs(stored.r) do
        local itemID, count = reagent[1], reagent[2]
        if itemID then
          local have = ns.Try(GetItemCount, itemID)
          list[#list + 1] = {
            itemID = itemID,
            count = tonumber(count) or 1,
            name = select(1, ns.Try(GetItemInfo, itemID)),
            have = type(have) == "number" and have or nil,
          }
        end
      end
      if #list > 0 then out.reagents = list end
    end
  end
  -- The window path last: it answers by index, so it is only right when that window is
  -- actually open on this recipe, and wrong - not empty - when it is not.
  out.reagents = out.reagents or Item.Reagents(recipeID)
  if not (out.desc or out.tools or out.reagents) then return nil end
  return out
end

-- Copper. The vendor price is the eleventh value the client returns for an item; an auction
-- addon that answers GetSellValue is asked first, because that is the number the profession
-- window shows when one is installed.
function Item.Market(itemID)
  if not itemID then return nil end
  local get = rawget(_G, "GetSellValue")
  if type(get) == "function" then
    local value = ns.Try(get, itemID)
    if type(value) == "number" and value > 0 then return value end
  end
  -- Auctionator has no GetSellValue; it answers through its own API, and its own crafting
  -- window asks exactly this question, so the numbers match what the player already sees.
  local auctionator = rawget(_G, "Auctionator")
  local api = auctionator and auctionator.API and auctionator.API.v1
  local price = api and api.GetAuctionPriceByItemID
  if type(price) == "function" then
    local value = ns.Try(price, "ProfLink", itemID)
    if type(value) == "number" and value > 0 then return value end
  end
  return nil
end

-- Descriptions, tools and reagents seen for a recipe, from any book and any character. A
-- book captured from someone else's link carries ids only, so this is what lets the tooltip
-- on it show anything at all: the same recipe recorded by any character answers for all.
local DETAIL_LIMIT = 5000

local function DetailsCache()
  local db = DB()
  db.details = type(db.details) == "table" and db.details or {}
  return db.details
end

local function Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

function Item.Cached(recipeID)
  if not recipeID then return nil end
  local entry = DetailsCache()[recipeID]
  return type(entry) == "table" and entry or nil
end

-- The per-session caches: a recipe's name and its reagent list are asked once and kept. The
-- tests need them emptied between cases, or one case's client answers leak into the next.
function Item.Reset()
  for key in pairs(reagents) do reagents[key] = nil end
  for key in pairs(recipeNames) do recipeNames[key] = nil end
end

function Item.CacheSize()
  return Count(DetailsCache())
end

function Item.Remember(recipeID, entry)
  if not recipeID or type(entry) ~= "table" then return false end
  if not (entry.d or entry.t or entry.r) then return false end
  local cache = DetailsCache()
  if cache[recipeID] or Count(cache) < DETAIL_LIMIT then cache[recipeID] = entry end
  return true
end

function Item.Learn(meta)
  if type(meta) ~= "table" then return 0 end
  local cache, learned = DetailsCache(), 0
  for id, entry in pairs(meta) do
    if type(id) == "number" and type(entry) == "table"
      and (entry.d or entry.t or entry.r or entry.g)
      and (cache[id] or Count(cache) < DETAIL_LIMIT) then
      cache[id] = entry
      learned = learned + 1
    end
  end
  return learned
end

function Item.Price(itemID)
  if not itemID then return nil end
  local market = Item.Market(itemID)
  if market then return market end
  local _, _, _, _, _, _, _, _, _, _, sellPrice = ns.Try(GetItemInfo, itemID)
  if type(sellPrice) == "number" and sellPrice > 0 then return sellPrice end
  return nil
end

-- What one craft costs, in copper, and whether every price came from the auction house.
-- A reagent list already in hand (from Item.Details) is used as is, so a book with recorded
-- reagents costs the same as one the client can answer for.
function Item.Cost(recipeID, list)
  list = list or Item.Reagents(recipeID)
  if not list then return nil end
  local total, priced, market = 0, 0, false
  for _, reagent in ipairs(list) do
    local price = Item.Price(reagent.itemID)
    if price then
      total = total + price * (reagent.count or 1)
      priced = priced + 1
      if Item.Market(reagent.itemID) then market = true end
    end
  end
  if priced == 0 then return nil end
  return total, market, priced == #list
end
