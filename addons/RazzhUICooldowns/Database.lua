local ADDON_NAME, ns = ...

-- RazzhUICooldownsDB layout (account-wide):
--   version    = schema version, see migrations below
--   characters = { ["Name-Surname"] = { class = classFile, cooldowns = { [rowKey] = cooldown } } }
--                owned by Tracker.lua. class is the class file name ("DRUID"), for the name's
--                colour. rowKey is "spell:<id>", "item:<id>" or "group:<name>" (a group, such as
--                the transmutes, shares one cooldown). cooldown is
--                { endsAt = server time, name = string|nil }: an end in the past means ready, and
--                name is the client's name for an ungrouped spell or item, kept so another
--                character can draw the row before the client has loaded it.
--   added      = { ["spell:12345"] = true, ["item:6789"] = true }, the user's own IDs
--   hidden     = { ["Name-Surname|rowKey"] = true }, rows the user removed from the list
--   frame      = { [layoutKey] = { point = string, x = number, y = number } }, owned by
--                EditMode.lua. layoutKey is the Edit Mode layout's name, as RazzhUIQuestXP's text.
-- Nothing is stored for the current character while its surname is missing or secret.

ns.DB = {}

local DB_VERSION = 1

local migrations = {
	[1] = function(db)
		for _, field in ipairs({ "characters", "added", "hidden", "frame" }) do
			if type(db[field]) ~= "table" then
				db[field] = {}
			end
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

-- "Name-Surname", or nil while the client doesn't give both (or keeps them secret). On Forever
-- UnitName's second value is the surname, and Blizzard keeps first name and surname unique
-- together. Not the realm: since Forever's 1.60.1 hotfix the realm APIs return "" or 0.
function ns.CharacterKey()
	local name, surname = UnitName("player")
	if
		not issecretvalue(name)
		and not issecretvalue(surname)
		and type(name) == "string"
		and name ~= ""
		and type(surname) == "string"
		and surname ~= ""
	then
		return name .. "-" .. surname
	end
end

-- This character's { class, cooldowns }, created on first call; nil without a character key.
function ns.DB.Character()
	local key = ns.CharacterKey()
	if not key then
		return nil
	end
	local character = ns.db.characters[key]
	if not character then
		character = { cooldowns = {} }
		ns.db.characters[key] = character
	end
	local classFile = select(2, UnitClass("player"))
	if type(classFile) == "string" and not issecretvalue(classFile) then
		character.class = classFile
	end
	return character
end
