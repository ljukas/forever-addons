local _, ns = ...

-- Pure logic for the roll tally: no frames and no API calls, so it can be checked by reading.
--   Count  sorts a loot history drop's roll infos into need, greed, pass and waiting
--   Match  pairs the roll windows on screen with loot history drops
local Tally = {}
ns.Tally = Tally

local RollState = Enum.EncounterLootDropRollState

-- Which list each choice counts in. Off-spec need is still a need, and a transmog roll takes the
-- greed button's place on the roll window.
local LIST_BY_STATE = {
	[RollState.NeedMainSpec] = "need",
	[RollState.NeedOffSpec] = "need",
	[RollState.Transmog] = "greed",
	[RollState.Greed] = "greed",
	[RollState.Pass] = "pass",
	[RollState.NoRoll] = "waiting",
}

-- Takes a drop's rollInfos (EncounterLootDropRollInfo[]) and returns
-- { need = {...}, greed = {...}, pass = {...}, waiting = {...} }, each a list of the roll infos
-- in the order given. Returns nil when a field it needs is secret: no tally is better than a
-- wrong one.
function Tally.Count(rollInfos)
	local tally = { need = {}, greed = {}, pass = {}, waiting = {} }
	for _, info in ipairs(rollInfos) do
		if issecretvalue(info.state) or issecretvalue(info.playerName) or issecretvalue(info.playerClass) then
			return nil
		end
		local list = tally[LIST_BY_STATE[info.state]]
		if list then
			table.insert(list, info)
		end
	end
	return tally
end

local function ByRollID(a, b)
	return a.rollID < b.rollID
end

local function ByKey(a, b)
	if a.encounterID ~= b.encounterID then
		return a.encounterID < b.encounterID
	end
	return a.lootListKey < b.lootListKey
end

-- Pairs roll windows with loot history drops, which share no ID, by item name.
--   rolls  list of { rollID = number, name = string }
--   drops  list of { encounterID = number, lootListKey = number, itemHyperlink = string,
--          decided = boolean }
-- Returns { [rollID] = drop }. A drop fits a roll when it isn't decided and its link shows the
-- roll's item name. Rolls for the same item pair off in order, lowest roll ID with lowest key;
-- a roll with no drop left gets none. Neither list is changed.
function Tally.Match(rolls, drops)
	local sortedRolls = { unpack(rolls) }
	table.sort(sortedRolls, ByRollID)
	local sortedDrops = { unpack(drops) }
	table.sort(sortedDrops, ByKey)

	local matches = {}
	local taken = {}
	for _, roll in ipairs(sortedRolls) do
		local wanted = "[" .. roll.name .. "]"
		for index, drop in ipairs(sortedDrops) do
			if not taken[index] and not drop.decided and drop.itemHyperlink:find(wanted, 1, true) then
				taken[index] = true
				matches[roll.rollID] = drop
				break
			end
		end
	end
	return matches
end
