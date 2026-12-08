local ADDON_NAME, ns = ...
local L = ns.L

-- The list itself: a box on UIParent holding one line per cooldown (name, character, time left),
-- placed per Edit Mode layout (EditMode.lua), with the date it is ready in a tooltip and a right
-- click menu to hide a row or forget a character. Bound to nothing of Blizzard's. Everything here
-- is non-secure and makes no protected call: it is redrawn in combat. It is hidden while there is
-- nothing to show, except in Edit Mode, when a sample stands in so there is something to drag.

ns.List = {}

ns.List.DEFAULTS = {
	point = "TOPLEFT",
	x = 200,
	y = -200,
	fontSize = 10, -- GameFontNormalSmall's own size
}
local DEFAULTS = ns.List.DEFAULTS

local ROW_PADDING = 4 -- a row is this much taller than its text
local COLUMN_GAP = 10
local REFRESH_SECONDS = 30

local holder = CreateFrame("Frame", nil, UIParent)
holder:SetSize(1, 1)
holder:SetPoint(DEFAULTS.point, UIParent, DEFAULTS.point, DEFAULTS.x, DEFAULTS.y)
holder:Hide()
-- Like Blizzard's Edit Mode systems: a list this small could otherwise be dropped out of reach.
holder:SetClampedToScreen(true)
ns.List.holder = holder

local sampling = false -- Edit Mode is open
local frames = {} -- row frames, reused; frames[i] draws the i-th row
local needPassThrough = {} -- row frames created in combat, whose left clicks aren't passed on yet
local fontSize = DEFAULTS.fontSize -- the active layout's, see SetLayout

-- The list has no backdrop, so its text stands on the game world: an outline and a solid shadow
-- keep it readable on any ground. The face stays the template's, so a replaced UI font applies.
local function ApplyFont(fontString)
	local face = GameFontNormalSmall:GetFont()
	fontString:SetFont(face, fontSize, "OUTLINE")
	fontString:SetShadowColor(0, 0, 0, 1)
	fontString:SetShadowOffset(1, -1)
end

-- SetPassThroughButtons is a protected function: out of combat only. Left clicks then go to the
-- world (targeting, camera) through the row; right clicks (the menu) and the hover stay with it.
local function ApplyPassThrough(frame)
	if InCombatLockdown() then
		needPassThrough[frame] = true
	else
		needPassThrough[frame] = nil
		frame:SetPassThroughButtons("LeftButton")
	end
end

local passThroughEvents = CreateFrame("Frame")
passThroughEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
passThroughEvents:SetScript("OnEvent", function()
	for frame in pairs(needPassThrough) do
		ApplyPassThrough(frame)
	end
end)

-- The width of the widest time text, so the time column keeps its width between redraws and a list
-- that is centred or right-placed doesn't shift every time a time gets shorter or longer.
-- Measured again after the font size changes (SetLayout clears it).
local timeMinWidth
local measure
local function TimeMinWidth()
	if not timeMinWidth then
		if not measure then
			measure = holder:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			measure:Hide()
		end
		ApplyFont(measure)
		timeMinWidth = 0
		for _, text in ipairs({
			L.READY,
			L.TIME_UNDER_MINUTE,
			L.TIME_MINUTES:format(88),
			L.TIME_HOURS:format(88, 88),
			L.TIME_DAYS:format(88, 88),
		}) do
			measure:SetText(text)
			timeMinWidth = math.max(timeMinWidth, measure:GetStringWidth())
		end
	end
	return timeMinWidth
end

-- The colour a character is drawn in; HIGHLIGHT_FONT_COLOR while its class is unknown.
local function ClassColor(class)
	return class and RAID_CLASS_COLORS[class] or HIGHLIGHT_FONT_COLOR
end

local function ShowTooltip(frame)
	local row = frame.row
	if not row then
		return
	end
	GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
	GameTooltip_SetTitle(GameTooltip, row.name)
	GameTooltip_AddColoredLine(GameTooltip, row.character, ClassColor(row.class))
	-- Recomputed from the stored end, so an open tooltip stays right between redraws.
	local remaining = math.max(0, row.endsAt - GetServerTime())
	if row.sample then
		remaining = row.remaining
	end
	if remaining <= 0 then
		GameTooltip_AddColoredLine(GameTooltip, L.READY, GREEN_FONT_COLOR)
	else
		local readyAt = date("%a %d %b %H:%M", time() + remaining)
		GameTooltip_AddColoredLine(GameTooltip, L.READY_AT:format(readyAt), ns.Rows.TimeColor(remaining))
	end
	GameTooltip:Show()
end

local function ShowMenu(frame)
	local row = frame.row
	if not row or row.sample then
		return
	end
	local charKey, rowKey, character = row.charKey, row.rowKey, row.character
	-- The character in play would get its rows back at the next read, so it can't be forgotten.
	local canForget = charKey ~= ns.CharacterKey()
	MenuUtil.CreateContextMenu(frame, function(_, rootDescription)
		rootDescription:CreateTitle(row.name)
		rootDescription:CreateButton(L.HIDE_FOR:format(character), function()
			ns.db.hidden[ns.DB.HiddenKey(charKey, rowKey)] = true
			ns.List.Refresh()
		end)
		if canForget then
			rootDescription:CreateButton(L.FORGET:format(character), function()
				ns.DB.Forget(charKey)
				ns.List.Refresh()
			end)
		end
	end)
