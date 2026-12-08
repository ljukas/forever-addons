# Plan: RazzhUICooldowns, profession cooldowns across characters

Spec: `docs/superpowers/specs/2026-12-07-razzhuicooldowns-design.md` (approved 7 Dec 2026). One step,
one PR, with an **in-game checkpoint after task 4**: the list is not built until the client has
shown that `C_Spell.GetSpellCooldown` sees a recipe's cooldown with the profession window closed.

There is no automated test suite for addon code. Pure logic sits in functions a reviewer checks by
reading (marked *pure* below); every task ends with `stylua addons` and a clean `scripts/lint.sh`,
then a commit (`git add <paths>`, `git branch --show-current` in the same command).

## Global constraints

- Module TOC: `## Interface: 16001`, `## Title: |cffd6b380RazzhUI|r Cooldowns`,
  `## Dependencies: RazzhUI`, `## Group: RazzhUI`, `## X-Category: Professions`,
  `## SavedVariables: RazzhUICooldownsDB`, `## X-License: MIT`, no `## Category`.
- Lua 5.1; `local ADDON_NAME, ns = ...`; the only global is `RazzhUICooldownsDB` plus mixins named
  in XML (prefixed `RazzhUICooldowns`), each listed in `.luacheckrc`.
- Never compare, calculate with or branch on a value before `issecretvalue` has cleared it.
- Only an **active read** changes a stored end (spec, "Reading a cooldown"). Nothing else does.
- Character key `Name-Surname` from `UnitName("player")`; nothing stored while the surname is
  missing or secret.
- Colours: `GREEN_FONT_COLOR` ready, `YELLOW_FONT_COLOR` under 86400 s, `RED_FONT_COLOR` otherwise.
- `ns.log`, never `print`. Dev-only work inside `if ns.dev.enabled then`.

## Files

| File | Holds |
| --- | --- |
| `RazzhUICooldowns.toc`, `.pkgmeta`, `CHANGELOG.md` | metadata; LibEditMode external at tag `"19"`, `Dev/` ignored |
| `Core.lua` | dev shim and tag list, `ns.L`, `ns.OnInitialize`, DB load |
| `Database.lua` | layout comment, `DB_VERSION = 1`, `ns.DB.Migrate` |
| `Data.lua` | the built-in entries, the merged entry list |
| `Reader.lua` | *pure* interpretation of one cooldown reading |
| `Tracker.lua` | events, reads, writing rows |
| `Rows.lua` | *pure* building, sorting and formatting of the rows to draw |
| `List.lua` | the frame, tooltip, right-click menu, ticker |
| `EditMode.lua` | LibEditMode box and per-layout place |
| `Options.lua`, `Options.xml` | options page: Edit Mode button, add box, added list, show hidden |
| `Dev/Probe.lua` | dev-only comparison of the two cooldown APIs |

TOC order: Libs, Core, Database, Data, Reader, Tracker, Rows, List, EditMode, Options.xml, Options,
then `Dev\Probe.lua` between `#@do-not-package@` lines.

## Tasks

### 1. Scaffold and database

