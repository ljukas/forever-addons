local _, ns = ...

-- Lets the player choose in Edit Mode where the roll windows appear, through LibEditMode (fetched
-- into Libs/ by scripts/libs.sh, loaded namespaced as ns.LibEditMode). The Edit Mode box stands
-- for the first roll window; further windows stack from it, 100 px apart: upwards as Blizzard
-- stacks them, downwards when the box is in the top half of the screen. The place is kept per Edit Mode layout in RazzhUILootDB.rolls (Database.lua), like
-- Blizzard's own systems; the per-layout store follows RazzhUIQuestXP's EditMode.lua.
--
-- Blizzard's GroupLootContainer is a managed frame in the bottom-of-screen layout, and it places
-- the roll windows itself in GroupLootContainer_Update. We leave the container alone and, after
-- that function has run (hooksecurefunc), anchor the roll windows to our box instead. A layout
-- with no saved place is not touched at all: the windows stay where Blizzard puts them.
local LEM = ns.LibEditMode
local L = ns.L

local ROW_HEIGHT = 100 -- GroupLootContainer's reservedSize
local DEFAULTS = { point = "BOTTOM", x = 0, y = 200 }

-- The Edit Mode box: the size of a roll window, shown only while Edit Mode is open.
local anchor = CreateFrame("Frame", nil, UIParent)
anchor:SetSize(277, 67)
anchor:SetPoint(DEFAULTS.point, UIParent, DEFAULTS.point, DEFAULTS.x, DEFAULTS.y)
anchor:SetClampedToScreen(true)
anchor:Hide()

local POINTS = {
	CENTER = true,
	TOP = true,
	BOTTOM = true,
	LEFT = true,
	RIGHT = true,
	TOPLEFT = true,
	TOPRIGHT = true,
	BOTTOMLEFT = true,
	BOTTOMRIGHT = true,
}

-- What a saved value must be to be used; anything else reads as its default.
local VALID = {
	point = function(value)
		return POINTS[value] == true
	end,
	x = function(value)
		return type(value) == "number"
	end,
	y = function(value)
		return type(value) == "number"
	end,
}

-- This character, for keys of its character-specific layouts: another character may have a
-- layout of the same name. Nil when the client keeps the player's GUID secret.
local characterKey

-- The saved entries. A DB written by a newer version of the addon may not have the table this
-- version expects; then nothing is read or saved this session.
local function Store()
	local store = ns.db.rolls
	if type(store) == "table" then
		return store
	end
	return nil
end

-- The DB key for a layout: its name, plus this character for a character-specific layout. The
-- preset layouts (Modern, Classic) aren't in GetLayouts and are shared by every character, as in
-- Edit Mode. Nil for a character-specific layout while this character is unknown, so its place
-- is neither read from nor saved to another character's shared entry.
local function Key(layoutName)
	if not layoutName then
		return nil
	end
	for _, layout in ipairs(C_EditMode.GetLayouts().layouts) do
		if layout.layoutName == layoutName and layout.layoutType == Enum.EditModeLayoutType.Character then
			return characterKey and (layoutName .. " @ " .. characterKey) or nil
		end
	end
	return layoutName
end

-- The layout's saved place as { point, x, y } with invalid fields replaced by their defaults, or
-- nil when the layout has none: the roll windows then stay where Blizzard puts them.
local function Saved(layoutName)
	local store = Store()
	local entryKey = Key(layoutName)
	local saved = store and entryKey and store[entryKey]
	if type(saved) ~= "table" then
		return nil
	end
	local place = {}
	for key, valid in pairs(VALID) do
		place[key] = valid(saved[key]) and saved[key] or DEFAULTS[key]
	end
	return place
end

-- Nothing is saved before layouts have loaded.
local function Save(layoutName, point, x, y)
	local store = Store()
	local entryKey = Key(layoutName)
	if not store or not entryKey then
		return
	end
	-- The default place is what Edit Mode's Reset Position hands over: the layout then has no
	-- place of its own again, and its roll windows go back to where Blizzard puts them.
	if point == DEFAULTS.point and x == DEFAULTS.x and y == DEFAULTS.y then
		store[entryKey] = nil
		ns.log("SAVE", entryKey, "reset")
		return
	end
	store[entryKey] = { point = point, x = x, y = y }
	ns.log("SAVE", entryKey, point, x, y)
end

