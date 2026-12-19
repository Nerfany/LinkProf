-- How the window opens without a chat link: a minimap button, and a button on the
-- profession window itself. Both are plain buttons, so they work on any client that has
-- CreateFrame and the minimap.

local _, ns = ...

local DEFAULT_ANGLE = 220   -- lower-left, out of the way of the tracking buttons

-- math.atan2 is gone from Lua 5.3 and deprecated in 5.5, where math.atan takes the two
-- arguments instead. The probe has to use a point where the two differ: atan(1, -1) is
-- 135 degrees with two arguments and 45 with one, which is what 5.1 does.
local atan2
if math.abs((math.atan(1, -1) or 0) - 3 * math.pi / 4) < 1e-9 then
  atan2 = function(y, x) return math.atan(y, x) end
else
  atan2 = math.atan2
end

local ICON = "Interface\\Icons\\INV_Misc_Book_09"
local BORDER = "Interface\\Minimap\\MiniMap-TrackingBorder"

local button

-- Where the button sits, in degrees around the minimap centre. Dragging saves it, so it
-- stays where it was put.
local function SavedAngle()
  local db = ns.DB
  local settings = db and db.settings
  local angle = settings and tonumber(settings.minimapAngle)
  if not (angle and angle == angle and angle ~= math.huge) then return DEFAULT_ANGLE end
  return angle
end

-- Put the button on the minimap's rim. The minimap is round, so a corner anchor would put
-- it off the edge; the angle is measured from the minimap centre.
local function Place(self, angle)
  local minimap = rawget(_G, "Minimap")
  if not (minimap and minimap.GetWidth) then return false end
  local width = minimap:GetWidth() or 140
  local rad = math.rad(angle or SavedAngle())
  local radius = width / 2 + 6
  self:ClearAllPoints()
  self:SetPoint("CENTER", minimap, "CENTER",
    math.cos(rad) * radius, math.sin(rad) * radius)
  return true
end

-- Follow the cursor while the button is being dragged: the angle from the minimap centre
-- is the whole state, so the button never leaves the rim.
local function Track(self)
  local minimap = rawget(_G, "Minimap")
  local cursor = rawget(_G, "GetCursorPosition")
  if not (minimap and cursor and minimap.GetCenter) then return end
  local scale = minimap.GetEffectiveScale and minimap:GetEffectiveScale() or 1
  if not scale or scale == 0 then return end
  local x, y = cursor()
  if not (x and y) then return end
  x, y = x / scale, y / scale
  local cx, cy = minimap:GetCenter()
  if not (cx and cy) then return end
  local dx, dy = x - cx, y - cy
  if dx == 0 and dy == 0 then return end
  self.angle = math.deg(atan2(dy, dx))
  Place(self, self.angle)
end

local function Drop(self)
  self:SetScript("OnUpdate", nil)
  local angle = self.angle
  if not angle then return end
  self.angle = angle
  local db = ns.DB
  if db and db.settings then db.settings.minimapAngle = angle end
  Place(self, angle)
end

local function Tip(self)
  local tip = rawget(_G, "GameTooltip")
  if not (tip and tip.SetOwner) then return end
  tip:SetOwner(self, "ANCHOR_LEFT")
  tip:AddLine("ProfLink", 1, 0.85, 0.4)
  local players, books, recipes = ns.Store.Count()
  tip:AddLine(("%d characters, %d professions, %d recipes"):format(players, books, recipes),
    1, 1, 1)
  tip:AddLine("Click to open the browser", 0.8, 0.8, 0.8)
  tip:AddLine("Drag to move it around the minimap", 0.8, 0.8, 0.8)
  tip:Show()
end

local function Untip()
  local tip = rawget(_G, "GameTooltip")
  if tip and tip.Hide then tip:Hide() end
end

local function MakeButton()
  if button then return button end
  local minimap = rawget(_G, "Minimap")
  if not (minimap and CreateFrame) then return nil end

  button = ns.Try(CreateFrame, "Button", "ProfLinkMinimapButton", minimap)
  if not button then return nil end
  button:SetWidth(32)
  button:SetHeight(32)
  if button.SetFrameStrata then button:SetFrameStrata("MEDIUM") end
  -- Above the minimap's own buttons (zoom, tracking, calendar), below the tooltip.
  if button.SetFrameLevel then
    local base = (minimap.GetFrameLevel and minimap:GetFrameLevel()) or 1
    button:SetFrameLevel(base + 10)
  end

  -- Blizzard's own minimap buttons put the icon at TOPLEFT + (7, -6) at 21x21 and the ring
  -- at TOPLEFT at 56x56. The ring is not drawn centred in its texture - it sits in the
  -- upper-left of the canvas - so anchoring both to the centre, which looks equivalent and
  -- is not, leaves the icon outside the hole.
  local icon = button:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture(ICON)
  icon:SetPoint("TOPLEFT", 7, -6)
  icon:SetWidth(21)
  icon:SetHeight(21)

  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture(BORDER)
  border:SetPoint("TOPLEFT", 0, 0)
  border:SetWidth(56)
  border:SetHeight(56)

  -- Hovering lights the ring itself. The zoom-button glow Blizzard uses is a blue circle
  -- that reads as a second button when two of them sit close together, so it is not used:
  -- the highlight shares the border's anchors and can never drift from it.
  local highlight = button:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetTexture(BORDER)
  highlight:SetAllPoints(border)
  if highlight.SetBlendMode then highlight:SetBlendMode("ADD") end

  Place(button)

  button:RegisterForDrag("LeftButton")
  button:SetScript("OnDragStart", function(self)
    self.angle = SavedAngle()
    self:SetScript("OnUpdate", Track)
  end)
  button:SetScript("OnDragStop", Drop)
  button:SetScript("OnClick", function()
    if ns.UI and ns.UI.ToggleBrowser then ns.UI.ToggleBrowser() end
  end)
  button:SetScript("OnEnter", Tip)
  button:SetScript("OnLeave", Untip)
  return button
end

-- The profession window gets its own button, so the book you are looking at is one click
-- away from the browser.
local function AddTradeButton()
  local trade = rawget(_G, "TradeSkillFrame")
  if not trade or not CreateFrame or trade.profLinkButton then return end
  local b = ns.Try(CreateFrame, "Button", "ProfLinkTradeButton", trade, "UIPanelButtonTemplate")
  if not b then return end
  b:SetWidth(76)
  b:SetHeight(20)
  b:SetPoint("TOPRIGHT", trade, "TOPRIGHT", -34, -34)
  b:SetText("ProfLink")
  b:SetScript("OnClick", function()
    if ns.UI and ns.UI.OpenOwn then ns.UI.OpenOwn() end
  end)
  trade.profLinkButton = b
end

ns.On("ProfLink_Ready", function()
  MakeButton()
  AddTradeButton()
end)

ns.On("PLAYER_ENTERING_WORLD", function()
  if not button then MakeButton() end
  if button then Place(button) end
  AddTradeButton()
end)

ns.On("TRADE_SKILL_SHOW", AddTradeButton)

ns.Watch("PLAYER_ENTERING_WORLD")
ns.Watch("TRADE_SKILL_SHOW")
