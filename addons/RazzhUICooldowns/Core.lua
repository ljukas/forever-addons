local ADDON_NAME, ns = ...

-- Dev-only logging, probing and evidence through ForeverDev (addons/ForeverDev/ForeverDev.lua,
-- scripts/devlog.sh). Without ForeverDev, ns.dev is inert: ns.dev.enabled is false and every
-- call on it does nothing. ns.log(TAG, ...) logs a line tagged TAG, by file:
--   LOADED          Core.lua
--   DATA            Data.lua
--   READ, ROW       Tracker.lua
--   LIST            List.lua
--   SAVE, EDITMODE  EditMode.lua
--   OPTIONS         Options.lua
--   PROBE           Dev/Probe.lua
local function Nop() end

-- Returns t (or a new table) with every missing field a function that does nothing.
function ns.Inert(t)
	return setmetatable(t or {}, {
		__index = function()
			return Nop
		end,
	})
end

ns.dev = ForeverDev and ForeverDev.For(ADDON_NAME) or ns.Inert({ enabled = false })

function ns.log(tag, ...)
	ns.dev:Log(tag, ...)
end

-- enUS only for now. Plain ASCII: the client font may lack arrows and ellipses.
ns.L = {
	TITLE = "Profession Cooldowns",
	FONT_SIZE = "Font Size",
	READY = "Ready",
	GROUP_TRANSMUTE = "Transmute",
	TIME_UNDER_MINUTE = "<1m",
	TIME_MINUTES = "%dm",
	TIME_HOURS = "%dh %dm",
	TIME_DAYS = "%dd %dh",
	READY_AT = "Ready at %s",
	HIDE_FOR = "Hide for %s",
	FORGET = "Forget %s",
	SAMPLE_CHARACTER = "Character",
	SAMPLE_COOLDOWN = "Cooldown",
	EDIT_MODE = "Edit Mode",
	EDIT_MODE_TOOLTIP = "Open Edit Mode to drag the cooldown list where you want it.",
	ADD_COOLDOWN = "Add a cooldown",
	KIND_SPELL = "Spell",
	KIND_ITEM = "Item",
	ADD = "Add",
	LOOKING_UP = "Looking up the item...",
	UNKNOWN_ID = "The game doesn't know that ID.",
	ALREADY_TRACKED = "That cooldown is already tracked.",
	NO_ADDED = "No cooldowns of your own added.",
	ID_SPELL = "Spell %d",
	ID_ITEM = "Item %d",
	SHOW_HIDDEN = "Show hidden cooldowns",
	SHOW_HIDDEN_TOOLTIP = "Show again every cooldown you hid from the list with its right-click menu.",
}

-- Modules register setup that needs RazzhUICooldownsDB. It runs in TOC order once the
-- SavedVariables have loaded.
local initializers = {}

function ns.OnInitialize(func)
	table.insert(initializers, func)
end

EventUtil.ContinueOnAddOnLoaded(ADDON_NAME, function()
	RazzhUICooldownsDB = RazzhUICooldownsDB or {}
	ns.db = RazzhUICooldownsDB
	if not ns.DB.Migrate(ns.db) then
		-- Saved by a newer version of the addon: this session works on a table of its own that is
		-- never saved, so the newer data stays as it is.
		ns.log("LOADED", "newer db", tostring(ns.db.version))
		ns.db = {}
		ns.DB.Migrate(ns.db)
	end

	for _, func in ipairs(initializers) do
		func()
	end
	ns.log("LOADED", "db version", ns.db.version)
end)
