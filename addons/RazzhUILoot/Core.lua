local ADDON_NAME, ns = ...

-- Dev-only logging, probing and evidence through ForeverDev (addons/ForeverDev/ForeverDev.lua,
-- scripts/devlog.sh). Without ForeverDev, ns.dev is inert: ns.dev.enabled is false and every
-- call on it does nothing. ns.log(TAG, ...) logs a line tagged TAG.
--
-- Tags:
--   LOADED          Core.lua: the addon loaded
--   ROLLS           Strip.lua: "match", "nomatch" and "tally" lines, per roll window
--                   Dev/Probe.lua: what the client sends ("start", "drop", "cancel" lines)
--   SAVE, EDITMODE  EditMode.lua: a saved position; Edit Mode callbacks and applied positions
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

-- enUS only for now.
ns.L = {
	LOOT_ROLLS = "Loot Rolls",
}

-- Modules register setup that needs RazzhUILootDB. It runs in TOC order once the SavedVariables
-- have loaded.
local initializers = {}

function ns.OnInitialize(func)
	table.insert(initializers, func)
end

EventUtil.ContinueOnAddOnLoaded(ADDON_NAME, function()
	RazzhUILootDB = RazzhUILootDB or {}
	ns.db = RazzhUILootDB
	ns.DB.Migrate(ns.db)

	for _, func in ipairs(initializers) do
		func()
	end
	ns.log("LOADED", "db version", ns.db.version)
end)
