local ADDON_NAME, ns = ...

-- The cooldowns the list knows by ID: the built-in ones below, then the user's own from
-- ns.db.added. Every ID here is from Vanilla and from memory: each one's resolved name is logged at
-- start (DATA) so a wrong one shows in the devlog.

ns.Data = {}

local TRANSMUTE = "Transmute"

local TRANSMUTE_SPELLS = {
	17187, -- Transmute: Arcanite
	11479, -- Transmute: Iron to Gold
	11480, -- Transmute: Mithril to Truesilver
	17559, -- Transmute: Air to Fire
	17560, -- Transmute: Fire to Earth
	17561, -- Transmute: Earth to Water
	17562, -- Transmute: Water to Air
	17563, -- Transmute: Undeath to Water
	17564, -- Transmute: Water to Undeath
	17565, -- Transmute: Life to Earth
	17566, -- Transmute: Earth to Life
	25146, -- Transmute: Elemental Fire
}

-- kind = "spell" or "item". Entries that share a group share one cooldown and make one row. The
-- group name is a fixed internal ID, never shown as is: ns.Data.GroupName gives the display name.
ns.Data.BUILTIN = {}
for _, id in ipairs(TRANSMUTE_SPELLS) do
	table.insert(ns.Data.BUILTIN, { kind = "spell", id = id, group = TRANSMUTE })
end
table.insert(ns.Data.BUILTIN, { kind = "spell", id = 18560 }) -- Mooncloth
table.insert(ns.Data.BUILTIN, { kind = "item", id = 15846 }) -- Salt Shaker

-- "spell:17187"
function ns.Data.Key(kind, id)
	return kind .. ":" .. id
end

-- The key of the row an entry belongs to: "group:Transmute" for a grouped entry, else its own key.
function ns.Data.RowKey(entry)
	if entry.group then
		return "group:" .. entry.group
	end
	return ns.Data.Key(entry.kind, entry.id)
end

local builtInKeys = {}
for _, entry in ipairs(ns.Data.BUILTIN) do
	builtInKeys[ns.Data.Key(entry.kind, entry.id)] = true
end

-- "spell:123" back into an entry, or nil for anything else.
local function ParseKey(key)
	if type(key) ~= "string" then
		return nil
	end
	local kind, id = key:match("^(%a+):(%d+)$")
	id = tonumber(id)
	if (kind == "spell" or kind == "item") and id and id > 0 then
		return { kind = kind, id = id }
	end
end

-- The built-in entries, then the added ones (sorted, so the order is stable), skipping any that
-- are already built in.
function ns.Data.Entries()
	local entries = {}
	for _, entry in ipairs(ns.Data.BUILTIN) do
		table.insert(entries, entry)
	end
	local keys = {}
	for key in pairs(ns.db.added) do
		table.insert(keys, key)
	end
	table.sort(keys)
	for _, key in ipairs(keys) do
		local entry = ParseKey(key)
		if entry and not builtInKeys[key] then
			table.insert(entries, entry)
		end
	end
	return entries
end

-- True once added; false when the kind or ID is not valid, the entry is built in or already added.
function ns.Data.Add(kind, id)
	if (kind ~= "spell" and kind ~= "item") or type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then
		return false
	end
	local key = ns.Data.Key(kind, id)
	if builtInKeys[key] or ns.db.added[key] then
		return false
	end
	ns.db.added[key] = true
	return true
end

-- Drops an added ID and its rows (and their hidden marks) from every character.
function ns.Data.Remove(key)
	ns.db.added[key] = nil
	for characterKey, character in pairs(ns.db.characters) do
		if type(character) == "table" and type(character.cooldowns) == "table" then
			character.cooldowns[key] = nil
		end
		ns.db.hidden[ns.DB.HiddenKey(characterKey, key)] = nil
	end
end

-- The display name of a group.
function ns.Data.GroupName(group)
	return ns.L["GROUP_" .. group:upper()] or group
end

-- The row name for an entry: its group's name, else the client's name for the spell or item. Nil
-- while the client doesn't know it (yet).
function ns.Data.Name(entry)
	if entry.group then
		return ns.Data.GroupName(entry.group)
	elseif entry.kind == "spell" then
		return C_Spell.GetSpellName(entry.id)
	end
	return C_Item.GetItemNameByID(entry.id)
end

ns.OnInitialize(function()
	if not ns.dev.enabled then
		return
	end
	for _, entry in ipairs(ns.Data.BUILTIN) do
		local key = ns.Data.Key(entry.kind, entry.id)
		local name
		if entry.kind == "spell" then
			name = C_Spell.GetSpellName(entry.id)
		else
			name = C_Item.GetItemNameByID(entry.id)
		end
		ns.dev:LogOnce(key, "DATA", key, name or "unknown")
	end
end)
