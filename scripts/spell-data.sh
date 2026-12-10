#!/usr/bin/env bash
# Generates addons/ForeverTooltip/Data/SpellCoefficients.lua, Data/WeaponSpells.lua and
# Data/SpellLinks.lua from the Forever client's own spell data, as wago.tools publishes it (product wowf). Run it again after a game patch, with the new build:
#
#   scripts/spell-data.sh 1.60.1.71309
#
# Builds are listed at https://wago.tools/builds (product wowf). The tables used:
#   SpellEffect        base points, per-level growth, variance, SP and AP coefficients, tick period
#   SpellClassOptions  which spells are class spells (SpellClassSet > 0)
#   SpellLevels        the spell's level, and the levels its base points grow between
#   SpellMisc          school mask and duration index
#   SpellDuration      duration in milliseconds, for the number of ticks
#   SpellCategories    melee or ranged (DefenseType), for the weapon damage spells
#   SpellName          the spell's name, for the links (a seal's Judgement, a spell cast under the same name)
#   SkillLineAbility   which spells are in a spellbook, for the cast links
# Columns are found by their header names, so a reordered table still reads right; a missing column
# stops the script.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

[[ $# -eq 1 ]] || die "usage: scripts/spell-data.sh <build, e.g. 1.60.1.71309>"
BUILD="$1"
[[ "$BUILD" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "not a build: $BUILD"
OUT="$ADDONS_DIR/ForeverTooltip/Data/SpellCoefficients.lua"
WEAPON_OUT="$ADDONS_DIR/ForeverTooltip/Data/WeaponSpells.lua"
LINKS_OUT="$ADDONS_DIR/ForeverTooltip/Data/SpellLinks.lua"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for table in SpellEffect SpellClassOptions SpellLevels SpellMisc SpellDuration SpellCategories SkillLineAbility; do
	echo "==> Fetching $table ($BUILD)"
	curl -fsSL -o "$TMP/$table.csv" "https://wago.tools/db2/$table/csv?build=$BUILD" ||
		die "could not download $table for build $BUILD"
	# The tables used are all numeric. A quoted field would mean a text column and break the split below.
	if grep -q '"' "$TMP/$table.csv"; then
		die "$table has quoted fields; this script splits on commas only"
	fi
done
# SpellName is text: its rows are read as "ID, then the rest", not split on commas.
echo "==> Fetching SpellName ($BUILD)"
curl -fsSL -o "$TMP/SpellName.csv" "https://wago.tools/db2/SpellName/csv?build=$BUILD" ||
	die "could not download SpellName for build $BUILD"

# LC_ALL=C: some awks read and print decimals with the locale's comma, which would zero every coefficient.
LC_ALL=C awk -F, -v build="$BUILD" -v weaponOut="$TMP/weapon.lua" -v linksOut="$TMP/links.body" '
	# Reads the header of each table into col[table, name] = index.
	FNR == 1 {
		table = FILENAME
		sub(/.*\//, "", table)
		sub(/\.csv$/, "", table)
		for (i = 1; i <= NF; i++) {
			name = $i
			sub(/\r$/, "", name)
			col[table, name] = i
		}
		next
	}
	function get(name) {
		if (!((table, name) in col)) {
			print "error: " table " has no column " name > "/dev/stderr"
			failed = 1
			exit 1
		}
		value = $(col[table, name])
		sub(/\r$/, "", value)
		return value
	}
	# Numbers as Lua literals: at most four decimals, no trailing zeros.
	function num(v) {
		v = sprintf("%.4f", v)
		sub(/0+$/, "", v)
		sub(/\.$/, "", v)
		if (v == "-0") v = "0"
		return v
	}
	# Adds target to the links of the source being written, unless an earlier rule already linked it.
	function addLink(target, label) {
		if (target in linked) return
		linked[target] = 1
		linkTarget[++linkCount] = target; linkLabel[target] = label
	}
	# Where a target sorts within its line: procs, then Judgements, then casts, each by ID.
	function linkOrder(target) {
		return (linkLabel[target] == "proc" ? 0 : linkLabel[target] == "judgement" ? 1 : 2) * 100000000 + target
	}
	# Adds the spells of key (name, level, class) to the links, except where two of them have the same
	# kinds of effect: those are variants of one spell (Lightning Shield has three), and nothing here
	# says which one the player casts.
	function addSame(key, label,    same, count, k, seen) {
		count = split(sameCast[key], same, " ")
		for (k = 1; k <= count; k++) seen[kinds[same[k]]]++
		for (k = 1; k <= count; k++) if (seen[kinds[same[k]]] == 1) addLink(same[k], label)
	}
	# Text, so not split on commas: the ID is what comes before the first one, the name is the rest.
	table == "SpellName" {
		if (col[table, "ID"] != 1) {
			print "error: SpellName does not start with its ID column" > "/dev/stderr"
			failed = 1
			exit 1
		}
		comma = index($0, ",")
		id = substr($0, 1, comma - 1); name = substr($0, comma + 1)
		gsub(/"|\r/, "", name)
		spellName[id] = name
		names++
		next
	}
	table == "SkillLineAbility" { book[get("Spell")] = 1; next }
	table == "SpellDuration" { duration[get("ID")] = get("Duration"); next }
	table == "SpellClassOptions" { if (get("SpellClassSet") + 0 > 0) classSpell[get("SpellID")] = get("SpellClassSet") + 0; next }
	table == "SpellLevels" {
		if (get("DifficultyID") != 0) next
		id = get("SpellID")
		spellLevel[id] = get("SpellLevel"); baseLevel[id] = get("BaseLevel"); maxLevel[id] = get("MaxLevel")
		next
	}
	table == "SpellMisc" {
		if (get("DifficultyID") != 0) next
		id = get("SpellID")
		school[id] = get("SchoolMask"); durationIndex[id] = get("DurationIndex")
		next
	}
	table == "SpellCategories" { if (get("DifficultyID") == 0) defense[get("SpellID")] = get("DefenseType") + 0; next }
	table == "SpellEffect" {
		if (get("DifficultyID") != 0) next
		id = get("SpellID")
		effect = get("Effect") + 0; aura = get("EffectAura") + 0
		# school[] below comes from SpellMisc, so SpellMisc must be read before SpellEffect.
		# Weapon damage: 31 a percentage of it, 17 and 58 an amount on top. 121 works from a normalized
		# weapon speed, which the white damage range does not show, so those spells are left out.
		if (effect == 31 && !(id in weaponPercent)) weaponPercent[id] = get("EffectBasePointsF")
		if ((effect == 17 || effect == 58) && !(id in weaponFlat)) weaponFlat[id] = get("EffectBasePointsF")
		if (effect == 121) normalized[id] = 1
		if (effect == 17 || effect == 31 || effect == 58) weapon[id] = 1
		sp = get("EffectBonusCoefficient") + 0; trigger = get("EffectTriggerSpell") + 0
		points = get("EffectBasePointsF") + 0
		isAura = (effect == 6 || effect == 35)
		# For the links: the spell a proc (42) or dummy (4) aura triggers, and a spell ID a dummy aura
		# holds as its base points (a seal keeps its Judgement there).
		if (isAura && (aura == 4 || aura == 42) && trigger > 0) procOf[id, ++procs[id]] = trigger
		if (isAura && aura == 4 && points >= 1 && points == int(points)) heldBy[id, ++held[id]] = sprintf("%d", points)
		kind = ""; periodic = "false"; bare = 0; dummy = 0
		if (effect == 2 || effect == 9) kind = "damage"
		else if (effect == 10) kind = "heal"
		else if (isAura) {
			periodic = "true"
			if (aura == 3 || aura == 53) kind = "damage"
			else if (aura == 8) kind = "heal"
			else if (aura == 69) { kind = "absorb"; periodic = "false" }
			# Damage dealt when the aura procs (Holy Shield).
			else if (aura == 43) { kind = "damage"; periodic = "false" }
			# A dummy aura with a real coefficient (1 is a placeholder): the server works the amount out
			# (Seal of Righteousness, from weapon speed), so only the coefficient is known.
			else if (aura == 4 && sp > 0 && sp < 1) { kind = "damage"; periodic = "false"; bare = 1; dummy = 1 }
		}
		# Weapon damage with spell power on top (Holy Strike): the weapon part is not in this data.
		else if ((effect == 17 || effect == 31 || effect == 58 || effect == 121) && sp > 0 && sp < 1 && school[id] + 0 != 1) { kind = "damage"; bare = 1 }
		if (kind == "") next
		n = ++effects[id]
		e[id, n, "bare"] = bare; e[id, n, "dummy"] = dummy
		e[id, n, "index"] = get("EffectIndex"); e[id, n, "kind"] = kind; e[id, n, "periodic"] = periodic
		e[id, n, "base"] = get("EffectBasePointsF"); e[id, n, "perLevel"] = get("EffectRealPointsPerLevel")
		e[id, n, "variance"] = get("Variance"); e[id, n, "sp"] = get("EffectBonusCoefficient")
		e[id, n, "ap"] = get("BonusCoefficientFromAP"); e[id, n, "period"] = get("EffectAuraPeriod")
		next
	}
	END {
		if (failed) exit 1
		print "local _, ns = ..."
		print ""
		print "-- GENERATED by scripts/spell-data.sh " build ". Do not edit: run the script again."
		print "--"
		print "-- The Forever client'"'"'s own spell data for class spells with a damage, heal or absorb effect that"
		print "-- scales with spell power or attack power. Per spell: school mask, level, the levels its base"
		print "-- points grow between (maxLevel 0: no growth), duration in ms (0: none), and per effect: index,"
		print "-- kind, periodic, base points (per tick when periodic), growth per level, variance, coefficients"
		print "-- from spell power (sp, per tick when periodic) and attack power (ap), tick period in ms."
		print "-- sp is 0 for physical spells: the client gives them a placeholder coefficient of 1."
		print "ns.SpellCoefficientsBuild = \"" build "\""
		print ""
		print "-- One line per spell and per effect: StyLua would spread this over 20 times the lines."
		print "-- stylua: ignore"
		print "ns.SpellCoefficients = {"
		count = 0
		for (id in effects) ids[++count] = id + 0
		# Insertion sort by spell ID: a stable file keeps diffs between builds readable.
		for (i = 2; i <= count; i++) {
			v = ids[i]
			for (j = i - 1; j >= 1 && ids[j] > v; j--) ids[j + 1] = ids[j]
			ids[j + 1] = v
		}
		written = 0
		for (i = 1; i <= count; i++) {
			id = ids[i]
			if (!(id in classSpell)) continue
			physical = (school[id] + 0 == 1)
			scaled = 0
			for (n = 1; n <= effects[id]; n++) {
				if (physical) e[id, n, "sp"] = 0
				# A dummy aura on a spell with a proc is bookkeeping for that proc: the proc spell has the
				# coefficient that counts, and is linked below.
				if (e[id, n, "dummy"] && procs[id] > 0) e[id, n, "skip"] = 1
				else if (e[id, n, "sp"] + 0 > 0 || e[id, n, "ap"] + 0 > 0) scaled = 1
			}
			if (!scaled) continue
			inTable[id] = 1
			# The kinds of effect the spell is written with, for addSame: " damage heal".
			for (n = 1; n <= effects[id]; n++) if (!e[id, n, "skip"]) kinds[id] = kinds[id] " " e[id, n, "kind"]
			ms = duration[durationIndex[id]] + 0
			if (ms < 0) ms = 0
			printf "\t[%d] = { school = %d, level = %d, baseLevel = %d, maxLevel = %d, duration = %d, effects = {\n", id, school[id], spellLevel[id], baseLevel[id], maxLevel[id], ms
			# Effects in EffectIndex order, whatever order the rows of the table come in.
			for (k = 1; k <= effects[id]; k++) order[k] = k
			for (k = 2; k <= effects[id]; k++) {
				v = order[k]
				for (j = k - 1; j >= 1 && e[id, order[j], "index"] + 0 > e[id, v, "index"] + 0; j--) order[j + 1] = order[j]
				order[j + 1] = v
			}
			for (k = 1; k <= effects[id]; k++) {
				n = order[k]
				if (e[id, n, "skip"]) continue
				printf "\t\t{ index = %d, kind = \"%s\", periodic = %s, base = %s, perLevel = %s, variance = %s, sp = %s, ap = %s, period = %d%s },\n", e[id, n, "index"], e[id, n, "kind"], e[id, n, "periodic"], num(e[id, n, "base"]), num(e[id, n, "perLevel"]), num(e[id, n, "variance"]), num(e[id, n, "sp"]), num(e[id, n, "ap"]), e[id, n, "period"], (e[id, n, "bare"] ? ", bare = true" : "")
			}
			print "\t} },"
			written++
		}
		print "}"
		print written " spells" > "/dev/stderr"
		# No spell at all means the tables came back empty or from another game: keep the old file.
		if (written == 0) exit 1

		# Without names there would be no judgement or cast link, and nothing else would notice.
		if (names + 0 == 0) {
			print "error: SpellName is empty" > "/dev/stderr"
			exit 1
		}
		# Links: one line per source, "ID<tab>Lua", in no order; the shell sorts them by ID.
		for (id in inTable) {
			key = spellName[id] SUBSEP spellLevel[id] SUBSEP classSpell[id]
			sameCast[key] = sameCast[key] " " id
		}
		# How many spellbook spells without scaling share a name, level and class: two ranks that do (Arcane
		# Missiles) cannot both be the caster of the one spell found under that key.
		for (id in classSpell) {
			if ((id in book) && !(id in inTable) && spellName[id] != "" && spellLevel[id] + 0 > 0) casters[spellName[id] SUBSEP spellLevel[id] SUBSEP classSpell[id]]++
		}
		links = 0
		for (id in classSpell) {
			split("", linked); split("", linkTarget); split("", linkLabel); linkCount = 0
			linked[id] = 1
			for (k = 1; k <= held[id]; k++) {
				target = heldBy[id, k]
				# "in" first: reading classSpell[target] would add the target to the array being walked.
				# Judge?ment: the client writes "Judgement"; the other spelling would drop every link.
				if (!(target in classSpell) || classSpell[target] != classSpell[id] || spellName[target] !~ /^Judge?ment/) continue
				if (target in inTable) addLink(target, "judgement")
				# The Judgement is itself only a marker for a spell of its name and level (Command).
				else if (spellLevel[target] + 0 > 0) addSame(spellName[target] SUBSEP spellLevel[target] SUBSEP classSpell[target], "judgement")
			}
			for (k = 1; k <= procs[id]; k++) {
				target = procOf[id, k]
				if ((target in inTable) && classSpell[target] == classSpell[id]) addLink(target, "proc")
			}
			# Level 0 is "no level" (talents, passives), which would tie every same-named spell together.
			key = spellName[id] SUBSEP spellLevel[id] SUBSEP classSpell[id]
			if ((id in book) && !(id in inTable) && casters[key] == 1) addSame(key, "cast")
			if (linkCount == 0) continue
			for (i = 2; i <= linkCount; i++) {
				v = linkTarget[i]
				for (j = i - 1; j >= 1 && linkOrder(linkTarget[j]) > linkOrder(v); j--) linkTarget[j + 1] = linkTarget[j]
				linkTarget[j + 1] = v
			}
			line = ""
			for (i = 1; i <= linkCount; i++) line = line sprintf(" { spell = %d, label = \"%s\" },", linkTarget[i], linkLabel[linkTarget[i]])
			printf "%d\t\t[%d] = { level = %d,%s },\n", id, id, spellLevel[id], line > linksOut
			links++
		}
		print links " linked spells" > "/dev/stderr"
		if (links == 0) exit 1

		print "local _, ns = ..." > weaponOut
		print "" > weaponOut
		print "-- GENERATED by scripts/spell-data.sh " build ". Do not edit: run the script again." > weaponOut
		print "--" > weaponOut
		print "-- Melee class spells that deal weapon damage: percent of the weapon damage (0: all of it, as" > weaponOut
		print "-- the spell has no percentage) and the base amount added on top (0: none), before talents." > weaponOut
		print "-- stylua: ignore" > weaponOut
		print "ns.WeaponSpells = {" > weaponOut
		count = 0
		for (id in weapon) wids[++count] = id + 0
		for (i = 2; i <= count; i++) {
			v = wids[i]
			for (j = i - 1; j >= 1 && wids[j] > v; j--) wids[j + 1] = wids[j]
			wids[j + 1] = v
		}
		weapons = 0
		for (i = 1; i <= count; i++) {
			id = wids[i]
			if (!(id in classSpell) || (id in normalized) || defense[id] != 2) continue
			# Plain weapon damage with nothing on top: the line would only repeat the white damage.
			if (weaponPercent[id] + 0 <= 0 && weaponFlat[id] + 0 <= 0) continue
			printf "\t[%d] = { percent = %s, flat = %s },\n", id, num(weaponPercent[id] + 0), num(weaponFlat[id] + 0) > weaponOut
			weapons++
		}
		print "}" > weaponOut
		print weapons " weapon damage spells" > "/dev/stderr"
		if (weapons == 0) exit 1
	}
' "$TMP/SpellName.csv" "$TMP/SkillLineAbility.csv" "$TMP/SpellDuration.csv" "$TMP/SpellClassOptions.csv" "$TMP/SpellLevels.csv" "$TMP/SpellMisc.csv" "$TMP/SpellCategories.csv" "$TMP/SpellEffect.csv" >"$TMP/out.lua"

mkdir -p "$(dirname "$OUT")"
{
	cat <<EOF
local _, ns = ...

-- GENERATED by scripts/spell-data.sh $BUILD. Do not edit: run the script again.
--
-- Spells whose numbers live in another spell: [spell] = its own level (0: none) and the spells of
-- Data/SpellCoefficients.lua that carry its numbers, each with how it is tied to the spell:
--   judgement  a dummy aura of the spell holds its ID (or that of a marker with its name and level),
--              and its name starts with "Judgement" (a seal)
--   proc       an aura of the spell triggers it
--   cast       the spell is in a spellbook and has no scaling of its own, and this one has its name
--              and (non-zero) level
--              (Holy Shock); left out when two such spells have the same kinds of effect, or when
--              another spellbook spell without scaling shares that name and level
-- stylua: ignore
ns.SpellLinks = {
EOF
	sort -n "$TMP/links.body" | cut -f2-
	echo "}"
} >"$TMP/links.lua"

mv "$TMP/out.lua" "$OUT"
mv "$TMP/weapon.lua" "$WEAPON_OUT"
mv "$TMP/links.lua" "$LINKS_OUT"
echo "==> Wrote $OUT, $WEAPON_OUT and $LINKS_OUT"
