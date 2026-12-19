-- Profession links, both shapes the client has used.
--
--   A (what chat carries):  trade:<spellID>:<rank>:<maxRank>:<GUID>:<bits>
--   B (GUID first):         trade:<GUID>:<spellID>:<skillLine>
--
-- A is the 3.3.5 link the client builds (GetTradeSkillListLink); its <bits> is a base64
-- bitmap, six recipes per character, indexed in DBC order. B is the short form some
-- backported clients and addons construct; the client opens a member's book from it
-- directly, which is why we re-issue a broken click as B before giving up on Blizzard.

local _, ns = ...

local Link = {}
ns.Link = Link

local GUID_PATTERN = "^Player%-%d+%-%x+$"

local function Integer(value, maximum)
  local n = tonumber(value)
  if n and n > 0 and n == math.floor(n) and n <= maximum then return n end
  return nil
end

function Link.IsGUID(value)
  return type(value) == "string" and value:match(GUID_PATTERN) ~= nil
end

-- Split a link body into fields. A trailing colon is appended so gmatch yields the last
-- field too; base64 never contains ':'.
local function Fields(body)
  local out = {}
  for field in (body .. ":"):gmatch("([^:]*):") do
    out[#out + 1] = field
  end
  return out
end

-- Accepts "trade:...", "|Htrade:...|h[...]|h" and a full coloured link.
function Link.Body(link)
  if type(link) ~= "string" then return nil end
  local body = link:match("|H(trade:[^|]+)|h")
  if body then return body end
  if link:match("^trade:") then return link end
  return nil
end

-- Returns { guid, spell, skill, rank, max, bits } or nil.
function Link.Parse(link)
  local body = Link.Body(link)
  if not body then return nil end
  local bodyOnly = body:sub(7) -- strip "trade:"
  local f = Fields(bodyOnly)
  if #f == 0 then return nil end

  -- B: GUID first.
  if Link.IsGUID(f[1]) and #f >= 2 then
    local spell = Integer(f[2], 2147483647)
    local skill = Integer(f[3], 2147483647)
    if not spell then return nil end
    return {
      guid = f[1],
      spell = spell,
      skill = ns.Data.ResolveSkill(spell, skill),
      rank = nil,
      max = nil,
      bits = nil,
    }
  end

  -- A: spell first.
  local spell = Integer(f[1], 2147483647)
  if not spell then return nil end
  local guid
  for i = 4, #f do
    if Link.IsGUID(f[i]) then guid = f[i] break end
  end
  local skill = ns.Data.SPELL_TO_SKILL[spell]
  if not skill then
    -- A link from a client whose spell ids we do not know: the fourth field may be the
    -- skill line instead of a GUID (seen on backports). Nothing else to go on.
    local candidate = Integer(f[3], 2147483647)
    if ns.Data.IsSkill(candidate) then skill = candidate end
  end
  if not skill then return nil end
  return {
    guid = guid,
    spell = spell,
    skill = skill,
    rank = Integer(f[2], 2147483647),
    max = Integer(f[3], 2147483647),
    bits = f[5],
  }
end

function Link.Build(guid, spell, skill)
  if not (Link.IsGUID(guid) and spell and skill) then return nil end
  return ("trade:%s:%d:%d"):format(guid, spell, skill)
end

-- The profession spell of the lowest rank, used when only a skill line is known.
local FIRST_SPELL = {}
for spell, skill in pairs(ns.Data.SPELL_TO_SKILL) do
  if not FIRST_SPELL[skill] or spell < FIRST_SPELL[skill] then FIRST_SPELL[skill] = spell end
end

function Link.SpellFor(skill)
  return FIRST_SPELL[skill]
end

-- "|Henchant:2963|h[...]|h" / "|Hspell:2963|h" -> 2963
function Link.RecipeID(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("enchant:(%d+)")) or tonumber(link:match("spell:(%d+)"))
end

-- "|cffa335ee|Hitem:1234:0:0:0:0:0:0:0|h[Thing]|h|r" -> 1234
function Link.ItemID(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

-- The base64 bitmap of a format-A link, as a list of set bit positions (1-based).
-- Kept for diagnostics: rendering from it needs the DBC order of the profession, which
-- the client does not expose for a profession the player does not have.
local ALPHABET = {}
do
  local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  for i = 1, #chars do ALPHABET[chars:sub(i, i)] = i - 1 end
end

function Link.DecodeBits(bits)
  if type(bits) ~= "string" or bits == "" then return nil end
  local out = {}
  for i = 1, #bits do
    local value = ALPHABET[bits:sub(i, i)]
    if not value then return nil end
    for bit = 0, 5 do
      if value % (2 ^ (bit + 1)) >= 2 ^ bit then
        out[#out + 1] = (i - 1) * 6 + bit + 1
      end
    end
  end
  return out
end
