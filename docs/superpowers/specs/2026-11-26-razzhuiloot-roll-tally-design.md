# RazzhUILoot: roll tally beside the roll window

## Intent

When the group rolls on an item, show beside Blizzard's roll window how the others have chosen so
far, so the player can decide with that in view. Counts at a glance, names on hover.

## Goals

- A strip on the **right edge of each roll window** (`GroupLootFrame1..4`): the Need, Greed and Pass
  icons in a column, each with its count.
- Hovering the strip lists who chose what, plus who hasn't chosen yet ("Waiting"), names in class
  colours.
- **Everything sits to the right of the roll window.** Up to four roll windows stack vertically,
  100 px apart, so neither the strip nor the hover list may reach above or below its own window's
  row into another window. The strip stays within the window's height (67 px); the hover list
  opens to the right of the strip and grows rightwards (one line per choice, names comma-separated),
  never taller than the row for a 5-player group.
- Updates live as choices come in.

## Non-goals (this slice)

Options, saved settings, roll numbers, a winner display, the gamepad roll UI, master loot.

## Anti-goals

- Covering a roll window, its buttons or its timer, of this item or another.
- Touching Blizzard's roll frames beyond parenting our own frame to them: no overwritten fields or
  functions (taint), the roll buttons must keep working in combat.

## Constraints

- A new module `addons/RazzhUILoot` (RazzhUI naming, `## Dependencies: RazzhUI`). No SavedVariables.
- Native look: atlases `lootroll-icon-need`, `lootroll-icon-greed`, `lootroll-icon-pass` (what
  `LootHistory.lua` uses for the same states), `GameTooltip` for the hover list, `NEED`, `GREED`,
  `PASS` global strings, `RAID_CLASS_COLORS`.
- Our strip is a plain, non-secure frame parented to a non-secure Blizzard frame; showing and
  filling it in combat is allowed.

## Approaches

1. **Read `C_LootHistory` (picked).** `GetSortedInfoForDrop(encounterID, lootListKey).rollInfos`
   holds every player's `state` (`Enum.EncounterLootDropRollState`: need main/off spec, transmog,
   greed, no roll, pass), with name and class; `LOOT_HISTORY_UPDATE_DROP` fires on change. The one
   source with structured per-player choices.
2. **Parse `CHAT_MSG_LOOT` ("X has selected Need for: [item]").** Fallback only: locale-bound
   pattern matching, and chat text can be secret in instances.
3. **Do nothing new, open Blizzard's loot history window.** It shows the same data but is a
   separate window, not next to the roll buttons, which is the whole point.

## Design

- **Matching a roll window to its drop.** A roll window knows only its `rollID`; loot history is
  keyed by `(encounterID, lootListKey)`, with no ID in common. Match on the item: the name from
  `GetLootRollItemInfo(rollID)` against the name in the drop's `itemHyperlink`, among drops still
  undecided (no `winner`, not `allPassed`). When several active rolls share a name (two of the same
  item), pair them in order: roll IDs ascending with `lootListKey` ascending. No match: the strip
  stays hidden.
- **Tally (pure function).** `rollInfos` to
  `{ need = {...}, greed = {...}, pass = {...}, waiting = {...} }`; need covers main and off spec,
  greed covers greed and transmog. The player's own entry counts like anyone's.
- **Strip.** One frame per roll window, created on first use, anchored `LEFT` to the window's
  `RIGHT`. Three rows of icon + count. Shown while the window is shown and its drop is matched.
- **Hover.** `GameTooltip`, `ANCHOR_NONE`, its `TOPLEFT` on the strip's `TOPRIGHT`: one line per
  non-empty choice (icon, label, names), then "Waiting".
- **Events.** `START_LOOT_ROLL`, `LOOT_HISTORY_UPDATE_DROP`, `LOOT_HISTORY_UPDATE_ENCOUNTER`,
  `CANCEL_LOOT_ROLL`, `CANCEL_ALL_LOOT_ROLLS`, and the roll windows' `OnShow`/`OnHide`
  (`HookScript`), each leading to one "refresh every visible strip".

## Unknowns only the game answers

Logged from the first version (tags in the plan), checked in one dungeon run:

1. Does the server send other players' choices before the player has rolled? If not, the strip is
   empty until then and approach 2 becomes the question.
2. Does the name-based match hold, and when does the drop appear in loot history relative to
   `START_LOOT_ROLL`?
3. Are any `rollInfos` fields secret in an instance or in combat? A secret field means no tally:
   the strip hides rather than guess.

## Left to the builder

Pixel sizes and offsets of the strip, the exact tooltip wording, file split.
