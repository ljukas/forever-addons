local _, ns = ...

-- The tally strip: a small frame on the right edge of each of Blizzard's roll windows
-- (GroupLootFrame1..4) with the Need, Greed and Pass icons in a column and how many players
-- chose each. Hovering it lists the players, one per row, in a list that opens to the right of
-- the strip, so nothing we draw covers a roll window.
--
-- The choices come from loot history (C_LootHistory), keyed by encounter and loot list key. A
-- roll window knows only its roll ID, but START_LOOT_ROLL's lootHandle is the drop's loot list
-- key (seen in game, 27 November 2026, on every roll of a dungeon run), so that pairs them. A
-- roll whose handle we never saw (a /reload with rolls up) falls back to ns.Tally.Match, by item
-- name. A pairing is kept until its roll window goes away: the tally stays up while the window
-- plays its roll animation, and two windows for the same item can't swap drops.

local NUM_ROLL_FRAMES = 4 -- NUM_GROUP_LOOT_FRAMES, local to Blizzard's GroupLootFrame.lua
local STRIP_WIDTH = 38
local STRIP_HEIGHT = 60
local ROW_HEIGHT = 17
local ICON_SIZE = 16
-- The hover list's rows.
local HOVER_PADDING = 8
local HOVER_ROW_HEIGHT = 14
local HOVER_ICON_SIZE = 12
local HOVER_GAP = 4 -- icon to name
local HOVER_ROLL_GAP = 10 -- longest name to the roll numbers

-- The rows of the strip, top to bottom, and the order of the hover list.
local CHOICES = {
	{ list = "need", atlas = "lootroll-icon-need" },
	{ list = "greed", atlas = "lootroll-icon-greed" },
	{ list = "pass", atlas = "lootroll-icon-pass" },
}

local strips = {} -- [roll frame] = its strip, made on first use
local assigned = {} -- [rollID] = { encounterID =, lootListKey = }, while its roll window is up
local handles = {} -- [rollID] = START_LOOT_ROLL's lootHandle, until the roll is cancelled

local function RollFrame(index)
	return _G["GroupLootFrame" .. index]
end

-- Hover list

local hover -- the one list frame, made on first use and shared by the strips
local hoverOwner -- the strip it is showing for

local function HoverRow(index)
	local row = hover.rows[index]
	if not row then
		row = {}
		row.icon = hover:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(HOVER_ICON_SIZE, HOVER_ICON_SIZE)
		row.icon:SetPoint("TOPLEFT", HOVER_PADDING, -HOVER_PADDING - (index - 1) * HOVER_ROW_HEIGHT)
		row.name = hover:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", HOVER_GAP, 0)
		row.roll = hover:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall") -- Blizzard's yellow
		-- One point: its right edge on the list's right padding, level with the row's middle.
		local middle = -HOVER_PADDING - (index - 1) * HOVER_ROW_HEIGHT - HOVER_ICON_SIZE / 2
		row.roll:SetPoint("RIGHT", hover, "TOPRIGHT", -HOVER_PADDING, middle)
		hover.rows[index] = row
	end
	return row
end

-- One row per player: the choice's icon, the name in its class colour and, once the rolls are
-- in, the number rolled. Needs first, then greeds, then passes, then (gray, no icon) the
-- players still to choose.
local function FillHover(tally)
	local used = 0
	local nameWidth, rollWidth = 0, 0
	local function Add(info, atlas)
		used = used + 1
		local row = HoverRow(used)
		if atlas then
			row.icon:SetAtlas(atlas, TextureKitConstants.IgnoreAtlasSize)
		end
		row.icon:SetShown(atlas ~= nil)

		local color = atlas and RAID_CLASS_COLORS[info.playerClass] or GRAY_FONT_COLOR
		row.name:SetText(info.playerName)
		if color then
			row.name:SetTextColor(color.r, color.g, color.b)
		else
			row.name:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
		end
		row.name:Show()
		nameWidth = math.max(nameWidth, row.name:GetStringWidth())

		local roll = info.roll
		if roll and not issecretvalue(roll) then
			row.roll:SetText(tostring(roll))
			row.roll:Show()
			rollWidth = math.max(rollWidth, row.roll:GetStringWidth())
		else
			row.roll:Hide()
		end
	end

	for _, choice in ipairs(CHOICES) do
		for _, info in ipairs(tally[choice.list]) do
			Add(info, choice.atlas)
		end
	end
	for _, info in ipairs(tally.waiting) do
		Add(info, nil)
	end
	for index = used + 1, #hover.rows do
		local row = hover.rows[index]
		row.icon:Hide()
		row.name:Hide()
		row.roll:Hide()
	end

	local width = HOVER_PADDING * 2 + HOVER_ICON_SIZE + HOVER_GAP + nameWidth
	if rollWidth > 0 then
		width = width + HOVER_ROLL_GAP + rollWidth
	end
	hover:SetSize(width, HOVER_PADDING * 2 + used * HOVER_ROW_HEIGHT)
	hover:SetShown(used > 0)
end

