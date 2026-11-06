local ADDON_NAME, ns = ...

-- Shared by the world map and minimap pins (UI/Pin.xml).
---@class ForeverProfessionsPinMixin : Frame
---@field Icon Texture
---@field Border Texture
---@field nodeName string
---@field timesGathered number
ForeverProfessionsPinMixin = {}

-- Item icons have a dark border baked into their edges, trimmed off so it doesn't show as a rim
-- inside the round mask (Blizzard crops by 1/16 to 5/64 in places, e.g. Blizzard_AutoQuestPopUpTracker).
local ITEM_CROP = 0.08

-- The icon of the item the node gives (Data/GatherNodes.lua), or the layer's tracking atlas
-- when the node isn't listed or the client has no icon for its item.
local function SetIcon(texture, layer, nodeName)
	local node = ns.GatherNodes[nodeName]
	local icon = node and C_Item.GetItemIconByID(node.item)
	if icon then
		texture:SetTexture(icon)
		texture:SetTexCoord(ITEM_CROP, 1 - ITEM_CROP, ITEM_CROP, 1 - ITEM_CROP)
	else
		if ns.dev.enabled then
			local why = node and "no icon for item " .. node.item or "not in GatherNodes"
			ns.dev:LogOnce("icon " .. nodeName, "ICON", nodeName, why, "using", layer.atlas)
		end
		-- Without resetTexCoords the atlas would keep an earlier item icon's crop (as Blizzard notes in
		-- SetItemButtonTexture_Base).
		texture:SetAtlas(layer.atlas, false, nil, true)
	end
end

-- Pins are pooled and minimap pins are set again on every update, so the icon is only looked
-- up when the node changes.
function ForeverProfessionsPinMixin:SetNode(layer, nodeName, timesGathered)
	if self.nodeName ~= nodeName then
		SetIcon(self.Icon, layer, nodeName)
	end
	self.nodeName = nodeName
	self.timesGathered = timesGathered
	self:RefreshSkillState()
end

-- Too low to gather: the gold ring turns red and the icon greys out. Pins are pooled,
-- so the normal state is always reapplied too.
function ForeverProfessionsPinMixin:RefreshSkillState()
	local tooLow = ns.Professions.IsTooLow(self.nodeName)
	self.Icon:SetDesaturated(tooLow)
	self.Border:SetDesaturated(tooLow)
	self.Border:SetVertexColor((tooLow and RED_FONT_COLOR or WHITE_FONT_COLOR):GetRGB())
end

-- The minimap's own tooltip follows the cursor, so minimap pins do the same.
function ForeverProfessionsPinMixin:GetTooltipAnchor()
	return "ANCHOR_CURSOR"
end

function ForeverProfessionsPinMixin:OnMouseEnter()
	ns.Tooltip.ShowNode(GameTooltip, self, self:GetTooltipAnchor(), self.nodeName, self.timesGathered)
end

function ForeverProfessionsPinMixin:OnMouseLeave()
	GameTooltip:Hide()
end

-- A pin released from its pool while hovered never gets OnMouseLeave.
function ForeverProfessionsPinMixin:HideOwnedTooltip()
	if GameTooltip:IsOwned(self) then
		GameTooltip:Hide()
	end
end

-- On the minimap a pin marks a node gathered before, which may not be there now, so it must
-- not pass for one the minimap's tracking shows: a gray, see-through ghost of the world map pin
-- (drawn smaller by UI/MinimapPins.lua). Its ring still turns red when the skill is too low.
local MINIMAP_ALPHA = 0.55

---@class ForeverProfessionsMinimapPinMixin : ForeverProfessionsPinMixin
ForeverProfessionsMinimapPinMixin = CreateFromMixins(ForeverProfessionsPinMixin)

function ForeverProfessionsMinimapPinMixin:OnLoad()
	self:SetAlpha(MINIMAP_ALPHA)
end

function ForeverProfessionsMinimapPinMixin:RefreshSkillState()
	ForeverProfessionsPinMixin.RefreshSkillState(self)
	self.Icon:SetDesaturated(true)
	self.Border:SetDesaturated(true)
end

---@class ForeverProfessionsWorldPinMixin : ForeverProfessionsPinMixin, MapCanvasPinMixin
ForeverProfessionsWorldPinMixin = CreateFromMixins(MapCanvasPinMixin, ForeverProfessionsPinMixin)

function ForeverProfessionsWorldPinMixin:OnLoad()
	self:SetScalingLimits(1, 0.5, 0.75)
end

-- Arguments after the template name in AcquirePin. The frame level type and this pin's index in
-- it come from UI/WorldMapProvider.lua; the canvas applies them when the pin is positioned.
function ForeverProfessionsWorldPinMixin:OnAcquired(layer, nodeName, timesGathered, frameLevelType, frameLevelIndex)
	self:UseFrameLevelType(frameLevelType, frameLevelIndex)
	self:SetNode(layer, nodeName, timesGathered)
end

function ForeverProfessionsWorldPinMixin:OnReleased()
	self:HideOwnedTooltip()
	MapCanvasPinMixin.OnReleased(self)
end

-- The map canvas calls this on pins under the gamepad cursor. The highlight here is a
-- plain HIGHLIGHT layer, so there is nothing to lock.
function ForeverProfessionsWorldPinMixin:SetHighlightLocked() end

-- Like Blizzard's corpse pin: open the tooltip on the side facing the map's centre.
function ForeverProfessionsWorldPinMixin:GetTooltipAnchor()
	local x = self:GetCenter()
	local parentX = self:GetParent():GetCenter()
	return x > parentX and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
end
