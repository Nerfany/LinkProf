-- Static tables for the professions WoW Forever ships (no Jewelcrafting, no Inscription).

local _, ns = ...

local D = {}
ns.Data = D

-- Skill line -> English fallback name. The client's own name wins when it has one
-- (C_TradeSkillUI.GetTradeSkillDisplayName), because the client is localized.
D.SKILL_LINES = {
  [171] = "Alchemy",
  [164] = "Blacksmithing",
  [333] = "Enchanting",
  [202] = "Engineering",
  [182] = "Herbalism",
  [165] = "Leatherworking",
  [186] = "Mining",
  [393] = "Skinning",
  [197] = "Tailoring",
  [185] = "Cooking",
  [129] = "First Aid",
  [356] = "Fishing",
}

-- Which list filters mean anything for a profession. This is read off the client's own
-- addons, not guessed: each ForeverArtisan_<Profession> lists its categories and nothing
-- else, no client addon carries a tank/healer/caster/melee notion at all (Role is ours),
-- and the professions below have no gear to filter by armor or equip slot.
--   Alchemy 171      consumables only - a potion has no armor class, slot or role
--   Blacksmithing 164 / Leatherworking 165   all four; categories are slot-shaped
--   Cooking 185      food: no role, no armor, no slot; sections are named after the stat
--   Enchanting 333   the slot lives in the recipe name ("Enchant Chest - ..."), which is
--                    exactly what the category already splits on
--   Engineering 202  only goggles carry stats, so a role filter selects almost nothing
--   First Aid 129    bandages: no role, armor or slot
--   Tailoring 197    every output is cloth, so an armor filter has one value
D.FILTERS = {
  [171] = { role = false, armor = false, slot = false },
  [185] = { role = false, armor = false, slot = false },
  [333] = { armor = false, slot = false },
  [202] = { role = false },
  [129] = { role = false, armor = false, slot = false },
  [197] = { armor = false },
}

-- Primary first, then the secondaries; the order the profession list is shown in.
D.ORDER = { 171, 164, 333, 202, 182, 165, 186, 393, 197, 185, 129, 356 }

D.PRIMARY = {
  [171] = true, [164] = true, [333] = true, [202] = true, [182] = true,
  [165] = true, [186] = true, [393] = true, [197] = true,
}

D.ICONS = {
  [171] = "Interface\\Icons\\Trade_Alchemy",
  [164] = "Interface\\Icons\\Trade_BlackSmithing",
  [333] = "Interface\\Icons\\Trade_Engraving",
  [202] = "Interface\\Icons\\Trade_Engineering",
  [182] = "Interface\\Icons\\Trade_Herbalism",
  [165] = "Interface\\Icons\\INV_Misc_ArmorKit_17",
  [186] = "Interface\\Icons\\Trade_Mining",
  [393] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
  [197] = "Interface\\Icons\\Trade_Tailoring",
  [185] = "Interface\\Icons\\INV_Misc_Food_15",
  [129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
  [356] = "Interface\\Icons\\Trade_Fishing",
}

-- Every profession spell (all ranks, plus Smelting under Mining) -> skill line. A link's
-- spellID is one of these; that is how a link is resolved without a server round trip.
D.SPELL_TO_SKILL = {}
for skill, spells in pairs({
  [171] = { 2259, 3101, 3464, 11611 },   -- Alchemy
  [164] = { 2018, 3100, 3538, 9785 },    -- Blacksmithing
  [333] = { 7411, 7412, 7413, 13920 },   -- Enchanting
  [202] = { 4036, 4037, 4038, 12656 },   -- Engineering
  [165] = { 2108, 3104, 3811, 10662 },   -- Leatherworking
  [197] = { 3908, 3909, 3910, 12180 },   -- Tailoring
  [185] = { 2550, 3102, 3413, 18260 },   -- Cooking
  [129] = { 3273, 3274, 7924, 10846 },   -- First Aid
  [186] = { 2575, 2576, 3564, 10248, 2656 }, -- Mining (+ Smelting)
  [182] = { 2366, 2368, 3570, 11993 },   -- Herbalism
  [393] = { 8613, 8617, 8618, 10768 },   -- Skinning
  [356] = { 7620, 7731, 7732, 18248 },   -- Fishing
}) do
  for i = 1, #spells do
    D.SPELL_TO_SKILL[spells[i]] = skill
  end
end

-- Hard ceiling for one profession's recipe list. The largest Forever profession is far
-- below this; it exists so a malformed message cannot make us build an endless table.
D.MAX_RECIPES = 1000

local nameCache

function D.SkillName(skill)
  if not skill then return "?" end
  local getDisplay = C_TradeSkillUI and rawget(C_TradeSkillUI, "GetTradeSkillDisplayName")
  if getDisplay then
    local name = ns.Try(getDisplay, skill)
    if type(name) == "string" and name ~= "" then return name end
  end
  return D.SKILL_LINES[skill] or ("Skill " .. tostring(skill))
end

-- Localized profession name -> skill line. The cache depends on spell data, which is not
-- loaded on the first frame of a login, so a miss rebuilds it instead of caching the nil.
local function BuildNames()
  local cache = {}
  for skill in pairs(D.SKILL_LINES) do
    local display = D.SkillName(skill)
    if display then cache[display:lower()] = skill end
  end
  for spell, skill in pairs(D.SPELL_TO_SKILL) do
    local spellName = ns.Try(GetSpellInfo, spell)
    if spellName and not cache[spellName:lower()] then
      cache[spellName:lower()] = skill
    end
  end
  nameCache = cache
  return cache
end

function D.SkillByName(name)
  if type(name) ~= "string" or name == "" then return nil end
  local cache = nameCache or BuildNames()
  local skill = cache[name:lower()]
  if skill then return skill end
  return BuildNames()[name:lower()]
end

function D.IsSkill(skill)
  return type(skill) == "number" and D.SKILL_LINES[skill] ~= nil
end

-- The profession currently open, if any: the 3.3.5 window first, then the craft window
-- (Enchanting), then the modern one.
function D.CurrentSkill()
  local lineName = ns.Try(rawget(_G, "GetTradeSkillLine"))
  if type(lineName) == "string" and lineName ~= "" and lineName ~= "UNKNOWN" then
    local skill = D.SkillByName(lineName)
    if skill then return skill end
  end
  local craftName = ns.Try(rawget(_G, "GetCraftDisplaySkillLine"))
  if type(craftName) == "string" and craftName ~= "" then
    local skill = D.SkillByName(craftName)
    if skill then return skill end
  end
  local ui = C_TradeSkillUI
  local base = ui and ns.Try(ui.GetBaseProfessionInfo)
  if type(base) == "table" and D.IsSkill(base.professionID) then
    return base.professionID
  end
  return nil
end

-- A link carries a rank spell (e.g. 9785 = Blacksmithing rank 4), a skill line, or both.
function D.ResolveSkill(spell, skill)
  if D.IsSkill(skill) then return skill end
  if spell then return D.SPELL_TO_SKILL[spell] end
  return nil
end
