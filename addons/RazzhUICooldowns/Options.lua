local ADDON_NAME, ns = ...
local L = ns.L

-- The addon's page at Options > AddOns > RazzhUI > Cooldowns: a button that opens Edit Mode, an
-- "Add a cooldown" box (spell or item ID), the list of the IDs added so far with a Remove button
-- each, and a button that shows the hidden cooldowns again. The add box and the list are elements
-- of the page (Options.xml); nothing here calls a protected function, so the widgets work in combat.
--
--   ns.Options.RefreshAdded()  call after any change to the added IDs

ns.Options = {}

-- The list element while the page shows it.
local shownList

function ns.Options.RefreshAdded()
	if shownList then
		shownList:Refresh()
	end
end

-- Copies the Edit Mode entry of Blizzard's damage meter menu (DamageMeterSessionWindow.lua), as
-- RazzhUIQuestXP's Options.lua does. Panels can't be shown or hidden from addon code in combat.
local function OpenEditMode()
	if InCombatLockdown() then
		local message = _G["ERR_NOT_IN_COMBAT"]
		if message then
			UIErrorsFrame:AddMessage(message, 1.0, 0.1, 0.1, 1.0)
		end
		ns.log("OPTIONS", "editmode combat")
		return
	end
	if not EditModeManagerFrame:CanEnterEditMode() then
		ns.log("OPTIONS", "editmode refused")
		return
	end
	local skipTransitionBackToOpeningPanel = true
	SettingsPanel:Close(skipTransitionBackToOpeningPanel)
	-- With unapplied settings Close only shows Blizzard's "discard changes?" popup and leaves Options open. The popup
	-- is then the only result; the player clicks again once Options has settled.
	if SettingsPanel:IsShown() then
		ns.log("OPTIONS", "editmode pending")
		return
	end
	ShowUIPanel(EditModeManagerFrame)
	ns.log("OPTIONS", "editmode open")
end

local function ShowHidden()
	wipe(ns.db.hidden)
	ns.List.Refresh()
	ns.log("OPTIONS", "show hidden")
end

local function IsTracked(key)
	for _, entry in ipairs(ns.Data.Entries()) do
		if ns.Data.Key(entry.kind, entry.id) == key then
			return true
		end
	end
	return false
end

RazzhUICooldownsAddMixin = {}

function RazzhUICooldownsAddMixin:OnLoad()
	self.kind = "spell"
	self.Kind:SetupMenu(function(_, rootDescription)
		local function IsSelected(kind)
			return self.kind == kind
		end
		local function SetSelected(kind)
			self.kind = kind
		end
		rootDescription:CreateRadio(L.KIND_SPELL, IsSelected, SetSelected, "spell")
		rootDescription:CreateRadio(L.KIND_ITEM, IsSelected, SetSelected, "item")
	end)
	self.AddButton:SetText(L.ADD)
end

-- Called by the page's list each time it gives the frame to the element.
function RazzhUICooldownsAddMixin:Init()
	-- The frame is reused: a lookup for an earlier showing must not finish into this one.
	self.pending = nil
	self:ShowMessage(nil)
	self.Input:SetText("")
end

-- Shows text in the given colour, or clears the line.
function RazzhUICooldownsAddMixin:ShowMessage(text, color)
	self.Message:SetText(text or "")
	if text then
		self.Message:SetTextColor((color or RED_FONT_COLOR):GetRGB())
	end
end

-- Adds the entry now that its name resolved.
function RazzhUICooldownsAddMixin:Finish(kind, id, name)
	if not ns.Data.Add(kind, id) then
		self:ShowMessage(L.ALREADY_TRACKED)
		return
	end
	ns.log("OPTIONS", "add", ns.Data.Key(kind, id), name)
	self:ShowMessage(nil)
	self.Input:SetText("")
	ns.Tracker.Read()
	ns.List.Refresh()
	ns.Options.RefreshAdded()
end

