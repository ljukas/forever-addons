# ForeverTooltip Linked Spell Scaling Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Spell tooltips of spells whose numbers live in another spell (seals, Holy Shock, Consecration, Judgement) get the spell scaling line.

**Architecture:** `scripts/spell-data.sh` writes a third generated file, `Data/SpellLinks.lua`, and a few more effects (some flagged `bare`) into `Data/SpellCoefficients.lua`. `SpellLine.lua` turns the hovered spell's own effects and its linked spells' effects into one list of rows; `Logic/SpellScaling.lua` gains the pure helpers.

**Tech Stack:** bash + awk (generator), Lua 5.1 (addon). No automated tests exist for addon code: each task is checked by `scripts/lint.sh`, by reading the generated data, and in game.

**Spec:** `docs/superpowers/specs/2026-12-06-forevertooltip-linked-spell-scaling-design.md`

## Global Constraints

- One PR, `feat(forevertooltip)`. No SavedVariables, settings or TOC metadata change beyond the new file line.
- Generated files are never edited by hand.
- Nothing compares or calculates with a secret value.
- A `bare` effect never shows a bonus or a total.
- Build for the data: `1.60.1.71309`.

## Review Focus

1. A link rule that fires for another class and puts a wrong line on a tooltip (read the whole generated `SpellLinks.lua`, not only the paladin entries).
2. A linked effect taking a description number that belongs to another effect (Seal of Fury has "30 sec", "9", "100%", "40 to 45", "3 sec").
3. A spell that is both in `SpellCoefficients` and has links showing the same effect twice.
4. Judgement hovered with no seal, or with auras secret in combat: no line and no error.
5. The low-level cut of a linked effect (higher of the two levels): unverified against the server.
   (Superseded: the cut was removed, see "After the first in-game run".)

## Step reviewers

Core four, plus the **shell reviewer** (`scripts/spell-data.sh`).

## In-game checks (none run yet)

> Superseded by the table under "After the first in-game run (10 December 2026)" at the end: the
> line no longer has a `= total` form and the coefficient is no longer cut for low-level spells.
> The table below is the plan as first written.

All log under `SPELLSCALE` (`scripts/devlog.sh --tag SPELLSCALE`), which prints the spell ID and its lines.

| Check | Expect |
| --- | --- |
| Hover Holy Light on the paladin with the module on | `647 ... +55.3% SP: ... healing` |
| Hover Seal of Fury rank 2 (1311656) | a `Proc` line ending `= 9 damage` at 0 spell power and a `Judgement` line ending `= 40-45 damage` |
| Hover Judgement with Seal of Fury up, then with no seal | the Judgement line; then no `20271` line |
| Hover Seal of Righteousness, Holy Strike | coefficient only, no `=` |
| Compare a Judgement of Fury hit in the combat log with the line | the hit is inside the line's range (checks the client coefficient and the level cut) |

---

### Task 1: Generator writes the links and the extra effects

**Files:**
- Modify: `scripts/spell-data.sh`
- Create (generated): `addons/ForeverTooltip/Data/SpellLinks.lua`
- Regenerated: `addons/ForeverTooltip/Data/SpellCoefficients.lua`, `Data/WeaponSpells.lua`
- Modify: `addons/ForeverTooltip/ForeverTooltip.toc` (add `Data/SpellLinks.lua` after `Data/WeaponSpells.lua`)

**Interfaces — produces:**
- `ns.SpellCoefficients[id].effects[n].bare` (`true` or absent).
- `ns.SpellLinks[sourceID] = { { spell = targetID, label = "proc" | "judgement" | "cast" }, ... }`, targets in ID order, every target a key of `ns.SpellCoefficients`.

- [ ] Fetch `SpellName` too (its own download, outside the "no quoted fields" check: ID is the text before the first comma, the name is the rest without quotes).
- [ ] Effects, per the spec's "Data" section: aura 43 → `damage`; aura 4 with `0 < sp < 1` and no trigger spell → `damage`, `bare`; effects 31/17/58/121 with `0 < sp < 1` on a non-physical spell → `damage`, `bare`. Record every aura effect's trigger spell and every aura-4 effect's integer base points for the links.
- [ ] Links, in the `END` block after the set of written spells is known, by the spec's three rules; `judgement` beats `proc` for one target; a source never links to itself; source and target share `SpellClassSet`.
- [ ] Run `scripts/spell-data.sh 1.60.1.71309`. Check: `[1311656]` links to 1311654 (`proc`) and 1311655 (`judgement`); `[1311606]` to 1311604 and 1311605 (`cast`); `[21084]` has a `bare` effect; then read every non-paladin link and effect the change added and rule on each.
- [ ] `scripts/lint.sh`, commit `feat(forevertooltip,scripts): generate spell links and bare effects`.

### Task 2: Pure helpers

> Superseded in part: `Coefficient` lost its `minLevel` argument and the low-level cut, so the
> "check by reading" step below no longer holds (Wrath rank 1 now gives its full coefficient). See
> "After the first in-game run".

**Files:** Modify `addons/ForeverTooltip/Logic/SpellScaling.lua`, `addons/ForeverTooltip/Core.lua` (strings).