-- The roll windows (GroupLootFrame1..4; NUM_GROUP_LOOT_FRAMES is local to Blizzard's file).
local ROLL_FRAMES = {}
for index = 1, 4 do
	local frame = _G["GroupLootFrame" .. index]
	if frame then
		ROLL_FRAMES[frame] = true
	end
end

-- Whether the roll windows follow our box (the active layout has a saved place).
local placed = false

-- Anchors the roll windows on screen: to our box when the layout has a place, else the way
-- GroupLootContainer_Update does it. Roll windows are plain frames, so this is allowed in combat.
local function PlaceRollFrames()
	local container = GroupLootContainer
	if not container or not container.rollFrames then
		return
	end
	-- The stack grows upwards, as Blizzard's does, unless the box is in the top half of the
	-- screen, where the second window on would leave it.
	local _, centerY = anchor:GetCenter()
	local direction = (centerY and centerY > UIParent:GetHeight() / 2) and -1 or 1
	for index, frame in pairs(container.rollFrames) do
		-- The container also stacks the bonus roll frames of later expansions; those stay put.
		if ROLL_FRAMES[frame] then
			frame:ClearAllPoints()
			if placed then
				frame:SetPoint("CENTER", anchor, "CENTER", 0, direction * ROW_HEIGHT * (index - 1))
			else
				frame:SetPoint("CENTER", container, "BOTTOM", 0, ROW_HEIGHT * (index - 1 + 0.5))
			end
		end
	end
end

local function Apply(layoutName)
	local place = Saved(layoutName)
	local wasPlaced = placed
	placed = place ~= nil
	place = place or DEFAULTS
	anchor:ClearAllPoints()
	anchor:SetPoint(place.point, UIParent, place.point, place.x, place.y)
	-- A layout without a place needs no pass unless the windows followed our box until now.
	if placed or wasPlaced then
		PlaceRollFrames()
	end
	if ns.dev.enabled then
		local applied = strjoin(" ", tostring(layoutName), tostring(placed), place.point, place.x, place.y)
		ns.dev:LogChanged("apply", applied, "EDITMODE", "apply", applied)
	end
end

hooksecurefunc("GroupLootContainer_Update", function()
	if placed then
		PlaceRollFrames()
	end
end)

-- The layout last applied: what a new layout is copied from when Edit Mode names no source.
local appliedLayoutName

-- The layouts seen so far, by type and name, to tell which one a "create" is about.
local knownLayouts = {}

local function LayoutID(layout)
	return layout.layoutType .. ":" .. layout.layoutName
end

local function RememberLayouts()
	wipe(knownLayouts)
	for _, layout in ipairs(C_EditMode.GetLayouts().layouts) do
		knownLayouts[LayoutID(layout)] = true
	end
end

-- The DB key for a layout from C_EditMode.GetLayouts, as Key gives for a name.
local function KeyOf(layout)
	if layout.layoutType == Enum.EditModeLayoutType.Character then
		return characterKey and (layout.layoutName .. " @ " .. characterKey) or nil
	end
	return layout.layoutName
end

ns.OnInitialize(function()
	-- Checked for secrecy before anything else touches it.
	local guid = UnitGUID("player")
	if not issecretvalue(guid) and guid then
		characterKey = guid
	end

	-- LibEditMode has already moved the box when this runs; the saved copy is new, and from now
	-- on this layout's roll windows follow the box. Its Reset Position button arrives here too,
	-- with the default place, which Save takes as "no place".
	local function OnMoved(_, layoutName, point, x, y)
		Save(layoutName, point, x, y)
		Apply(layoutName)
	end

	LEM:AddFrame(anchor, OnMoved, CopyTable(DEFAULTS), L.LOOT_ROLLS)

	LEM:RegisterCallback("enter", function()
		ns.log("EDITMODE", "enter")
		anchor:Show()
	end)
	LEM:RegisterCallback("exit", function()
		ns.log("EDITMODE", "exit")
		anchor:Hide()
	end)

	-- Fires at login once the layouts have loaded, and on every layout switch.
	LEM:RegisterCallback("layout", function(layoutName)
		ns.log("EDITMODE", "layout", layoutName, "key", Key(layoutName))
		RememberLayouts()
		appliedLayoutName = layoutName
		Apply(layoutName)
	end)

	-- A new layout starts with the place of the layout it was copied from, if that has one.
	-- LibEditMode names the last layout in the list as the new one, but Blizzard inserts a new
	-- account layout before the character layouts (EditModeManagerFrameMixin:MakeNewLayout), so
	-- the new one is found here: the layout not seen before. An entry that exists is never
	-- replaced. Only a row's Copy button names a source; "New Layout" and saving a preset as a new
	-- layout copy the active one without saying so (EditModeManagerFrame:ShowNewLayoutDialog with
	-- no argument), so then the source is the layout last applied.
	LEM:RegisterCallback("create", function(_, _, sourceLayoutName)
		sourceLayoutName = sourceLayoutName or appliedLayoutName
		local store = Store()
		local sourceKey = Key(sourceLayoutName)
		local source = store and sourceKey and store[sourceKey]
		for _, layout in ipairs(C_EditMode.GetLayouts().layouts) do
			local newKey = KeyOf(layout)
			if store and newKey and not knownLayouts[LayoutID(layout)] and store[newKey] == nil then
				store[newKey] = type(source) == "table" and CopyTable(source) or nil
				ns.log("EDITMODE", "create", newKey, "from", sourceLayoutName)
			end
		end
		RememberLayouts()
	end)

	-- The layout already has its new name, so Key finds its type; the old key has the same type.
	LEM:RegisterCallback("rename", function(oldLayoutName, newLayoutName)
		local store = Store()
		local newKey = Key(newLayoutName)
		if not store or not newKey then
			return
		end
		local oldKey = newKey == newLayoutName and oldLayoutName or (oldLayoutName .. newKey:sub(#newLayoutName + 1))
		if store[oldKey] ~= nil and store[newKey] == nil then
			store[newKey] = store[oldKey]
			store[oldKey] = nil
		end
		ns.log("EDITMODE", "rename", oldKey, newKey)
		RememberLayouts()
	end)

	-- The layout is gone, so its type is unknown: this character's entry if it has one, else the
	-- shared one. While this character is unknown nothing is deleted; a stale entry is harmless.
	LEM:RegisterCallback("delete", function(layoutName)
		local store = Store()
		if not store or not characterKey then
			return
		end
		local characterEntry = layoutName .. " @ " .. characterKey
		local key = store[characterEntry] ~= nil and characterEntry or layoutName
		store[key] = nil
		ns.log("EDITMODE", "delete", key)
		RememberLayouts()
	end)

	appliedLayoutName = LEM:GetActiveLayoutName()
	Apply(appliedLayoutName)
	if LEM:IsInEditMode() then
		anchor:Show()
	end
end)
