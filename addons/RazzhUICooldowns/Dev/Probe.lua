local ADDON_NAME, ns = ...

-- Dev-only probe for the design's first in-game check: does C_Spell.GetSpellCooldown see a
-- profession recipe's cooldown with the profession window closed? On TRADE_SKILL_SHOW and 5 s
-- after login, out of combat, one PROBE line per built-in spell:
--   <context> spell:<id> active=<isActive> secret=<start|duration|no> reader=<endsAt|nil>
--   recipe=<first return of C_TradeSkillUI.GetRecipeCooldown, seconds left>
-- and one per item with the raw values of both item cooldown APIs. "login" lines are read with the window never opened; "window" lines with it open. Secret values
-- show as <secret>.

if not ns.dev.enabled then
	return
end

local LOGIN_DELAY = 5

local function Show(value)
	if issecretvalue(value) then
		return "<secret>"
	end
	return tostring(value)
end

local function SecretFields(info)
	if type(info) ~= "table" then
		return "no-info"
	end
	local fields = {}
	if issecretvalue(info.startTime) then
		table.insert(fields, "start")
	end
	if issecretvalue(info.duration) then
		table.insert(fields, "duration")
	end
	return #fields > 0 and table.concat(fields, "+") or "no"
end

local function Probe(context)
	if InCombatLockdown() then
		ns.log("PROBE", context, "skipped in combat")
		return
	end
	local now, serverNow = GetTime(), GetServerTime()
	ns.log("PROBE", context, "character", tostring(ns.CharacterKey()), "now", now, "serverNow", serverNow)
	for _, entry in ipairs(ns.Data.Entries()) do
		if entry.kind == "item" then
			-- Raw values and their types: which of them the Reader refuses, and why.
			local startTime, duration, enable = C_Container.GetItemCooldown(entry.id)
			local itemStart, itemDuration, itemEnable = C_Item.GetItemCooldown(entry.id)
			ns.log(
				"PROBE",
				context,
				ns.Data.Key(entry.kind, entry.id),
				"container=" .. Show(startTime) .. "," .. Show(duration) .. "," .. Show(enable),
				"enableType=" .. (issecretvalue(enable) and "secret" or type(enable)),
				"item=" .. Show(itemStart) .. "," .. Show(itemDuration) .. "," .. Show(itemEnable),
				"count=" .. Show(C_Item.GetItemCount(entry.id, true)),
				"reader=" .. Show(ns.Reader.Item(startTime, duration, enable, now, serverNow))
			)
		end
	end
	for _, entry in ipairs(ns.Data.BUILTIN) do
		if entry.kind == "spell" then
			local info = C_Spell.GetSpellCooldown(entry.id)
			local recipe = "n/a"
			if C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown then
				local ok, cooldown = pcall(C_TradeSkillUI.GetRecipeCooldown, entry.id)
				recipe = ok and Show(cooldown) or "error"
			end
			ns.log(
				"PROBE",
				context,
				ns.Data.Key(entry.kind, entry.id),
				"active=" .. Show(type(info) == "table" and info.isActive or nil),
				"secret=" .. SecretFields(info),
				"reader=" .. Show(ns.Reader.Spell(info, now, serverNow)),
				"recipe=" .. recipe
			)
		end
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("TRADE_SKILL_SHOW")
local loginDone = false
frame:SetScript("OnEvent", function(_, event)
	if event == "TRADE_SKILL_SHOW" then
		Probe("window")
	elseif not loginDone then
		loginDone = true
		C_Timer.After(LOGIN_DELAY, function()
			Probe("login")
		end)
	end
end)