local function ShowHover(strip)
	if not hover then
		-- A frame of our own, not GameTooltip: its rows need a smaller font and columns.
		---@class RazzhUILootHover : Frame
		---@field rows table[]
		hover = CreateFrame("Frame", nil, UIParent, "TooltipBackdropTemplate") --[[@as Frame]]
		hover:SetFrameStrata("TOOLTIP")
		hover:SetClampedToScreen(true)
		hover.rows = {}
	end
	hoverOwner = strip
	hover:ClearAllPoints()
	hover:SetPoint("TOPLEFT", strip, "TOPRIGHT", 2, 0)
	FillHover(strip.tally)
end

local function HideHover(strip)
	if hoverOwner == strip then
		hoverOwner = nil
		hover:Hide()
	end
end

-- Frame

local function CreateStrip(rollFrame)
	-- The template's backdrop art is a child at the strip's own level (useParentLevel), so the
	-- icons and counts below, regions of the strip, draw over it as on a tooltip.
	---@class RazzhUILootStrip : Frame
	---@field tally table?
	---@field counts table<string, FontString>
	local strip = CreateFrame("Frame", nil, rollFrame, "TooltipBackdropTemplate") --[[@as Frame]]
	strip:SetSize(STRIP_WIDTH, STRIP_HEIGHT)
	-- The roll window's border art reaches 4.5 px past the frame's right edge.
	strip:SetPoint("LEFT", rollFrame, "RIGHT", 6, 0)
	strip:EnableMouse(true)
	strip:SetMouseClickEnabled(false) -- hover only: clicks go through to the world
	strip:Hide()

	strip.counts = {}
	for index, choice in ipairs(CHOICES) do
		local icon = strip:CreateTexture(nil, "ARTWORK")
		icon:SetSize(ICON_SIZE, ICON_SIZE)
		icon:SetPoint("TOPLEFT", 5, -5 - (index - 1) * ROW_HEIGHT)
		icon:SetAtlas(choice.atlas, TextureKitConstants.IgnoreAtlasSize)

		local count = strip:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
		count:SetPoint("LEFT", icon, "RIGHT", 3, 0)
		strip.counts[choice.list] = count
	end

	strip:SetScript("OnEnter", ShowHover)
	strip:SetScript("OnLeave", HideHover)
	return strip
end

local function SetStrip(rollFrame, tally)
	local strip = strips[rollFrame]
	if not tally then
		if strip then
			strip.tally = nil
			HideHover(strip)
			strip:Hide()
		end
		return
	end

	if not strip then
		strip = CreateStrip(rollFrame)
		strips[rollFrame] = strip
	end
	strip.tally = tally
	for _, choice in ipairs(CHOICES) do
		local number = #tally[choice.list]
		local count = strip.counts[choice.list]
		count:SetText(tostring(number))
		count:SetTextColor((number > 0 and HIGHLIGHT_FONT_COLOR or DISABLED_FONT_COLOR):GetRGB())
	end
	strip:Show()
	if hoverOwner == strip then
		FillHover(tally)
	end
end

-- Data

-- Every drop in loot history, in the shape ns.Tally.Match takes, leaving out what can't be read.
local function CollectDrops()
	local drops = {}
	for _, encounter in ipairs(C_LootHistory.GetAllEncounterInfos()) do
		local encounterID = encounter.encounterID
		if not issecretvalue(encounterID) then
			for _, drop in ipairs(C_LootHistory.GetSortedDropsForEncounter(encounterID) or {}) do
				if
					not issecretvalue(drop.lootListKey)
					and not issecretvalue(drop.itemHyperlink)
					and not issecretvalue(drop.winner)
					and not issecretvalue(drop.allPassed)
					and not issecretvalue(drop.playerRollState)
				then
					-- A drop the player has answered has no roll window any more (the window
					-- closes on the click), so a new window never belongs to it. Without this,
					-- the second of two identical items would take the first one's drop.
					local answered = drop.playerRollState ~= Enum.EncounterLootDropRollState.NoRoll
					table.insert(drops, {
						encounterID = encounterID,
						lootListKey = drop.lootListKey,
						itemHyperlink = drop.itemHyperlink,
						decided = drop.winner ~= nil or drop.allPassed or answered,
					})
				end
			end
		end
	end
	return drops
end

local function DropKey(drop)
	return drop.encounterID .. ":" .. drop.lootListKey
end

-- The item name a roll's drop shows in its loot history link. The roll's own link has it in
-- full ("Cadet Belt of the Monkey"); GetLootRollItemLink is in no Forever doc or Blizzard file,
-- so it is used only if the client has it, with the roll window's name as the fallback.
local function RollItemName(rollID)
	local link = GetLootRollItemLink and GetLootRollItemLink(rollID)
	if type(link) == "string" and not issecretvalue(link) then
		local name = link:match("|h%[(.-)%]|h")
		if name then
			return name
		end
	end
	local _, name = GetLootRollItemInfo(rollID)
	if name and not issecretvalue(name) then
		return name
	end
end