**Interfaces — produces:**
- `ns.SpellScaling.Coefficient(spell, effect, minLevel)`: `minLevel` (optional number) raises the level used for the low-level cut to `math.max(spell.level, minLevel)`; a spell level of 0 still means no cut.
- `ns.SpellScaling.FormatLine(kind, coefficient, ticks, bonus, total, totalHigh, attackPower, label)`: `label` is `"proc"`, `"judgement"` or nil; prefixes `L.SCALING_LABEL_PROC = "Proc "` / `L.SCALING_LABEL_JUDGEMENT = "Judgement "`.

- [ ] Implement both; existing callers keep working with the new arguments nil.
- [ ] Check by reading: Wrath rank 1 (level 1) still gives 0.2875 × its coefficient; a level-1 target with `minLevel` 18 gives 0.925 ×.
- [ ] `scripts/lint.sh`, commit `feat(forevertooltip): label linked scaling lines`.

### Task 3: Linked rows, Judgement

> Superseded in part: entries have no `minLevel`. See "After the first in-game run".

**Files:** Modify `addons/ForeverTooltip/SpellLine.lua`, `addons/ForeverTooltip/CHANGELOG.md`.

**Interfaces — consumes:** Task 1's tables, Task 2's functions.

- [ ] Replace `GetScaledEffects` / `GetExpected` with one list of entries `{ spell, effect, label, minLevel }`: the hovered spell's own effects (when it is in `ns.SpellCoefficients`), then each link's target effects (`label` nil for `cast`). `expected[i]` and `found[i]` are indexed by entry. The description searched is always the hovered spell's.
- [ ] A `bare` entry: `FormatLine` with the coefficient only, whatever the stats.
- [ ] Judgement (`20271`): its links are the `judgement` links of the first seal in `ns.SpellLinks` for which `C_UnitAuras.GetPlayerAuraBySpellID(sealID)` returns a non-secret table, shown with `label` nil. The seal list is built once at load. The description searched is the seal's (`GetDescription(sealID)`).
- [ ] Log each line as today (`SPELLSCALE`), so the in-game checks read them.
- [ ] CHANGELOG line under `## Unreleased`, for players.
- [ ] `stylua addons template types`, `scripts/lint.sh`, commit `feat(forevertooltip): show scaling for seals and other linked spells`.

## After the step review (6 December 2026)

Changes the reviewers' findings led to, all in this PR:

- `cast` links are narrowed (spellbook sources only, no same-kind variants, one caster per name and
  level): 218 linked spells became 102. `ns.SpellLinks[id].level` was added to the interface.
- A linked effect without its number in the description shows the coefficient only.
- The generator no longer adds keys to `classSpell` while walking it, writes `SpellLinks.lua` through
  the temp folder like the other two files, and stops when `SpellName` is empty or misshapen.
- Judgement logs which seal it used (`SPELLSCALE judgement seal <id or none>`), so the "no seal"
  check can be read from the devlog.
- The de-duplication of identical lines was removed again: the narrowed links made it unnecessary,
  and it changed seven plain spells.

Non-paladin links that remain, read one by one and kept as unverified in game: Arcane Missiles
(5 ranks), Blizzard, Rain of Fire, Hurricane, Mind Sear, Frozen Orb (channelled: coefficient only,
as their numbers are not in the description per tick), Serpent Sting, Shadowguard, Touch of
Weakness, Magma Totem, Penance, Lifebloom, Light's Vigil, Contingency Plan, Regeneration, and the
procs of Nature's Grasp, Deep Freeze, Immolation Aura and Sacred Shield.

Extra in-game checks:

| Check | Expect |
| --- | --- |
| Which Seal of Righteousness rank 1 the paladin has (20154 or 21084) | 21084: Judgement works with it up. 20154 has no Judgement link in the data, so Judgement shows nothing |
| Hover Consecration | `+4.2% SP` only |
| Hover Judgement with no seal | `SPELLSCALE judgement seal none` |

## After the first in-game run (10 December 2026)

The first run showed that the client's description numbers can already hold the player's spell
power (spec: "After the first in-game run"). What was seen, on a level 20 paladin: Holy Light
rank 3, a spell learned below level 20, moved by its full coefficient (0.714 per point), and
Exorcism and Flash of Light by theirs. Not every number does: Seal of Fury's proc stayed at 9. No
other class, and no other spell learned below level 20, was checked. What changed against the tasks
above:

- `ns.SpellScaling.Coefficient(spell, effect)` returns the full coefficient: no `minLevel`, no
  low-level cut. Entries are `{ spell, effect, label }`.
- The line never ends in `= total`. A matched number that holds the bonus reads
  `+71.4% SP: 21 of 171-198 healing`; a matched number that does not reads `Proc +10% SP: +3`; an
  unmatched linked effect, a `bare` effect, secret stats and a bonus of 0 show the coefficient only.

These checks replace the first table. All were read from the devlog at 41 spell power:

| Check | Expect |
| --- | --- |
| Hover Holy Light rank 3 (647) | `+71.4% SP: 29 of 179-206 healing` |
| Hover Exorcism (879), Flash of Light (19750) | `17 of 92-103 damage`, `17 of 61-68 healing` |
| Hover Seal of Fury rank 2 (1311656) | `Proc +10% SP: +4` and `Judgement +42.9% SP: +17` |
| Hover Seal of Righteousness rank 3 (20288) | `+10% SP` and `Judgement +42.9% SP: 17 of 63-68 damage` |
| Hover Holy Strike (1866), Consecration (26573) | `+42.9% SP`; `+4.2% SP: +1` |

Still unchecked: Judgement hovered with a seal up after this change, and whether the server cuts
the bonus of low-level spells where the client's description does not.
