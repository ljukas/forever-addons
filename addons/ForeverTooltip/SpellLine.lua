local _, ns = ...

-- Adds the spell scaling line to tooltips of the player's own damage, healing and absorb spells: the
-- spell power (or attack power) coefficient and how much of the tooltip's number is the player's stat
-- (the client's descriptions already hold it), e.g. "+71.4% SP: 21 of 171-198 healing". Where the
-- description's number is too low to hold it (Seal of Fury's proc), the line gives the bonus alone:
-- "Proc +10% SP: +3". The maths is in Logic/SpellScaling.lua, the coefficients in Data/.
--
-- A spell whose numbers live in another spell (a seal's proc and Judgement, Holy Shock's damage and
-- heal) gets the lines of those spells, from Data/SpellLinks.lua: "Judgement +42.9% SP: 12 of 56-61
-- damage". Judgement shows the Judgement line of the seal that is up. An effect whose amount the data
-- can't give (bare: Seal of Righteousness, Holy Strike) shows its coefficient only.
--
-- Melee spells that deal weapon damage (Data/WeaponSpells.lua) get a line with the resulting range
-- instead, worked out from the white damage the character sheet shows:
-- "154% of 51-65 weapon damage + 41 = 119-141 damage".
--
-- A tooltip post-call, like Colors.lua, so the line comes back on every rebuild
-- (TOOLTIP_DATA_UPDATE), e.g. once the spell's description has loaded. Blizzard shows (and so
-- resizes) the tooltip itself right after the post-calls, so this never calls Show: from addon code
-- that would run the tooltip's OnShow tainted.
--
-- Only GameTooltip (spellbook, action bars), and only the spell the tooltip is about: not chat links
-- (ItemRefTooltip) and not spells appended to another tooltip, such as a talent's.
--
-- Secret values: when stats are secret (C_Secrets.ShouldUnitStatsBeSecret, or a stat reads secret),
-- the line shows only the coefficient. Secret auras: Judgement gets no line. Nothing here compares or
-- calculates with a secret value.

local SpellScaling = ns.SpellScaling

-- Whether this code may index t (see Colors.lua).
local function IsReadableTable(t)
	return type(t) == "table" and canaccesstable(t)
end

