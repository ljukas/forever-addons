local ADDON_NAME, ns = ...

-- Reads every entry's cooldown from the client and keeps this character's rows in ns.db. Only an
-- active reading (ns.Reader) changes a stored end; any other outcome leaves it alone. Tags:
--   READ  a row's end moved by more than MOVED_SECONDS, or a reading the client keeps secret
--   ROW   a row created
-- A character without a Name-Surname key yet reads nothing and stores nothing.

ns.Tracker = {}

-- An end that moves by no more than this is the same cooldown read again (rounding, clock drift).
local MOVED_SECONDS = 2

local listeners = {}

-- func() runs after a read pass that created a row or moved a row's end.
function ns.Tracker.OnChanged(func)
	table.insert(listeners, func)
end

function ns.Tracker.Changed()
	for _, func in ipairs(listeners) do
		func()
	end
end

-- Dev only: a reading the client keeps secret, once per entry (a spell and an item can share an ID).
local function LogSecret(entry)
	local key = ns.Data.Key(entry.kind, entry.id)
	ns.dev:LogOnce("secret:" .. key, "READ", key, "secret", "combat", InCombatLockdown())
end

-- The end an entry's reading gives, or nil. Logs (dev only) a reading the client keeps secret.
local function ReadEntry(entry, now, serverNow)
	if entry.kind == "spell" then
		local info = C_Spell.GetSpellCooldown(entry.id)
		if ns.dev.enabled and type(info) == "table" and info.isActive and info.isEnabled then
			if issecretvalue(info.startTime) or issecretvalue(info.duration) then
				LogSecret(entry)
			end
		end
		return ns.Reader.Spell(info, now, serverNow)
	end
	local startTime, duration, enable = C_Container.GetItemCooldown(entry.id)
	if ns.dev.enabled and (issecretvalue(startTime) or issecretvalue(duration) or issecretvalue(enable)) then
		LogSecret(entry)
	end
	return ns.Reader.Item(startTime, duration, enable, now, serverNow)
end

function ns.Tracker.Read()
	local characterKey = ns.CharacterKey()
	local character = ns.DB.Character()
	if not characterKey or not character then
		return
	end

	local now, serverNow = GetTime(), GetServerTime()
	-- rowKey = { endsAt = latest end this pass, entry = the entry that gave it }
	local found = {}
	for _, entry in ipairs(ns.Data.Entries()) do
		local endsAt = ReadEntry(entry, now, serverNow)
		if endsAt then
			local rowKey = ns.Data.RowKey(entry)
			local best = found[rowKey]
			if not best or endsAt > best.endsAt then
				found[rowKey] = { endsAt = endsAt, entry = entry }
			end
		end
	end

	local changed = false
	for rowKey, best in pairs(found) do
		local existing = character.cooldowns[rowKey]
		local isNew = type(existing) ~= "table"
		local previous = not isNew and existing.endsAt or nil
		local name
		if not best.entry.group then
			-- Keep the stored name when the client can't give one right now.
			name = ns.Data.Name(best.entry) or (not isNew and existing.name) or nil
		end
		local previousName = not isNew and existing.name or nil
		-- Stored (and the list redrawn) only for a new row, a new name or an end that really moved:
		-- GetServerTime's whole seconds make an unchanged end read +-1 s now and then.
		if
			isNew
			or name ~= previousName
			or type(previous) ~= "number"
			or math.abs(best.endsAt - previous) > MOVED_SECONDS
		then
			character.cooldowns[rowKey] = { endsAt = best.endsAt, name = name }
			changed = true
		end
		if ns.dev.enabled then
			-- Once per row and session, so an end that is unchanged after a restart has a line too.
			local stored = character.cooldowns[rowKey].endsAt
			ns.dev:LogOnce(characterKey .. "|" .. rowKey, "READ", characterKey, rowKey, "endsAt", stored, "first read")
		end
		if isNew then
			-- A row the user hid and that is created again is wanted again.
			ns.db.hidden[ns.DB.HiddenKey(characterKey, rowKey)] = nil
			ns.log("ROW", characterKey, rowKey, "endsAt", best.endsAt, "in", best.endsAt - serverNow)
		end
		if isNew or type(previous) ~= "number" or math.abs(best.endsAt - previous) > MOVED_SECONDS then
			ns.dev:LogChanged(
				characterKey .. "|" .. rowKey,
				best.endsAt,
				"READ",
				characterKey,
				rowKey,
				"endsAt",
				best.endsAt,
				"was",
				previous
			)
		end
	end

	if ns.dev.enabled then
		local count = 0
		for _ in pairs(found) do
			count = count + 1
		end
		ns.dev:LogChanged("pass", count, "READ", "pass found", count)
	end

	-- Cooldown events are frequent in combat; the list is redrawn only when a row is new or moved.
	if changed then
		ns.Tracker.Changed()
	end
end

-- Seconds after PLAYER_ENTERING_WORLD at which the cooldowns are read again.
local LOGIN_READS = { 3, 10, 30 }

-- Cooldown events come in bursts: one read per frame is enough.
local pending = false

local function ScheduleRead()
	if pending then
		return
	end
	pending = true
	C_Timer.After(0, function()
		pending = false
		ns.Tracker.Read()
	end)
end

ns.OnInitialize(function()
	local frame = CreateFrame("Frame")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
	frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
	frame:SetScript("OnEvent", function(_, event)
		ScheduleRead()
		if event == "PLAYER_ENTERING_WORLD" then
			-- The client doesn't have cooldowns yet when this fires (seen in game, 8 Dec 2026: a
			-- Salt Shaker on cooldown gave no reading at login), and no cooldown event follows
			-- for one that is already running. So login is read again once the data has arrived.
			for _, delay in ipairs(LOGIN_READS) do
				C_Timer.After(delay, ns.Tracker.Read)
			end
		end
	end)
end)