end

local function CreateRowFrame()
	-- A button for the right click; left clicks do nothing.
	local frame = CreateFrame("Button", nil, holder)
	frame:RegisterForClicks("RightButtonUp")
	ApplyPassThrough(frame)
	-- Blizzard's list rows (the Black Market's, say) light up like this on hover.
	frame:SetHighlightTexture("Interface/QuestFrame/UI-QuestLogTitleHighlight", "ADD")
	frame:GetHighlightTexture():SetAlpha(0.4)
	frame.name = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	frame.character = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	frame.time = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	for _, text in ipairs({ frame.name, frame.character, frame.time }) do
		text:SetJustifyH("LEFT")
		ApplyFont(text)
	end
	frame:SetScript("OnEnter", ShowTooltip)
	frame:SetScript("OnLeave", function(self)
		if GameTooltip:IsOwned(self) then
			GameTooltip:Hide()
		end
	end)
	frame:SetScript("OnHide", function(self)
		if GameTooltip:IsOwned(self) then
			GameTooltip:Hide()
		end
	end)
	frame:SetScript("OnClick", function(self, button)
		if button == "RightButton" then
			ShowMenu(self)
		end
	end)
	return frame
end

-- Sets a font string's text and colour only when they differ from what it shows.
local function SetText(fontString, text, color)
	if fontString.shownText ~= text then
		fontString.shownText = text
		fontString:SetText(text)
	end
	if fontString.shownColor ~= color then
		fontString.shownColor = color
		fontString:SetTextColor(color:GetRGB())
	end
end

-- Redraws the list from the stored cooldowns. Called when the Tracker reports a change, every
-- REFRESH_SECONDS, when the data changes elsewhere (hide, forget, options) and when Edit Mode opens
-- or closes.
function ns.List.Refresh()
	if not ns.db then
		return
	end
	local rows = ns.Rows.Build(ns.db, GetServerTime())
	if #rows == 0 and sampling then
		rows = ns.Rows.SAMPLE
	end

	local nameWidth, characterWidth, timeWidth = 0, 0, 0
	for i, row in ipairs(rows) do
		local frame = frames[i]
		if not frame then
			frame = CreateRowFrame()
			frames[i] = frame
		end
		frame.row = row
		SetText(frame.name, row.name, NORMAL_FONT_COLOR)
		SetText(frame.character, row.character, ClassColor(row.class))
		SetText(frame.time, ns.Rows.TimeText(row.remaining), ns.Rows.TimeColor(row.remaining))
		nameWidth = math.max(nameWidth, frame.name:GetStringWidth())
		characterWidth = math.max(characterWidth, frame.character:GetStringWidth())
		timeWidth = math.max(timeWidth, frame.time:GetStringWidth())
	end

	local characterX = nameWidth + COLUMN_GAP
	local timeX = characterX + characterWidth + COLUMN_GAP
	timeWidth = math.max(timeWidth, TimeMinWidth())
	local width = timeX + timeWidth
	local rowHeight = fontSize + ROW_PADDING
	for i = 1, #rows do
		local frame = frames[i]
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -(i - 1) * rowHeight)
		frame:SetSize(width, rowHeight)
		frame.name:ClearAllPoints()
		frame.name:SetPoint("LEFT", frame, "LEFT", 0, 0)
		frame.character:ClearAllPoints()
		frame.character:SetPoint("LEFT", frame, "LEFT", characterX, 0)
		frame.time:ClearAllPoints()
		frame.time:SetPoint("LEFT", frame, "LEFT", timeX, 0)
		frame:Show()
		if GameTooltip:IsOwned(frame) then
			ShowTooltip(frame)
		end
	end
	for i = #rows + 1, #frames do
		frames[i].row = nil
		frames[i]:Hide()
	end

	-- The rows hang from the holder's top left corner and the holder is exactly as big as they are.
	-- It is anchored by its saved point (SetLayout), so a change in size grows it away from that
	-- point: a list placed by its bottom or right edge keeps that edge where it is.
	if #rows > 0 then
		holder:SetSize(math.max(width, 1), #rows * rowHeight)
	else
		holder:SetSize(1, 1)
	end
	holder:SetShown(#rows > 0)

	if ns.dev.enabled then
		ns.dev:LogChanged("list", #rows .. (rows == ns.Rows.SAMPLE and " sample" or ""), "LIST", "rows", #rows)
	end
end

-- Places and sizes the list for an Edit Mode layout: { point, x, y, fontSize }.
function ns.List.SetLayout(layout)
	holder:ClearAllPoints()
	holder:SetPoint(layout.point, UIParent, layout.point, layout.x, layout.y)
	if layout.fontSize ~= fontSize then
		fontSize = layout.fontSize
		timeMinWidth = nil
		for _, frame in ipairs(frames) do
			ApplyFont(frame.name)
			ApplyFont(frame.character)
			ApplyFont(frame.time)
		end
		ns.List.Refresh()
	end
end

-- While sampling (Edit Mode open) the box always shows, with a sample when there are no real rows.
function ns.List.SetSample(enabled)
	sampling = enabled
	ns.List.Refresh()
end

ns.Tracker.OnChanged(ns.List.Refresh)

ns.OnInitialize(function()
	ns.List.Refresh()
	C_Timer.NewTicker(REFRESH_SECONDS, ns.List.Refresh)
end)
