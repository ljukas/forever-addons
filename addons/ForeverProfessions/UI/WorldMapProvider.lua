local ADDON_NAME, ns = ...

-- Draws known nodes on the world map through Blizzard's own map canvas pipeline, the
-- same way DeathMapDataProvider draws the corpse pin. Nodes are stored per zone map, so
-- they show when that zone is open.

local PIN_TEMPLATE = "ForeverProfessionsWorldPinTemplate"

-- Pins on one frame level draw layer by layer across all of them, so where two overlap, one's
-- ring cuts into the other's icon. Each pin gets a level of its own instead, from a range just
-- above archaeology dig sites (below quests, POIs and vignettes), the way Blizzard keeps its
-- vignette and quest pins apart. Past the range, pins share its top level.
local FRAME_LEVEL_TYPE = "PIN_FRAME_LEVEL_FOREVER_PROFESSIONS"
local FRAME_LEVEL_BELOW = "PIN_FRAME_LEVEL_DIG_SITE"
local FRAME_LEVEL_RANGE = 200

---@class ForeverProfessionsDataProviderMixin : MapCanvasDataProviderMixin
local DataProviderMixin = CreateFromMixins(MapCanvasDataProviderMixin)

-- Southern nodes draw over northern ones, so a pin is never covered by the one above it.
local function SouthLast(a, b)
	return a.y < b.y
end

function DataProviderMixin:OnAdded(owningMap)
	MapCanvasDataProviderMixin.OnAdded(self, owningMap)
	-- Should the range not fit, the pins share the dig sites' level, as before.
	local levels = owningMap:GetPinFrameLevelsManager()
	local added = levels:InsertFrameLevelAbove(FRAME_LEVEL_TYPE, FRAME_LEVEL_BELOW, FRAME_LEVEL_RANGE)
	self.frameLevelType = added and FRAME_LEVEL_TYPE or FRAME_LEVEL_BELOW
	ns.log("PINLEVEL", "own pin frame levels", added)
	ns.callbacks:RegisterCallback("NodesChanged", self.OnNodesChanged, self)
	ns.callbacks:RegisterCallback("OptionChanged", self.RefreshIfShown, self)
	ns.callbacks:RegisterCallback("SkillsChanged", self.OnSkillsChanged, self)
end

function DataProviderMixin:RemoveAllData()
	self:GetMap():RemoveAllPinsByTemplate(PIN_TEMPLATE)
end

function DataProviderMixin:RefreshAllData()
	self:RemoveAllData()
	if not ns.Options.Get("showWorldMap") then
		return
	end

	local map = self:GetMap()
	local nodes = {}
	ns.Layers.ForEachShownNode(map:GetMapID(), function(layer, name, _, x, y, count)
		table.insert(nodes, { layer = layer, name = name, x = x, y = y, count = count })
	end)
	table.sort(nodes, SouthLast)
	for index, node in ipairs(nodes) do
		local pin = map:AcquirePin(PIN_TEMPLATE, node.layer, node.name, node.count, self.frameLevelType, index)
		pin:SetPosition(node.x, node.y)
	end
end

-- The canvas refreshes every provider when it is shown, so a hidden map can wait.
function DataProviderMixin:RefreshIfShown()
	if self:GetMap():IsShown() then
		self:RefreshAllData()
	end
end

function DataProviderMixin:OnNodesChanged(mapID)
	if mapID == self:GetMap():GetMapID() then
		self:RefreshIfShown()
	end
end

function DataProviderMixin:OnSkillsChanged()
	for pin in self:GetMap():EnumeratePinsByTemplate(PIN_TEMPLATE) do
		---@cast pin ForeverProfessionsWorldPinMixin
		pin:RefreshSkillState()
	end
end

ns.OnInitialize(function()
	EventUtil.ContinueOnAddOnLoaded("Blizzard_WorldMap", function()
		WorldMapFrame:AddDataProvider(CreateFromMixins(DataProviderMixin))
	end)
end)
