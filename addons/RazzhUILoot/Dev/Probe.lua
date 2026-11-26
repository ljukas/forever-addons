local _, ns = ...

-- Probe for the roll tally (docs/superpowers/plans/2026-11-26-razzhuiloot-roll-tally.md,
-- "In-game checks"). Logged only (scripts/devlog.sh --tag ROLLS) and left out of releases (Dev/).
-- Every line starts with GetTime(), so the order of events can be read off the devlog:
--   start   START_LOOT_ROLL: the roll ID, its duration, the loot handle, the item name and the
--           situation (instance type, combat)
--   drop    LOOT_HISTORY_UPDATE_DROP: the drop's keys and link, the player's own choice
--           (self=4 is "not rolled yet"), need/greed/pass/waiting counts, whether it is decided,
--           and which of the values read are secret
--   cancel  CANCEL_LOOT_ROLL
--   encounter  LOOT_HISTORY_UPDATE_ENCOUNTER, with its encounter ID
-- Check 1 (are others' choices sent before the player rolls?) is a drop line with a count above
-- 0 in need, greed or pass while self=4.

if not ns.dev.enabled then
	return
end

local function Log(event, ...)
	ns.log("ROLLS", string.format("%.3f", GetTime()), event, ...)
end

local function LogDrop(encounterID, lootListKey)
	local secretKeys = ForeverDev.SecretNames("encounterID", encounterID, "lootListKey", lootListKey)
	if secretKeys ~= "none" then
		Log("drop", "secret", secretKeys)
		return
	end
	local info = C_LootHistory.GetSortedInfoForDrop(encounterID, lootListKey)
	if not info then
		Log("drop", encounterID, lootListKey, "noinfo")
		return
	end
	local first = info.rollInfos[1] or {}
	local secrets = ForeverDev.SecretNames(
		"link",
		info.itemHyperlink,
		"playerRollState",
		info.playerRollState,
		"winner",
		info.winner,
		"allPassed",
		info.allPassed,
		"state",
		first.state,
		"playerName",
		first.playerName,
		"playerClass",
		first.playerClass,
		"roll",
		first.roll
	)
	local tally = ns.Tally.Count(info.rollInfos)
	local counts = tally and ("%d/%d/%d/%d"):format(#tally.need, #tally.greed, #tally.pass, #tally.waiting) or "nocount"
	Log(
		"drop",
		encounterID,
		lootListKey,
		info.itemHyperlink,
		"self=",
		info.playerRollState,
		counts,
		"decided=",
		(issecretvalue(info.winner) or issecretvalue(info.allPassed)) and "secret"
			or (info.winner ~= nil or info.allPassed),
		"secret",
		secrets
	)
end

local events = CreateFrame("Frame")
events:RegisterEvent("START_LOOT_ROLL")
events:RegisterEvent("CANCEL_LOOT_ROLL")
events:RegisterEvent("LOOT_HISTORY_UPDATE_DROP")
events:RegisterEvent("LOOT_HISTORY_UPDATE_ENCOUNTER")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "LOOT_HISTORY_UPDATE_ENCOUNTER" then
		Log("encounter", ...)
		return
	end
	if event == "START_LOOT_ROLL" then
		local rollID, rollTime, lootHandle = ...
		local _, name = GetLootRollItemInfo(rollID)
		Log("start", rollID, rollTime, lootHandle, name, ForeverDev.Situation("player"))
	elseif event == "CANCEL_LOOT_ROLL" then
		Log("cancel", ...)
	else
		LogDrop(...)
	end
end)