`scripts/new-addon.sh RazzhUICooldowns`, then fill in the TOC, `.pkgmeta` (copy RazzhUIQuestXP's),
`.luacheckrc` entry, `Core.lua` (shim as RazzhUIQuestXP's, tags `LOADED DATA READ ROW SAVE EDITMODE
OPTIONS PROBE`) and `Database.lua`. `scripts/libs.sh` fetches LibEditMode.

- `ns.DB.Migrate(db)`: migration 1 ensures `characters`, `added`, `hidden`, `frame` are tables.
- `ns.CharacterKey()` → `"Name-Surname"` or nil (missing or secret name or surname).
- `ns.DB.Character()` → this character's `{ class = <classFile>, cooldowns = {} }`, created on
  first call, or nil without a key.

**SavedVariables gate:** dispatch `savedvariables-guard` after this task; settle its findings
before task 2.

### 2. Data

`Data.lua`:

- `ns.Data.BUILTIN`: array of `{ kind = "spell"|"item", id = number, group = string|nil }` with the
  spec's table (group `"Transmute"` for the twelve transmutes).
- `ns.Data.Key(kind, id)` → `"spell:17187"`; `ns.Data.RowKey(entry)` → `"group:Transmute"` for a
  grouped entry, else `Key`.
- `ns.Data.Entries()` → built-ins followed by `ns.db.added` keys parsed back into entries, skipping
  any already built in. `ns.Data.Add(kind, id)` → true, or false when built in or already added;
  `ns.Data.Remove(key)` also deletes that row key from every character.
- `ns.Data.Name(entry)` → group name, else `C_Spell.GetSpellName(id)` /
  `C_Item.GetItemNameByID(id)`, may be nil.
- On initialize, `DATA` logs each built-in ID with its resolved name or `unknown` (LogOnce per ID).

### 3. Reader (*pure*)

`Reader.lua`, no API calls except `issecretvalue`:

- `ns.Reader.MIN_DURATION = 600`.
- `ns.Reader.Spell(info, now, serverNow)` → `endsAt` or nil. Nil unless `info` is a table,
  `info.isActive` and `info.isEnabled` are true, `startTime` and `duration` are non-secret numbers
  and `duration >= MIN_DURATION`. `endsAt = serverNow + (startTime + duration - now)`, rounded; nil
  when that is not after `serverNow`.
- `ns.Reader.Item(startTime, duration, enable, now, serverNow)` → same contract; nil when any
  value is nil or secret or `duration <= 0`.

### 4. Tracker and probe → in-game checkpoint

`Tracker.lua`:

- `ns.Tracker.Read()`: for each entry, read (`C_Spell.GetSpellCooldown(id)` or
  `C_Container.GetItemCooldown(id)`), pass through the Reader with `GetTime()` and
  `GetServerTime()`. Per row key keep the latest `endsAt` of this pass. For each row key with one:
  write `cooldowns[rowKey] = { endsAt = ..., name = ns.Data.Name(entry) }` (no `name` for a group),
  clear `hidden[charKey .. "|" .. rowKey]` only when the row is new, log `ROW` when new and `READ`
  via `LogChanged` when the end moved by more than 2 s. Then `ns.Tracker.Changed()`.
- `ns.Tracker.OnChanged(func)` registers listeners; `Changed()` calls them.
- Events: `PLAYER_ENTERING_WORLD`, `SPELL_UPDATE_COOLDOWN`, `BAG_UPDATE_COOLDOWN`, coalesced with
  one pending `C_Timer.After(0, ...)`.
- A secret reading logs `READ <key> secret` through `LogOnce`.

`Dev/Probe.lua` (starts `if not ns.dev.enabled then return end`): on `TRADE_SKILL_SHOW` and 5 s
after login, out of combat, log `PROBE` for each built-in spell: `isActive`, whether start and
duration are secret, the Reader's `endsAt`, and `C_TradeSkillUI.GetRecipeCooldown(id)`'s first
return.

**Checkpoint.** `scripts/worktree.sh game`, client restart, log in on a character with a transmute
or Mooncloth on cooldown, `/rl`, then `scripts/devlog.sh --addon RazzhUICooldowns`. Continue only
when a `ROW` line shows the cooldown with the window never opened. If only the window-open `PROBE`
lines show a cooldown, stop and amend the spec (fallback in its in-game check 1).

### 5. Rows (*pure*)

`Rows.lua`:

- `ns.Rows.Build(db, serverNow)` → array of `{ charKey, rowKey, name, character, class, endsAt,
  remaining }` for every stored cooldown not in `db.hidden`, `remaining = max(0, endsAt -
  serverNow)`, sorted by `remaining`, then `name`, then `character`. `name` is the group name,
  else the stored `name`, else the key. `character` is the part of `charKey` before the first `-`.
- `ns.Rows.TimeText(remaining)` → `Ready` (`ns.L.READY`), `<1m`, `45m`, `14h 20m`, `2d 11h`.
- `ns.Rows.TimeColor(remaining)` → the three colour objects by the global-constraint rule.
- `ns.Rows.SAMPLE`: three fixed rows for Edit Mode (one per colour).

### 6. List

`List.lua`: `ns.List.holder`, a non-secure frame on `UIParent`, clamped to screen, default
`TOPLEFT` 200, -200 (`ns.List.DEFAULTS = { point, x, y }`). Row frames from a pool, each with three
font strings (`GameFontNormalSmall` name, `GameFontHighlightSmall` character in class colour via
`RAID_CLASS_COLORS[class]`, `GameFontHighlightSmall` time in `TimeColor`). Column widths are the
widest string per column; the holder sizes to its rows and hides with none.

- `ns.List.Refresh()`: rebuilds from `ns.Rows.Build(ns.db, GetServerTime())`; sets only changed
  text. Called from `ns.Tracker.OnChanged`, a 30 s `C_Timer.NewTicker`, and data changes.
- `ns.List.SetSample(on)`: Edit Mode open; with no real rows, draws `ns.Rows.SAMPLE`.
- `ns.List.SetLayout({ point, x, y })`.
- Row `OnEnter`: `GameTooltip` with name, character, and `Ready` or "Ready at <date time>"
  (`date("%a %d %b %H:%M", time() + remaining)`).
- Row right-click: `MenuUtil.CreateContextMenu` with "Hide for <character>" (sets `hidden`) and
  "Forget <character>" (removes `characters[charKey]`). Sample rows have no menu.

### 7. Edit Mode

`EditMode.lua`: RazzhUIQuestXP's `EditMode.lua` with the store `ns.db.frame`, fields `point, x, y`
only, no settings slider, box name `ns.L.TITLE` ("Profession Cooldowns"), `enter`/`exit` calling
`ns.List.SetSample`. The selection label stays visible.

### 8. Options

`Options.xml` + `Options.lua`, under `RazzhUI.RegisterOptions(ADDON_NAME)`:

1. Edit Mode button (RazzhUIQuestXP's `OpenEditMode`).
2. Section "Add a cooldown": one custom element (`RazzhUICooldownsAddTemplate`) with a Spell/Item
   dropdown (`WowStyle1DropdownTemplate`), a numeric `InputBoxTemplate`, and an Add button
   (`UIPanelButtonTemplate`). Add refuses an ID whose name doesn't resolve, showing
   `ns.L.UNKNOWN_ID` in red beside it; on success calls `ns.Data.Add`, `ns.Tracker.Read`, and
   refreshes the list below.
3. The added IDs: a scroll list (`RazzhUICooldownsAddedListTemplate`, rows with name, ID and a
   Remove button) built as ForeverBags' ignored-items list (`addons/ForeverBags/Options.lua`).
4. Button "Show hidden cooldowns": `wipe(ns.db.hidden)`, `ns.List.Refresh()`.

Every template and widget method is checked in `.cache/wow-ui-source` before use.

### 9. CHANGELOG

`## Unreleased`: one players' line describing the list, its colours and the add box.

## Step reviewers

Core four (`addon-reviewer`, `api-verifier`, correctness, spec), plus `savedvariables-guard` (new
SavedVariables), a UI reviewer (frames, XML, menu, options) and a release reviewer (new TOC,
`.pkgmeta`, `Dev/` kept out of the zip).

## Review Focus

- A reading that isn't active (inactive, on hold, secret, under 10 minutes, nil at login) must
  leave the stored end alone, on every path through `Tracker.Read`.
- A secret `startTime` or `duration` is never compared or added; `isActive`/`isEnabled` are the
  only fields read before `issecretvalue`.
- A character with no surname yet stores nothing, and other characters' rows still draw.
- Removing an added ID, hiding a row and forgetting a character each leave the DB with no dangling
  keys and refresh the list at once.
- The list is touched in combat (ticker, events): it must hold no secure frames or protected calls.

## In-game checks

| Check | Shows it |
| --- | --- |
| Spell API sees a recipe cooldown, window closed | `ROW`/`READ` line after login; `PROBE` lines agree with `GetRecipeCooldown` |
| Built-in IDs resolve to the expected names | `DATA` lines |
| Transmutes share one cooldown | `PROBE`: every known transmute active with the same end |
| Readable out of combat, secret (not wrong) in combat | `READ ... secret` only in combat; no end changes |
| End survives a client restart | `READ` end unchanged (within 2 s) after restarting the client |
| Salt Shaker read from bags | `ROW item:15846` after using it |
| Counts down on a second character | by eye; same "Ready at" in both tooltips |
| Look, colours, drag and remembered place, row menu, options list | by eye; `SAVE`, `EDITMODE`, `OPTIONS` lines |
