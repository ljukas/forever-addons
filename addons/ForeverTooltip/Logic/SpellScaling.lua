local _, ns = ...

-- The maths behind the spell scaling line (SpellLine.lua), kept apart from the game so it can be
-- read and checked on its own. Spells and effects are entries of Data/SpellCoefficients.lua.
--
-- What a stat adds to a cast:
--   bonus = talents × coefficient × stat × ticks
--
-- On this client a spell's description already holds that bonus (seen in game, 6 December 2026: Holy
-- Light rank 3 read "171 to 198" at 30 bonus healing and "179 to 206" at 41, the data's 150-177 plus
-- 0.714 per point). So the line says how much of the description's number is the stat's, and talents
-- is how much that number exceeds the data's base points plus the bonus.
--
-- The client uses the coefficient as it is, also for spells learned below level 20, so no low-level
-- cut is applied here. Whether the server cuts those is not checked.
ns.SpellScaling = {}

local L = ns.L

local PHYSICAL, HOLY = 1, 2 -- school masks
-- A description number belongs to an effect when it's within this ratio of the effect's untalented
-- value (without the stat's bonus at the low end, with it at the high end): talents raise it (Rake's
-- +10%), and rounding moves small numbers.
local MIN_RATIO, MAX_RATIO = 0.8, 1.6
-- What follows a number that is not an amount: "9 sec", "2 min", "40%", "30 yards" (enUS).
local UNITS = { "^%s*%%", "^%s*sec", "^%s*min", "^%s*hour", "^%s*hr", "^%s*yard", "^%s*yd" }

-- The spell power coefficient of effect: the client's; 0 for physical spells.
function ns.SpellScaling.Coefficient(spell, effect)
	if spell.school == PHYSICAL then
		return 0
	end
	return effect.sp
end

-- The attack power coefficient of effect, 0 unless it has been measured (Data/APCoefficients.lua).
-- The client's own `ap` is not used: the server applies attack power scaling the client data lacks,
-- so a client value can't be told from a placeholder.
function ns.SpellScaling.APCoefficient(spellID, effect)
	local measured = ns.APCoefficients and ns.APCoefficients[spellID]
	return measured and measured[effect.index] or 0
end

-- Whether effect scales with bonus healing rather than the school's bonus damage: heals, and Holy
-- absorbs (Power Word: Shield). Other absorbs (Ice Barrier) use spell damage.
function ns.SpellScaling.UsesHealing(spell, effect)
	return effect.kind == "heal" or (effect.kind == "absorb" and spell.school == HOLY)
end

-- How many times a periodic effect ticks over the spell's duration; 1 for everything else.
function ns.SpellScaling.Ticks(spell, effect)
	if not effect.periodic or effect.period <= 0 or spell.duration <= 0 then
		return 1
	end
	return math.max(1, math.floor(spell.duration / effect.period))
end

-- The number an untalented tooltip would show for effect at playerLevel: base points grown per level
-- between the spell's base and max level, times the ticks for a periodic effect. For an effect with
-- variance this is the middle of the range (Wrath rank 1: base 15, variance 0.154, "13 to 16").
function ns.SpellScaling.ExpectedBase(spell, effect, playerLevel)
	local levels = 0
	if spell.maxLevel > 0 then
		levels = math.max(0, math.min(playerLevel, spell.maxLevel) - spell.baseLevel)
	end
	return (effect.base + effect.perLevel * levels) * ns.SpellScaling.Ticks(spell, effect)
end

local function HasUnit(text, position)
	for _, pattern in ipairs(UNITS) do
		if text:find(pattern, position) then
			return true
		end
	end
	return false
end

-- The amounts in a description, in order: { low, high } each, "52 to 58" and "52-58" read as one
-- range. Decimals ("1.5") and numbers with a unit (UNITS) are not amounts and are left out.
local function ReadNumbers(description)
	-- "1,234" is one number.
	local text = description:gsub("(%d),(%d%d%d)", "%1%2")
	local numbers = {}
	local position = 1
	while true do
		local first, last, low = text:find("(%d+)", position)
		if not first then
			break
		end
		local _, decimalLast = text:find("^%d+%.%d+", first)
		if decimalLast then
			position = decimalLast + 1
		else
			local _, rangeLast, high = text:find("^%s+to%s+(%d+)", last + 1)
			if not rangeLast then
				_, rangeLast, high = text:find("^%s*%-%s*(%d+)", last + 1)
			end
			if rangeLast then
				last = rangeLast
			else
				high = low
			end
			if not HasUnit(text, last + 1) then
				table.insert(numbers, { low = tonumber(low), high = tonumber(high) })
			end
			position = last + 1
		end
	end
	return numbers
end

