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

- a **dummy aura** (aura 4) with a coefficient strictly between 0 and 1 and no trigger spell (Seal of
  Righteousness's hit). A coefficient of exactly 1 is the client's placeholder.
- a **weapon damage effect** (31, 17, 58, 121) with a coefficient between 0 and 1 on a non-physical
  spell (Holy Strike, Seal of Command's hit).

And one full effect: **proc trigger damage** (aura 43, Holy Shield), kind `damage`.

`SpellLinks.lua`, `[spellID] = { { spell = targetID, label = "proc" | "judgement" | "cast" }, ... }`,
targets always present in `SpellCoefficients`, same class set as the source:

- `proc`: a proc or dummy aura effect of the source names the target as its trigger spell.
- `judgement`: a dummy aura effect of the source holds the target's ID as its base points, and the
  target's name starts with "Judgement". Wins over `proc` for the same target. A Judgement that is itself only a marker resolves to the spell of its name and level.
- `cast`: the source has no scaled effect of its own, and the target has the same name and the same (non-zero)
  spell level (Holy Shock's damage and heal, Consecration).

The data is regenerated for build 1.60.1.71309.

### Line

A linked effect gets the usual line with a prefix: `Proc +9.3% SP: +2 = 11 damage`,
`Judgement +42.9% SP: +9 = 49-54 damage`. `cast` links have no prefix. The description searched for
the effect's number is the hovered spell's. A `bare` effect shows `+10% SP` only.

The low-level cut of a linked effect uses the higher of the two spells' levels: the proc spells sit
at level 1 in the data whatever rank of the seal owns them. This is my call and unverified.

### Judgement

Hovering Judgement (20271) shows the `judgement` lines of the seal the player has up
(`C_UnitAuras.GetPlayerAuraBySpellID` over the known seals), without a prefix. No seal, or auras
secret: no line.

## Secret values

As before: secret stats leave the coefficient only. An aura lookup that returns a secret value or
nil is "no seal".

## In-game checks

Recorded in the plan. None has been run.
