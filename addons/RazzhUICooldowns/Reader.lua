local ADDON_NAME, ns = ...

-- Pure interpretation of one cooldown reading: every value is passed in, and the only API used is
-- issecretvalue. A reading is either an end (server time) or nil, "no reading": nil never changes
-- what is stored, so a wrong "Ready" cannot come from here (spec, "Reading a cooldown").
-- startTime and duration are checked for secrecy before anything else is done with them.

ns.Reader = {}

-- A cooldown shorter than this is not a reading: it keeps the global cooldown and crafting time
-- out. Every cooldown this addon is for runs a day or more.
ns.Reader.MIN_DURATION = 600

-- 2^32 milliseconds, the range of the client's cooldown start times.
local WRAP_SECONDS = 4294967.296

-- Plain numbers only: nil, secret and non-number values are refused. The secrecy check comes
-- first, since a secret value can't be type-checked or compared.
local function IsPlainNumber(value)
	return not issecretvalue(value) and type(value) == "number"
end

-- start and duration on the GetTime() clock, to an end on the server clock, rounded; nil when the
-- end is not after serverNow or the duration is under MIN_DURATION.
local function EndsAt(startTime, duration, now, serverNow)
	if not (IsPlainNumber(now) and IsPlainNumber(serverNow)) then
		return nil
	end
	if duration < ns.Reader.MIN_DURATION then
		return nil
	end
	-- A cooldown that started before this session can't have a start on the session clock, which
	-- begins at 0: the client hands it over as a 32-bit count of milliseconds that has wrapped
	-- round, so it reads as far in the future (seen in game, 8 Dec 2026: start 4081605.382 with
	-- GetTime() at 864.811). A start is never far from now in either direction, so one more than
	-- half the range away is unwrapped by a whole range. A start a few ms after now (GetTime is
	-- cached per frame) is left as it is.
	if startTime - now > WRAP_SECONDS / 2 then
		startTime = startTime - WRAP_SECONDS
	elseif now - startTime > WRAP_SECONDS / 2 then
		startTime = startTime + WRAP_SECONDS
	end
	local endsAt = math.floor(serverNow + (startTime + duration - now) + 0.5)
	if endsAt <= serverNow then
		return nil
	end
	return endsAt
end

-- info is a SpellCooldownInfo (C_Spell.GetSpellCooldown). isActive and isEnabled are never secret.
function ns.Reader.Spell(info, now, serverNow)
	if type(info) ~= "table" or info.isActive ~= true or info.isEnabled ~= true then
		return nil
	end
	local startTime, duration = info.startTime, info.duration
	if not (IsPlainNumber(startTime) and IsPlainNumber(duration)) then
		return nil
	end
	return EndsAt(startTime, duration, now, serverNow)
end

-- The three values of C_Container.GetItemCooldown. enable is 0 while the cooldown is on hold.
function ns.Reader.Item(startTime, duration, enable, now, serverNow)
	if not (IsPlainNumber(startTime) and IsPlainNumber(duration) and IsPlainNumber(enable)) then
		return nil
	end
	if duration <= 0 or enable == 0 then
		return nil
	end
	return EndsAt(startTime, duration, now, serverNow)
end
