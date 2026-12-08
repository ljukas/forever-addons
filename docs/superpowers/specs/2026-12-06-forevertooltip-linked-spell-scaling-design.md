# ForeverTooltip: scaling lines for spells whose numbers live in another spell

Follows `2026-11-23-forevertooltip-spell-scaling-design.md`. Approved by the user on 6 December 2026
("Yes, build it"), after asking that every paladin spell be covered.

## Why

The spell scaling line is keyed by the hovered spell's ID. Many paladin spells are only a marker in
the spellbook: a seal's hit damage and its Judgement are separate spells, Holy Shock casts a damage
or a heal spell, Consecration's damage is a spell of its own. Those tooltips get no line today.

(The user's first report, Holy Light, had another cause: ForeverTooltip was switched off on that
character. Its data was already there.)

## Goals

- Every paladin spell whose client data carries a spell power coefficient gets a line, on the
  spellbook spell the player hovers.
- The mechanism is general: links come from the client data, so other classes' proc spells are
  picked up by the same rules.

## Non-goals

- Spells with no spell power scaling in the client data (blessings, auras, Lay on Hands, Seals of
  Light, Wisdom, Justice and the Crusader, Shield of Righteousness, Hammer of the Righteous).
- Measuring what the server really applies. The lines show the client's coefficients.

## Anti-goal

A total the data can't back up. Where the amount depends on something the data doesn't give (weapon
speed, a normalized weapon hit, an unknown tick count), the line shows the coefficient and nothing
else.

## Approaches

1. **Links generated from the client data, plus name-and-level matching (chosen).**
   `scripts/spell-data.sh` writes `Data/SpellLinks.lua`: hovered spell → the spells that carry its
   numbers. Covers every class with the same rules, and a game patch is one script run.
2. A hand-kept paladin table. Quick, but it rots with every patch and helps no other class.
3. Resolving links in game from the description. The client offers no API from a seal to its proc.

## Design

### Data (generator)

`SpellCoefficients.lua` gains effects it left out, each one flagged `bare = true` (coefficient only):

- a **dummy aura** (aura 4) with a coefficient strictly between 0 and 1 (Seal of Righteousness's
  hit). A coefficient of exactly 1 is the client's placeholder. It is left out when any proc or dummy
  aura of the same spell has a trigger spell: the dummy is then bookkeeping for that proc (Seal of
  Fury's 0.09 next to its proc spell's 0.10).
- a **weapon damage effect** (31, 17, 58, 121) with a coefficient between 0 and 1 on a non-physical
  spell (Holy Strike, Seal of Command's hit).

And one full effect: **proc trigger damage** (aura 43, Holy Shield), kind `damage`.

`SpellLinks.lua`, `[spellID] = { level = the spell's own level, { spell = targetID, label = "proc" |
"judgement" | "cast" }, ... }`. `level` is there because the hovered spell is often not in
`SpellCoefficients`. Targets are always present in `SpellCoefficients`, in the same class set as the
source, procs first, then Judgements, then casts, each by ID:

- `proc`: a proc (42) or dummy (4) aura effect of the source names the target as its trigger spell.
- `judgement`: a dummy aura effect of the source holds the target's ID as its base points, and the
  target's name starts with "Judgement". Wins over `proc` for the same target. A Judgement that is
  itself only a marker resolves to the spell of its name and level.
- `cast`: the source is a spellbook spell (`SkillLineAbility`) with no scaled effect of its own, and
  the target has the same name and the same non-zero spell level (Holy Shock's damage and heal,
  Consecration). Two guards, both found in review: targets with the same kinds of effect are all
  left out (Lightning Shield has three variants, and nothing says which one the player casts), and
  so is the whole link when another spellbook spell without scaling shares the name and level
  (Arcane Missiles ranks 7 and 8 both sit at level 56).

The data is regenerated for build 1.60.1.71309.

Not covered, because the client data has no coefficient: Seal of Righteousness rank 8 (20293).

### Line

A linked effect gets the usual line with a prefix: `Proc +9.3% SP: +4 = 13 damage`,
`Judgement +39.7% SP: +20 = 60-65 damage`. `cast` links have no prefix. The description searched for
the effect's number is the hovered spell's. A `bare` effect shows `+2.9% SP` only (the low-level cut
applies to it like to any other).

A linked effect whose number is not found in the description shows the coefficient only, with no
bonus: without the number nothing says the coefficient is for the whole cast. Consecration's 4.2%
is for one tick of a count the data doesn't give.

The low-level cut of a linked effect uses the higher of the two spells' levels (the linking spell's
and the target's): the proc spells sit at level 1 in the data whatever rank of the seal owns them.
This is my call and unverified. Known doubt from review: some newer spells (Serpent Sting's
425728-425730) carry a coefficient that already looks cut, and would be cut twice.

### Judgement

Hovering Judgement (20271) shows the `judgement` lines of the seal the player has up
(`C_UnitAuras.GetPlayerAuraBySpellID` over the known seals), without a prefix. The description
searched and the level used are that seal's. No seal, or auras secret: no line.

## Secret values

As before: secret stats leave the coefficient only. An aura lookup that returns a secret value or
nil is "no seal".

## In-game checks

Recorded in the plan. None has been run.

## After the first in-game run (6 December 2026)

The run showed that the client's spell descriptions already include the player's spell power (Holy
Light rank 3: 171-198 at 30 bonus healing, 179-206 at 41; the data's base is 150-177). The line as
designed above, and as already in main, added the bonus a second time. Changed in this PR, for every
spell and not just the linked ones:

- A matched number is taken to hold the bonus: `+71.4% SP: 21 of 171-198 healing`. Talents are the
  number over base plus bonus.
- A matched number more than 1 below base plus bonus does not hold it (Seal of Fury's proc stays 9):
  the bonus alone, without talents, `Proc +10% SP: +3`. With little spell power the two cases can't
  be told apart, and the line says the number holds it.
- Matching accepts a number from 0.8 × base to 1.6 × (base plus bonus), judged by closeness to base
  plus bonus.
- The low-level cut is gone, and with it the guess about a linked effect's level: the client's own
  number uses the full coefficient for Holy Light rank 3. Whether the server cuts low ranks is
  unchecked. `ns.SpellLinks[id].level` stays in the data, unused.

Examples in the sections above that end in `+N = total` are from before this change.

Open: Seal of Fury's Judgement number moves with something the data doesn't explain (42-47 at 30
spell power, 45-50 at 41), so its line shows the bonus alone.