function RazzhUICooldownsAddMixin:OnAddClick()
	local id = self.Input:GetNumber()
	local kind = self.kind
	self.pending = nil
	if id <= 0 or id % 1 ~= 0 then
		self:ShowMessage(L.UNKNOWN_ID)
		return
	end
	local key = ns.Data.Key(kind, id)
	if IsTracked(key) then
		self:ShowMessage(L.ALREADY_TRACKED)
		return
	end
	local entry = { kind = kind, id = id }
	local name = ns.Data.Name(entry)
	if name then
		self:Finish(kind, id, name)
		return
	end
	-- A spell the client doesn't know has no name. An item's name may only be missing because its
	-- data hasn't loaded: wait for it, unless the item doesn't exist (ContinueOnItemLoad raises an
	-- error for that).
	if kind ~= "item" or not C_Item.DoesItemExistByID(id) then
		ns.log("OPTIONS", "unknown", key)
		self:ShowMessage(L.UNKNOWN_ID)
		return
	end
	self:ShowMessage(L.LOOKING_UP, GRAY_FONT_COLOR)
	self.pending = key
	Item:CreateFromItemID(id):ContinueOnItemLoad(function()
		-- Another click, or the page being rebuilt, has replaced this lookup.
		if self.pending ~= key then
			return
		end
		self.pending = nil
		-- The callback also runs when the load failed: the name is then still missing.
		local loaded = ns.Data.Name(entry)
		if loaded then
			self:Finish(kind, id, loaded)
		else
			ns.log("OPTIONS", "unknown", key)
			self:ShowMessage(L.UNKNOWN_ID)
		end
	end)
end

RazzhUICooldownsAddedRowMixin = {}

function RazzhUICooldownsAddedRowMixin:Init(entry)
	self.entry = entry
	self.Detail:SetText(L[entry.kind == "item" and "ID_ITEM" or "ID_SPELL"]:format(entry.id))
	-- Until the name is known, and for an ID the client doesn't know, the ID.
	local function ShowName()
		self.Name:SetText(ns.Data.Name(entry) or tostring(entry.id))
	end
	ShowName()
	if entry.kind == "item" and not ns.Data.Name(entry) and C_Item.DoesItemExistByID(entry.id) then
		Item:CreateFromItemID(entry.id):ContinueOnItemLoad(function()
			-- Rows are reused: by now this one may show another entry.
			if self.entry == entry then
				ShowName()
			end
		end)
	end
end

function RazzhUICooldownsAddedRowMixin:OnRemoveClick()
	local key = ns.Data.Key(self.entry.kind, self.entry.id)
	ns.Data.Remove(key)
	ns.log("OPTIONS", "remove", key)
	ns.List.Refresh()
	ns.Options.RefreshAdded()
end

RazzhUICooldownsAddedListMixin = {}

function RazzhUICooldownsAddedListMixin:OnLoad()
	local view = CreateScrollBoxListLinearView()
	view:SetElementInitializer("RazzhUICooldownsAddedRowTemplate", function(row, entry)
		row:Init(entry)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(self.ScrollBox, self.ScrollBar, view)
	self.ScrollBar:SetHideIfUnscrollable(true)
	self.Empty:SetText(L.NO_ADDED)
end

-- Called by the page's list each time it gives the frame to the element.
function RazzhUICooldownsAddedListMixin:Init()
	self:Refresh()
end

function RazzhUICooldownsAddedListMixin:OnShow()
	shownList = self
	self:Refresh()
end

function RazzhUICooldownsAddedListMixin:OnHide()
	if shownList == self then
		shownList = nil
	end
end

function RazzhUICooldownsAddedListMixin:Refresh()
	local entries = {}
	for _, entry in ipairs(ns.Data.Entries()) do
		if ns.db.added[ns.Data.Key(entry.kind, entry.id)] then
			table.insert(entries, entry)
		end
	end
	self.ScrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
	self.Empty:SetShown(#entries == 0)
	-- A scroll box takes every turn of the wheel, also with nothing to scroll. A short list
	-- leaves the wheel to the page it sits on.
	self.ScrollBox:EnableMouseWheel(self.ScrollBox:HasScrollableExtent())
end

ns.OnInitialize(function()
	local _, layout = RazzhUI.RegisterOptions(ADDON_NAME)

	-- The settings button asserts that addSearchTags is given.
	local addSearchTags = true
	local editMode = CreateSettingsButtonInitializer(
		L.TITLE,
		_G["HUD_EDIT_MODE_MENU"] or L.EDIT_MODE,
		OpenEditMode,
		L.EDIT_MODE_TOOLTIP,
		addSearchTags
	)
	-- Greyed when Edit Mode can't be entered, as RazzhUIQuestXP's button.
	editMode:AddModifyPredicate(function()
		return EditModeManagerFrame:CanEnterEditMode()
	end)
	layout:AddInitializer(editMode)

	layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L.ADD_COOLDOWN))
	layout:AddInitializer(Settings.CreateElementInitializer("RazzhUICooldownsAddTemplate", {}))
	layout:AddInitializer(Settings.CreateElementInitializer("RazzhUICooldownsAddedListTemplate", {}))

	layout:AddInitializer(
		CreateSettingsButtonInitializer("", L.SHOW_HIDDEN, ShowHidden, L.SHOW_HIDDEN_TOOLTIP, addSearchTags)
	)
end)
