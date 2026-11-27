local _, ns = ...

-- RazzhUILootDB layout (account-wide):
--   version = schema version, see migrations below
--   rolls   = { [key] = { point = string, x = number, y = number } }, owned by EditMode.lua:
--             where the roll windows appear, per Edit Mode layout. key is the layout's name; for
--             a character-specific layout it is "<name> @ <player GUID>", since characters can
--             each have a layout of the same name. The preset layouts (Modern, Classic) are
--             shared by every character. A layout with no entry leaves the roll windows where
--             Blizzard puts them; a missing or invalid field reads as EditMode.lua's default.

ns.DB = {}

local DB_VERSION = 1

local migrations = {
	[1] = function(db)
		if type(db.rolls) ~= "table" then
			db.rolls = {}
		end
	end,
}

function ns.DB.Migrate(db)
	-- Data from a newer version of the addon is left alone rather than downgraded.
	for version = (db.version or 0) + 1, DB_VERSION do
		migrations[version](db)
		db.version = version
	end
end
