local ADDON_NAME, ns = ...
local L = ns.L

-- The rows the list draws, from the stored cooldowns. Pure: no client API calls, only the colour
-- objects from Blizzard's globals and the strings in ns.L, so a reader can check it by reading.

ns.Rows = {}

local DAY, HOUR, MINUTE = 86400, 3600, 60

-- The row's name: a group's display name, else the name stored with the cooldown, else its key.
local function RowName(rowKey, cooldown)
	local group = rowKey:match("^group:(.+)$")
	if group then
		return ns.Data.GroupName(group) or group
	end
	if type(cooldown.name) == "string" and cooldown.name ~= "" then
		return cooldown.name
	end
	return rowKey
end

local function Before(a, b)
	-- By end, not by the clamped remaining time: ready rows come first, the longest ready first.
	if a.endsAt ~= b.endsAt then
		return a.endsAt < b.endsAt
	end
	if a.name ~= b.name then
		return a.name < b.name
	end
	if a.character ~= b.character then
		return a.character < b.character
	end
	-- Rows can share all three; the keys keep the order stable between redraws.
	if a.charKey ~= b.charKey then
		return a.charKey < b.charKey
	end
	return a.rowKey < b.rowKey
end

-- The rows to draw: an array of { charKey, rowKey, name, character, class, endsAt, remaining } for
-- every stored cooldown that isn't hidden, soonest first. Anything in db that isn't the expected
-- shape is skipped.
function ns.Rows.Build(db, serverNow)
	local rows = {}
	local characters, hidden = db.characters, db.hidden
	if type(characters) ~= "table" then
		return rows
	end
	if type(hidden) ~= "table" then
		hidden = {}
	end
	for charKey, character in pairs(characters) do
		if type(charKey) == "string" and type(character) == "table" and type(character.cooldowns) == "table" then
			local class = type(character.class) == "string" and character.class or nil
			for rowKey, cooldown in pairs(character.cooldowns) do
				if
					type(rowKey) == "string"
					and type(cooldown) == "table"
					and type(cooldown.endsAt) == "number"
					and not hidden[ns.DB.HiddenKey(charKey, rowKey)]
				then
					table.insert(rows, {
						charKey = charKey,
						rowKey = rowKey,
						name = RowName(rowKey, cooldown),
						character = charKey:match("^([^-]+)") or charKey,
						class = class,
						endsAt = cooldown.endsAt,
						remaining = math.max(0, cooldown.endsAt - serverNow),
					})
				end
			end
		end
	end
	table.sort(rows, Before)
	return rows
end

-- "Ready", "<1m", "45m", "14h 20m" or "2d 11h".
function ns.Rows.TimeText(remaining)
	if remaining <= 0 then
		return L.READY
	elseif remaining < MINUTE then
		return L.TIME_UNDER_MINUTE
	elseif remaining < HOUR then
		return L.TIME_MINUTES:format(math.floor(remaining / MINUTE))
	elseif remaining < DAY then
		return L.TIME_HOURS:format(math.floor(remaining / HOUR), math.floor(remaining % HOUR / MINUTE))
	end
	return L.TIME_DAYS:format(math.floor(remaining / DAY), math.floor(remaining % DAY / HOUR))
end

-- Green when ready, yellow under a day, red from a day on.
function ns.Rows.TimeColor(remaining)
	if remaining <= 0 then
		return GREEN_FONT_COLOR
	elseif remaining < DAY then
		return YELLOW_FONT_COLOR
	end
	return RED_FONT_COLOR
end

-- What Edit Mode draws while no real row exists: one row of each colour. Never saved, no menu.
ns.Rows.SAMPLE = {
	{
		charKey = "Sample-Sample",
		rowKey = "sample:ready",
		name = L.GROUP_TRANSMUTE,
		character = L.SAMPLE_CHARACTER,
		endsAt = 0,
		remaining = 0,
		sample = true,
	},
	{
		charKey = "Sample-Sample",
		rowKey = "sample:hours",
		name = L.SAMPLE_COOLDOWN,
		character = L.SAMPLE_CHARACTER,
		endsAt = 0,
		remaining = 14 * HOUR + 20 * MINUTE,
		sample = true,
	},
	{
		charKey = "Sample-Sample",
		rowKey = "sample:days",
		name = L.SAMPLE_COOLDOWN,
		character = L.SAMPLE_CHARACTER,
		endsAt = 0,
		remaining = 2 * DAY + 11 * HOUR,
		sample = true,
	},
}