-- The player's spell power for effect: bonus healing, or the best bonus damage among the spell's
-- schools. nil when it reads secret.
local function GetSpellPower(spell, effect)
	if SpellScaling.UsesHealing(spell, effect) then
		local healing = GetSpellBonusHealing()
		if issecretvalue(healing) then
			return nil
		end
		return healing
	end
	local best = 0
	-- GetSpellBonusDamage takes a school index: 2 holy, 3 fire, ... 7 arcane, the bits of the school
	-- mask in order. 1 is physical, which has no spell power (Blizzard's own loops start at 2).
	for index = 2, 7 do
		if bit.band(spell.school, bit.lshift(1, index - 1)) ~= 0 then
			local power = GetSpellBonusDamage(index)
			if issecretvalue(power) then
				return nil
			end
			if power and power > best then
				best = power
			end
		end
	end
	return best
end

-- The player's melee attack power, or nil when it reads secret.
local function GetAttackPower()
	local base, positive, negative = UnitAttackPower("player")
	if issecretvalue(base) or issecretvalue(positive) or issecretvalue(negative) then
		return nil
	end
	return base + positive + negative
end

-- The player's level, or nil when it reads secret.
local function GetPlayerLevel()
	local level = UnitLevel("player")
	if issecretvalue(level) then
		return nil
	end
	return level
end

-- The spell's description, "" when it isn't loaded, can't be found or reads secret.
local function GetDescription(spellID)
	local description = C_Spell.GetSpellDescription(spellID)
	if description == nil or issecretvalue(description) then
		return ""
	end
	return description
end

-- Judgement has no numbers of its own: they are those of the seal the player has up.
local JUDGEMENT = 20271

-- The spells with a Judgement link (the seals), in ID order.
local seals = {}
for sealID, links in pairs(ns.SpellLinks) do
	for _, link in ipairs(links) do
		if link.label == "judgement" then
			table.insert(seals, sealID)
			break
		end
	end
end
table.sort(seals)

-- The seal the player has up, or nil: none, or the player's auras are secret.
local function GetActiveSeal()
	for _, sealID in ipairs(seals) do
		local aura = C_UnitAuras.GetPlayerAuraBySpellID(sealID)
		-- issecretvalue first: a secret value must not be compared, not even with nil.
		if not issecretvalue(aura) and aura then
			return sealID
		end
	end
	return nil
end

-- The effects the tooltip of spellID gets a line for: { spellID, spell, effect, label, linked } each,
-- the spell's own first, then those of its linked spells (Data/SpellLinks.lua) with the link's
-- label. Also returns the spell whose description holds their numbers:
-- spellID, or for Judgement the seal that is up.
local function GetEntries(spellID)
	local entries = {}
	local function Add(id, label)
		local spell = ns.SpellCoefficients[id]
		if not spell then
			return
		end
		for _, effect in ipairs(spell.effects) do
			table.insert(entries, {
				spellID = id,
				spell = spell,
				effect = effect,
				label = label,
				linked = id ~= spellID,
			})
		end
	end

	if spellID == JUDGEMENT then
		local sealID = GetActiveSeal()
		if not sealID then
			return entries, spellID
		end
		local links = ns.SpellLinks[sealID]
		for _, link in ipairs(links) do
			if link.label == "judgement" then
				-- No label: on Judgement's own tooltip the line needs no "Judgement" in front.
				Add(link.spell, nil)
			end
		end
		return entries, sealID
	end

	Add(spellID, nil)
	local links = ns.SpellLinks[spellID]
	if links then
		for _, link in ipairs(links) do
			Add(link.spell, link.label)
		end
	end
	return entries, spellID
end

-- One row per entry and stat it scales with: { entry = its index, coefficient, attackPower }.
local function GetRows(entries)
	local rows = {}
	for index, entry in ipairs(entries) do
		local spellPower = SpellScaling.Coefficient(entry.spell, entry.effect)
		if spellPower > 0 then
			table.insert(rows, { entry = index, coefficient = spellPower })
		end
		local attackPower = SpellScaling.APCoefficient(entry.spellID, entry.effect)
		if attackPower > 0 then
			table.insert(rows, { entry = index, coefficient = attackPower, attackPower = true })
		end
	end
	return rows
end

-- What the description should hold for each entry, for FindTooltipNumbers: value without the
-- player's spell power, withStat with it. An effect with variance is written as a range. A secret
-- level leaves nothing to match (value 0), and so does a bare effect: its base points are not an
-- amount the description shows. A secret spell power leaves withStat at value.
local function GetExpected(entries, level)
	local expected = {}
	for index, entry in ipairs(entries) do
		local effect = entry.effect
		local value = level and not effect.bare and SpellScaling.ExpectedBase(entry.spell, effect, level) or 0
		local withStat = value
		local power = GetSpellPower(entry.spell, effect)
		if power ~= nil then
			local coefficient = SpellScaling.Coefficient(entry.spell, effect)
			withStat = value + coefficient * power * SpellScaling.Ticks(entry.spell, effect)
		end
		expected[index] = {
			value = value,
			withStat = withStat,
			range = effect.variance > 0 and not effect.periodic,
		}
	end
	return expected
end

-- How far below its value with spell power a description's number may be and still hold it: the
-- client rounds its numbers.
local ROUNDING = 1

-- The line for one row. stat nil, a bare effect, or a bonus of 0: coefficient only.
--
-- number found and at least its value with spell power: the description holds the bonus, so the line
-- gives it as part of that number. number found but lower (Seal of Fury's proc stays 9 whatever the
-- spell power): the bonus alone, without talents, which can't be read from such a number. With little spell power the two can't be told apart, and the line
-- then says the number holds it, as it does for every spell of its own checked in game.
--
-- number false: the bonus without talents; for a linked spell's effect the coefficient only, because
-- without its number in the description nothing says the coefficient is for the whole cast
-- (Consecration's is for one tick of a count the data doesn't give).
local function FormatRow(entry, row, stat, expected, number)
	local effect = entry.effect
	local ticks = SpellScaling.Ticks(entry.spell, effect)
	local bonus, low, high
	if stat ~= nil and not effect.bare and (number or not entry.linked) then
		local talents = 1
		if number and expected.value > 0 then
			local middle = (number.low + number.high) / 2
			if not row.attackPower and middle >= expected.withStat - ROUNDING then
				talents = middle / expected.withStat
				low, high = number.low, number.high
			end
		end
		bonus = SpellScaling.Bonus(row.coefficient, stat, ticks, talents)
		-- Nothing added (no spell power yet): "0 of 150-177" would only repeat the tooltip.
		if bonus == 0 then
			bonus, low, high = nil, nil, nil
		end
	end
	return SpellScaling.FormatLine(effect.kind, row.coefficient, ticks, bonus, low, high, row.attackPower, entry.label)
end

-- The weapon damage line for spellID, or nil: when the spell isn't one, the white damage reads secret,
-- or the description's percentage or amount can't be found (no guessing).
local function GetWeaponLine(spellID)
	local weapon = ns.WeaponSpells[spellID]
	if not weapon or C_Secrets.ShouldUnitStatsBeSecret() then
		return nil
	end
	local minDamage, maxDamage = UnitDamage("player")
	if issecretvalue(minDamage) or issecretvalue(maxDamage) then
		return nil
	end
	local description = GetDescription(spellID)
	local percent
	if weapon.percent > 0 then
		percent = SpellScaling.FindTooltipPercent(description, weapon.percent)
		if not percent then
			return nil
		end
	end
	local flat = 0
	if weapon.flat > 0 then
		local expected = { { value = SpellScaling.ExpectedWeaponFlat(weapon.flat, percent), range = false } }
		local number = SpellScaling.FindTooltipNumbers(description, expected)[1]
		if not number then
			return nil
		end
		flat = number.low
	end
	local low, high = SpellScaling.WeaponDamage(minDamage, maxDamage, percent, flat)
	return SpellScaling.FormatWeaponLine(minDamage, maxDamage, percent, flat, low, high)
end

local function AddScalingLines(tooltip, data)
	if tooltip ~= GameTooltip or not ns.Options.Get("spellScaling") or not IsReadableTable(data) then
		return
	end
	local info = tooltip:GetProcessingTooltipInfo()
	if IsReadableTable(info) and info.append then
		return
	end
	local spellID = data.id
	if issecretvalue(spellID) or type(spellID) ~= "number" then
		return
	end
	if not C_SpellBook.IsSpellKnown(spellID) then
		return
	end
	local weaponLine = GetWeaponLine(spellID)
	if weaponLine then
		GameTooltip_AddColoredLine(tooltip, weaponLine, GREEN_FONT_COLOR)
		ns.dev:LogChanged("weapon" .. spellID, weaponLine, "SPELLSCALE", spellID, weaponLine)
	end
	local entries, describedBy = GetEntries(spellID)
	if ns.dev.enabled and spellID == JUDGEMENT then
		-- Which seal Judgement's line came from, or that there was none (describedBy is then Judgement).
		local seal = describedBy ~= spellID and describedBy or "none"
		ns.dev:LogChanged("judgement", seal, "SPELLSCALE", "judgement seal", seal)
	end
	local rows = GetRows(entries)
	if #rows == 0 then
		return
	end

	local statsSecret = C_Secrets.ShouldUnitStatsBeSecret()
	ns.dev:LogChanged("stats", statsSecret, "SPELLSCALE", "stats secret", statsSecret)

	-- With secret stats only the coefficient shows, so there is nothing to match.
	local expected, found = {}, {}
	if not statsSecret then
		expected = GetExpected(entries, GetPlayerLevel())
		found = SpellScaling.FindTooltipNumbers(GetDescription(describedBy), expected)
	end

	local lines = {}
	for _, row in ipairs(rows) do
		local entry = entries[row.entry]
		local stat
		if not statsSecret then
			if row.attackPower then
				stat = GetAttackPower()
			else
				stat = GetSpellPower(entry.spell, entry.effect)
			end
		end
		local line = FormatRow(entry, row, stat, expected[row.entry], found[row.entry] or false)
		GameTooltip_AddColoredLine(tooltip, line, GREEN_FONT_COLOR)
		if ns.dev.enabled then
			-- The stat is not secret here: FormatRow just did arithmetic with it, or it is nil.
			table.insert(lines, ("[stat %s] %s"):format(tostring(stat), line))
		end
	end

	if ns.dev.enabled then
		-- Logged again whenever the lines change: a description that loads late, new gear, a level.
		local text = table.concat(lines, " | ")
		ns.dev:LogChanged("spell" .. spellID, text, "SPELLSCALE", spellID, text)
	end
end

TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, AddScalingLines)
