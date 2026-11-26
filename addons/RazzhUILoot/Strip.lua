local _, ns = ...

-- The tally strip: a small frame on the right edge of each of Blizzard's roll windows
-- (GroupLootFrame1..4) with the Need, Greed and Pass icons in a column and how many players
-- chose each. Hovering it lists the names, in a tooltip that opens to the right, so nothing we
-- draw reaches into the roll window above or below.
--
-- The choices come from loot history (C_LootHistory), which shares no ID with a roll window, so
-- ns.Tally.Match pairs them by item name. A pairing is kept until its roll window goes away:
-- the tally stays up while the window plays its roll animation, and two windows for the same
-- item can't swap drops when one of them is decided.

local NUM_ROLL_FRAMES = 4 -- NUM_GROUP_LOOT_FRAMES, local to Blizzard's GroupLootFrame.lua
local STRIP_WIDTH = 38
local STRIP_HEIGHT = 60
local ROW_HEIGHT = 17
local ICON_SIZE = 16
local WAITING = "Waiting"

-- The rows of the strip and the lines of the tooltip, top to bottom.
local CHOICES = {
	{ list = "need", atlas = "lootroll-icon-need", label = NEED },
	{ list = "greed", atlas = "lootroll-icon-greed", label = GREED },
	{ list = "pass", atlas = "lootroll-icon-pass", label = PASS },
}

local strips = {} -- [roll frame] = its strip, made on first use
local assigned = {} -- [rollID] = { encounterID =, lootListKey = }, while its roll window is up

local function RollFrame(index)
	return _G["GroupLootFrame" .. index]
end

-- Tooltip

local function NameList(infos)
	local names = {}
	for index, info in ipairs(infos) do
		local color = RAID_CLASS_COLORS[info.playerClass]
		names[index] = color and color:WrapTextInColorCode(info.playerName) or info.playerName
	end
	return table.concat(names, ", ")
end

local function FillTooltip(strip)
	local tally = strip.tally
	GameTooltip:ClearLines()
	local lines = 0
	for _, choice in ipairs(CHOICES) do
		local infos = tally[choice.list]
		if #infos > 0 then
			local icon = ("|A:%s:14:14|a "):format(choice.atlas)
			GameTooltip:AddLine(icon .. choice.label .. ": " .. NameList(infos), 1, 1, 1)
			lines = lines + 1
		end
	end
	if #tally.waiting > 0 then
		local gray = GRAY_FONT_COLOR
		GameTooltip:AddLine(WAITING .. ": " .. NameList(tally.waiting), gray.r, gray.g, gray.b)
		lines = lines + 1
	end
	if lines == 0 then
		GameTooltip:Hide()
	else
		GameTooltip:Show()
	end
end

local function ShowTooltip(strip)
	GameTooltip:SetOwner(strip, "ANCHOR_NONE")
	GameTooltip:SetPoint("TOPLEFT", strip, "TOPRIGHT", 2, 0)
	FillTooltip(strip)
end

-- Frame

local function CreateStrip(rollFrame)
	local strip = CreateFrame("Frame", nil, rollFrame)
	strip:SetSize(STRIP_WIDTH, STRIP_HEIGHT)
	strip:SetPoint("LEFT", rollFrame, "RIGHT", 2, 0)
	strip:EnableMouse(true)
	strip:Hide()

	local backdrop = CreateFrame("Frame", nil, strip, "TooltipBackdropTemplate")
	backdrop:SetAllPoints()
	backdrop:SetFrameLevel(strip:GetFrameLevel())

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

	strip:SetScript("OnEnter", ShowTooltip)
	strip:SetScript("OnLeave", GameTooltip_Hide)
	return strip
end

local function SetStrip(rollFrame, tally)
	local strip = strips[rollFrame]
	if not tally then
		if strip then
			strip.tally = nil
			if GameTooltip:IsOwned(strip) then
				GameTooltip:Hide()
			end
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
		count:SetText(number)
		count:SetTextColor((number > 0 and HIGHLIGHT_FONT_COLOR or DISABLED_FONT_COLOR):GetRGB())
	end
	strip:Show()
	if GameTooltip:IsOwned(strip) then
		FillTooltip(strip)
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
				if not issecretvalue(drop.lootListKey) and not issecretvalue(drop.itemHyperlink) then
					table.insert(drops, {
						encounterID = encounterID,
						lootListKey = drop.lootListKey,
						itemHyperlink = drop.itemHyperlink,
						decided = drop.winner ~= nil or drop.allPassed,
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
				local _, name = GetLootRollItemInfo(rollID)
				if name and not issecretvalue(name) then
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
	for _, drop in ipairs(CollectDrops()) do
		if not takenKeys[DropKey(drop)] then
			table.insert(freeDrops, drop)
		end
	end
	local matches = ns.Tally.Match(unassigned, freeDrops)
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
events:SetScript("OnEvent", QueueRefresh)

for index = 1, NUM_ROLL_FRAMES do
	local rollFrame = RollFrame(index)
	if rollFrame then
		rollFrame:HookScript("OnShow", QueueRefresh)
		rollFrame:HookScript("OnHide", QueueRefresh)
	end
end