-- For each effect in expected ({ value = its ExpectedBase, withStat = value plus what the player's
-- stat adds (optional), range = whether its amount varies }), the description amount that is its
-- talented value: { low, high }, or false when none fits. An amount fits from value at the low end to
-- withStat at the high end, since a description may or may not hold the stat's bonus; closeness is
-- judged against withStat, which is what the client's descriptions were seen to hold.
--
-- A varying effect takes a range first and a fixed one a single number, then the closest ratio wins,
-- and each amount goes to one effect only. Shape comes first because a talent lifts every number of
-- a spell alike: by ratio alone, a talented Regrowth's heal and its heal over time, which are about
-- the same size, would take each other's numbers.
function ns.SpellScaling.FindTooltipNumbers(description, expected)
	local numbers = ReadNumbers(description)
	local candidates = {}
	for effectIndex, effect in ipairs(expected) do
		for numberIndex, number in ipairs(numbers) do
			local middle = (number.low + number.high) / 2
			local withStat = effect.withStat or effect.value
			if effect.value > 0 and middle >= effect.value * MIN_RATIO and middle <= withStat * MAX_RATIO then
				table.insert(candidates, {
					effect = effectIndex,
					number = numberIndex,
					shape = (number.low ~= number.high) == effect.range,
					score = math.abs(middle / withStat - 1),
				})
			end
		end
	end
	table.sort(candidates, function(a, b)
		if a.shape ~= b.shape then
			return a.shape
		end
		if a.score ~= b.score then
			return a.score < b.score
		end
		if a.number ~= b.number then
			return a.number < b.number
		end
		return a.effect < b.effect
	end)

	local found, used = {}, {}
	for index = 1, #expected do
		found[index] = false
	end
	for _, pair in ipairs(candidates) do
		if not found[pair.effect] and not used[pair.number] then
			found[pair.effect] = numbers[pair.number]
			used[pair.number] = true
		end
	end
	return found
end

-- What stat adds to one cast, rounded down like the game's tooltips.
function ns.SpellScaling.Bonus(coefficient, stat, ticks, talents)
	return math.floor(talents * coefficient * stat * ticks)
end

local KIND = {
	damage = L.SCALING_DAMAGE,
	heal = L.SCALING_HEAL,
	absorb = L.SCALING_ABSORB,
}

-- What goes before the line of a linked spell's effect, by the link's label ("cast" has none).
local LABEL = {
	proc = L.SCALING_LABEL_PROC,
	judgement = L.SCALING_LABEL_JUDGEMENT,
}

-- "+57.1%": a percentage with at most one decimal.
local function FormatPercent(coefficient)
	local text = ("%.1f"):format(coefficient * 100):gsub("%.0$", "")
	return text .. "%"
end

-- The line's text: the coefficient (per tick, with the tick count, for a periodic effect), then the
-- stat's bonus over the whole cast when bonus is given. With total (the description's amount, a range
-- when totalHigh differs) the bonus is part of it: "+71.4% SP: 21 of 171-198 healing". Without, the
-- description doesn't hold it: "+10% SP: +3". attackPower labels the coefficient AP instead of SP.
-- label (optional) is a link's label, for the prefix: "Judgement +42.9% SP".
function ns.SpellScaling.FormatLine(kind, coefficient, ticks, bonus, total, totalHigh, attackPower, label)
	local text = (attackPower and L.SCALING_AP or L.SCALING_SP):format(FormatPercent(coefficient))
	text = (label and LABEL[label] or "") .. text
	if ticks > 1 then
		text = text .. L.SCALING_TICKS:format(ticks)
	end
	if not bonus then
		return text
	end
	if not total then
		return text .. L.SCALING_BONUS:format(bonus)
	end
	local amount = tostring(total)
	if totalHigh and totalHigh ~= total then
		amount = L.SCALING_RANGE:format(total, totalHigh)
	end
	return text .. L.SCALING_SHARE:format(bonus, amount, KIND[kind])
end

-- Weapon damage spells (Data/WeaponSpells.lua): "Claw the enemy for 154% normal damage plus 41".

-- The percentage in a description that is percent after talents (140 written as "154%"), or nil.
function ns.SpellScaling.FindTooltipPercent(description, percent)
	local best, bestScore
	for number in description:gmatch("(%d+)%s*%%") do
		local ratio = percent > 0 and tonumber(number) / percent or 0
		local score = math.abs(ratio - 1)
		if ratio >= MIN_RATIO and ratio <= MAX_RATIO and (not best or score < bestScore) then
			best, bestScore = tonumber(number), score
		end
	end
	return best
end

-- What the description's amount on top should be near: the data's flat amount, which the tooltip
-- shows multiplied by the spell's percentage (Claw: 27 at 154% reads "41").
function ns.SpellScaling.ExpectedWeaponFlat(flat, percent)
	return percent and flat * percent / 100 or flat
end

-- The damage range of a weapon damage spell: percent (nil: all) of the white damage range plus flat,
-- rounded down like the game's tooltips. It starts from the range as the character sheet and the
-- line show it (low end rounded down, high end up), so the line's own numbers add up.
function ns.SpellScaling.WeaponDamage(minDamage, maxDamage, percent, flat)
	local factor = percent and percent / 100 or 1
	return math.floor(math.floor(minDamage) * factor + flat), math.floor(math.ceil(maxDamage) * factor + flat)
end

-- "154% of 51-65 weapon damage + 41 = 119-141 damage". percent nil and flat 0 leave their part out.
function ns.SpellScaling.FormatWeaponLine(minDamage, maxDamage, percent, flat, low, high)
	local text = L.SCALING_WEAPON:format(math.floor(minDamage), math.ceil(maxDamage))
	if percent then
		text = L.SCALING_WEAPON_PERCENT:format(percent) .. text
	end
	if flat > 0 then
		text = text .. L.SCALING_WEAPON_FLAT:format(flat)
	end
	local amount = low == high and tostring(low) or L.SCALING_RANGE:format(low, high)
	return text .. L.SCALING_TOTAL:format(amount, L.SCALING_DAMAGE)
end