-- Gives every roll window on screen that has no drop yet the drop ns.Tally.Match finds for it,
-- and forgets the drops of rolls that left the screen.
local function AssignDrops()
	local shown = {}
	local unassigned = {}
	for index = 1, NUM_ROLL_FRAMES do
		local rollFrame = RollFrame(index)
		local rollID = rollFrame and rollFrame:IsShown() and rollFrame.rollID
		if rollID then
			shown[rollID] = true
			if not assigned[rollID] then
				local name = RollItemName(rollID)
				if name then
					table.insert(unassigned, { rollID = rollID, name = name })
				end
			end
		end
	end

	local takenKeys = {}
	for rollID, drop in pairs(assigned) do
		if shown[rollID] then
			takenKeys[DropKey(drop)] = true
		else
			assigned[rollID] = nil
		end
	end
	if #unassigned == 0 then
		return
	end

	local freeDrops = {}
	local byHandle = {}
	for _, drop in ipairs(CollectDrops()) do
		if not takenKeys[DropKey(drop)] then
			table.insert(freeDrops, drop)
			-- Should two encounters ever share a key, the drop still being rolled on wins.
			if not byHandle[drop.lootListKey] or not drop.decided then
				byHandle[drop.lootListKey] = drop
			end
		end
	end

	-- By handle first; those drops are then out of the running for the rolls matched by name.
	local matches = {}
	local byName = {}
	for _, roll in ipairs(unassigned) do
		local drop = handles[roll.rollID] and byHandle[handles[roll.rollID]]
		if drop then
			matches[roll.rollID] = drop
			takenKeys[DropKey(drop)] = true
		else
			table.insert(byName, roll)
		end
	end
	if #byName > 0 then
		local nameDrops = {}
		for _, drop in ipairs(freeDrops) do
			if not takenKeys[DropKey(drop)] then
				table.insert(nameDrops, drop)
			end
		end
		for rollID, drop in pairs(ns.Tally.Match(byName, nameDrops)) do
			matches[rollID] = drop
		end
	end

	for _, roll in ipairs(unassigned) do
		local drop = matches[roll.rollID]
		assigned[roll.rollID] = drop
		if ns.dev.enabled then
			ns.dev:LogChanged(
				"match" .. roll.rollID,
				drop and DropKey(drop) or "none",
				"ROLLS",
				drop and "match" or "nomatch",
				"rollID=" .. roll.rollID,
				"key=" .. (drop and DropKey(drop) or "none"),
				roll.name
			)
		end
	end
end

local function Refresh()
	AssignDrops()
	for index = 1, NUM_ROLL_FRAMES do
		local rollFrame = RollFrame(index)
		if rollFrame then
			local rollID = rollFrame:IsShown() and rollFrame.rollID
			local drop = rollID and assigned[rollID]
			local info = drop and C_LootHistory.GetSortedInfoForDrop(drop.encounterID, drop.lootListKey)
			local tally = info and ns.Tally.Count(info.rollInfos)
			SetStrip(rollFrame, tally)
			if tally and ns.dev.enabled then
				local counts = ("%d/%d/%d/%d"):format(#tally.need, #tally.greed, #tally.pass, #tally.waiting)
				ns.dev:LogChanged("tally" .. rollID, counts, "ROLLS", "tally", "rollID=" .. rollID, counts)
			end
		end
	end
end

-- Several events arrive in one frame when a boss dies (a roll start and a drop update per item);
-- they share one refresh on the next frame.
local refreshPending = false

local function QueueRefresh()
	if refreshPending then
		return
	end
	refreshPending = true
	C_Timer.After(0, function()
		refreshPending = false
		Refresh()
	end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("START_LOOT_ROLL")
events:RegisterEvent("CANCEL_LOOT_ROLL")
events:RegisterEvent("CANCEL_ALL_LOOT_ROLLS")
events:RegisterEvent("LOOT_HISTORY_UPDATE_DROP")
events:RegisterEvent("LOOT_HISTORY_UPDATE_ENCOUNTER")
events:RegisterEvent("LOOT_HISTORY_CLEAR_HISTORY")
events:SetScript("OnEvent", function(_, event, rollID, _, lootHandle)
	if event == "START_LOOT_ROLL" then
		if lootHandle and not issecretvalue(lootHandle) and not issecretvalue(rollID) then
			handles[rollID] = lootHandle
		end
	elseif event == "CANCEL_LOOT_ROLL" then
		if not issecretvalue(rollID) then
			handles[rollID] = nil
		end
	elseif event == "CANCEL_ALL_LOOT_ROLLS" then
		wipe(handles)
	end
	QueueRefresh()
end)

for index = 1, NUM_ROLL_FRAMES do
	local rollFrame = RollFrame(index)
	if rollFrame then
		rollFrame:HookScript("OnShow", QueueRefresh)
		-- The strip goes at once: Blizzard can show the same frame again for a waiting roll
		-- before the queued refresh runs, and it must not come up with the old roll's counts.
		rollFrame:HookScript("OnHide", function(frame)
			SetStrip(frame, nil)
			QueueRefresh()
		end)
	end
end
