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
--                The name in "group:<name>" is a fixed internal ID from Data.lua, never a
--                translated string.
--   hidden     = { ["Name-Surname|rowKey"] = true }, rows the user removed from the list. Built
--                only by ns.DB.HiddenKey; a name can't hold "|", so the first "|" splits it.
--   frame      = { [layoutKey] = { point = string, x = number, y = number, fontSize = number } },
--                owned by EditMode.lua; a missing or invalid field reads as its default. layoutKey is the Edit Mode layout's name; for a character-specific
--                layout it is "<layout name> @ <Name-Surname>", since characters can each have a
--                layout of the same name. The preset layouts are shared by every character.
-- Nothing is stored for the current character while its surname is missing or secret.

ns.DB = {}

local DB_VERSION = 1

-- The four top-level tables every reader of the DB relies on.
local function EnsureTables(db)
	for _, field in ipairs({ "characters", "added", "hidden", "frame" }) do
		if type(db[field]) ~= "table" then
			db[field] = {}
		end
	end
end

local migrations = {
	[1] = EnsureTables,
}

-- Brings db up to DB_VERSION and makes sure its top-level tables exist on every load. False for
-- data from a newer version of the addon (or a version that isn't a whole number): it is left
-- alone, and the caller must not read or write it.
function ns.DB.Migrate(db)
	local current = db.version or 0
	if type(current) ~= "number" or current % 1 ~= 0 or current > DB_VERSION then
		return false
	end
	for version = current + 1, DB_VERSION do
		migrations[version](db)
		db.version = version
	end
	EnsureTables(db)
	return true
end

-- The key in db.hidden for one character's row.
function ns.DB.HiddenKey(characterKey, rowKey)
	return characterKey .. "|" .. rowKey
end

-- Drops a character: its rows and its hidden keys.
function ns.DB.Forget(characterKey)
	ns.db.characters[characterKey] = nil
	local prefix = characterKey .. "|"
	for key in pairs(ns.db.hidden) do
		if key:sub(1, #prefix) == prefix then
			ns.db.hidden[key] = nil
		end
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
	if type(character) ~= "table" then
		character = {}
		ns.db.characters[key] = character
	end
	if type(character.cooldowns) ~= "table" then
		character.cooldowns = {}
	end
	local classFile = select(2, UnitClass("player"))
	if type(classFile) == "string" and not issecretvalue(classFile) then
		character.class = classFile
	end
	return character
end
