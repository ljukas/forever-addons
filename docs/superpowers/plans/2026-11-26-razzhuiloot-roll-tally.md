# RazzhUILoot Roll Tally Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A strip to the right of each group roll window showing how many players chose Need, Greed and Pass, with the names on hover.

**Architecture:** A new RazzhUI module. `Tally.lua` holds the pure logic (count `rollInfos`, match roll windows to loot history drops). `Strip.lua` owns one plain frame per `GroupLootFrameN`, refreshed from loot and loot history events. `Dev/Probe.lua` logs what the client sends.

**Tech Stack:** Lua 5.1, the Forever client API (`C_LootHistory`, `GetLootRollItemInfo`, `GetActiveLootRollIDs`), `GameTooltip`, ForeverDev logging.

**Spec:** `docs/superpowers/specs/2026-11-26-razzhuiloot-roll-tally-design.md`

## Global Constraints

- Module of RazzhUI: `## Dependencies: RazzhUI`, `## Group: RazzhUI`, `## Title: |cffd6b380RazzhUI|r Loot`. No `## SavedVariables`, no globals.
- Everything we draw sits to the right of the roll window, inside its 100 px row; the hover list opens rightwards.
- Never write a field on, or replace a function of, a Blizzard frame. `HookScript` and our own tables keyed by frame only.
- Never compare, index into or do arithmetic on a secret value; check with `issecretvalue` and hide the strip.
- `ns.log`, never `print`. Work done only for a log line goes inside `if ns.dev.enabled then`.
- This is one PR: `feat(razzhuiloot): add a roll tally beside the roll window`.

## Review Focus

1. `C_LootHistory.GetSortedInfoForDrop` and `GetSortedDropsForEncounter` are `SecretArguments = "AllowedWhenUntainted"`: an encounter ID or loot key that is secret must not be passed from our (tainted) code. Expect the strip hidden, no error.
2. Two roll windows for the same item name: each must get its own drop, never both the same one.
3. A drop already decided (`winner` set or `allPassed`) with the same name as a new roll must not be matched.
4. `rollInfos` fields secret or the drop missing when `START_LOOT_ROLL` fires: strip hidden, filled on the next `LOOT_HISTORY_UPDATE_DROP`.
5. Taint: nothing we do may block the Need/Greed/Pass buttons in combat (`devlog.sh --errors` shows `ADDON_ACTION_BLOCKED`).

There is no automated test suite for addon code; each task's check is `scripts/lint.sh` plus the in-game checks below. Pure logic stays in `Tally.lua` so a reviewer can check it by reading.

## Step reviewers (Phase 5)

Core (`addon-reviewer`, `api-verifier`, correctness, spec) plus the **UI reviewer** and the **release reviewer** (new TOC, `.pkgmeta`, `Dev/`). No `savedvariables-guard`: nothing is stored.

## In-game checks

| # | Question | How to see it |
|---|---|---|
| 1 | Are other players' choices sent before the player rolls? | `devlog.sh --tag ROLLS`: a `drop` line with need/greed/pass above 0 while `self=NoRoll` (state 4) |
| 2 | Does the name match find the drop, and when does it appear? | `--tag ROLLS`: `start` line, then `match rollID=… key=…`; `nomatch` lines say how long it took |
| 3 | Are the IDs or `rollInfos` fields secret in an instance or in combat? | `--tag ROLLS`: `secret` lines name the field |
| 4 | Does the strip sit right of the window without touching its neighbours, with 2+ rolls up? | by eye |
| 5 | Does the hover list open to the right and show the names in class colours? | by eye |
| 6 | Do Need/Greed/Pass still work in combat? | `devlog.sh --errors` clean |
| 7 | How does the strip look beside EllesmereUI's skin of the roll window, and does it stay on screen where EllesmereUI places the window? | by eye |
| 8 | Do a random-suffix item ("… of the Monkey") and two identical items each get their own tally? | `--tag ROLLS`: `match` lines, no `nomatch` left standing |
| 9 | Is the tooltip's first line in the same font as the rest, and does a raid's list stay right of the window? | by eye |

**In game, 27 November 2026 (5-player dungeon, 12 rolls, all in combat):** checks 1, 2, 3 and 6 confirmed (`devlog.sh --errors` clean; no secret values; every roll matched in the frame of its `START_LOOT_ROLL`, suffix items included; choices seen with `self=4`). `lootHandle` turned out to equal `lootListKey`, so the match now goes by handle, with the name match as the fallback after a `/reload`. Two identical items at once did not come up. After that run the hover list was rebuilt at the user's request: a frame of our own with one row per player (icon, class-coloured name in a small font, roll number in yellow), needs first; it may be taller than the window's row, since it sits right of the strip. Checks 4, 5, 7 and 9 now apply to that list and are still to be looked at.

**In game, 29 November 2026 (5-player dungeons, 35 rolls, most in combat), from the devlog only:** `devlog.sh --errors` clean with a moved layout; every roll matched by loot handle (35 `match`, no `nomatch`); the Edit Mode place saved for the "Standard" layout was applied again in six later sessions. The Edit Mode mover (`EditMode.lua`, `RazzhUILootDB.rolls`) was added after the first run at the user's request. Nothing was looked at on screen in this run, so checks 4, 5, 7 and 9 and the mover's look are still open.

**Changed in review:** a pairing is kept until its roll window goes away (the tally stays through the roll animation, and same-name windows can't swap drops); drops the player has already answered are left out of matching; names per tooltip line are capped at 8 plus "+N"; the strip is 38 px wide, 6 px off the window, and is itself a `TooltipBackdropTemplate` frame.

---

### Task 1: Scaffold the module

**Files:**
- Create: `addons/RazzhUILoot/` via `scripts/new-addon.sh RazzhUILoot` (`RazzhUILoot.toc`, `Core.lua`, `CHANGELOG.md`), plus `addons/RazzhUILoot/.pkgmeta`

- [ ] **Step 1:** Run `scripts/new-addon.sh RazzhUILoot`.
- [ ] **Step 2:** TOC: title `|cffd6b380RazzhUI|r Loot`; notes "Shows beside each loot roll window how many of your group chose Need, Greed and Pass, and who, when you hover it."; `## IconTexture: Interface\Icons\INV_Misc_Dice_01`; `## X-Category: Loot`; remove the `## SavedVariables` line. File list: `Core.lua`, `Tally.lua`, `Strip.lua`, then `Dev/Probe.lua` between `#@do-not-package@` lines (added as the files arrive, so lint stays green per commit).
- [ ] **Step 3:** `Core.lua`: keep the dev shim; drop the `defaults`/DB lines; list the tag `ROLLS` (Strip.lua, Dev/Probe.lua) in the shim's comment; keep a `ns.log("LOADED")` on load.
- [ ] **Step 4:** `.pkgmeta` like `addons/ForeverProfessions/.pkgmeta` (`package-as`, `ignore: Dev`, manual changelog). `CHANGELOG.md`: under `## Unreleased`, "Shows beside each loot roll window how many players chose Need, Greed and Pass. Hover it to see who."
- [ ] **Step 5:** `scripts/lint.sh` clean; commit `feat(razzhuiloot): scaffold the module`.

### Task 2: Tally logic

**Files:**
- Create: `addons/RazzhUILoot/Tally.lua`

**Interfaces (produces):**
- `ns.Tally.Count(rollInfos) -> tally | nil` where `tally = { need = {info...}, greed = {...}, pass = {...}, waiting = {...} }`, each `info` the `EncounterLootDropRollInfo` itself. Need = `NeedMainSpec`, `NeedOffSpec`; greed = `Greed`, `Transmog`; pass = `Pass`; waiting = `NoRoll`. Returns nil if any entry's `state`, `playerName` or `playerClass` is secret.
- `ns.Tally.Match(rolls, drops) -> { [rollID] = drop }`. `rolls` is a list of `{ rollID = number, name = string }`; `drops` a list of `{ encounterID, lootListKey, itemHyperlink, decided = bool }`. A drop fits a roll when not `decided` and its hyperlink contains `"[" .. name .. "]"` (plain find). Rolls sharing a name, sorted by `rollID`, pair in order with the fitting drops sorted by `encounterID` then `lootListKey`; a roll beyond the number of drops gets none.

- [ ] **Step 1:** Implement both, no frame or API calls in the file except `issecretvalue` and `Enum.EncounterLootDropRollState`.
- [ ] **Step 2:** Add `Tally.lua` to the TOC; `scripts/lint.sh` clean; commit `feat(razzhuiloot): count roll choices and match rolls to drops`.

### Task 3: The strip

**Files:**
- Create: `addons/RazzhUILoot/Strip.lua`

**Interfaces (consumes):** `ns.Tally.Count`, `ns.Tally.Match`.

- [ ] **Step 1: Collect.** `CollectDrops()`: for each `C_LootHistory.GetAllEncounterInfos()` entry, skip it if `issecretvalue(encounterID)`, else `C_LootHistory.GetSortedDropsForEncounter(encounterID)`; build the `drops` list for `Match` (`decided = winner ~= nil or allPassed`), skipping a drop whose `lootListKey` or `itemHyperlink` is secret. `CollectRolls()`: for each of `GroupLootFrame1..4` that is shown with a `rollID`, the name from `GetLootRollItemInfo(rollID)` (second return).
- [ ] **Step 2: Frame.** One strip per roll frame, kept in a local table keyed by the roll frame, created on first use: parent = the roll frame, size 34 x 60, `SetPoint("LEFT", rollFrame, "RIGHT", 2, 0)`, three rows top to bottom (need, greed, pass), each a 16 px texture (`lootroll-icon-need`, `lootroll-icon-greed`, `lootroll-icon-pass`, `TextureKitConstants.IgnoreAtlasSize`) and a `GameFontHighlightSmall` count to its right; a zero count is drawn in `DISABLED_FONT_COLOR`. A tooltip-style backdrop behind them using `TooltipBackdropTemplate`.
- [ ] **Step 3: Refresh.** `Refresh()`: match, then per roll frame: no drop or `Count` nil → hide the strip; else set the counts, keep the tally on the strip, show it, and re-fill the tooltip if it is owned by the strip. `LogChanged` per roll ID on tag `ROLLS`: `tally rollID need greed pass waiting`.
- [ ] **Step 4: Hover.** `OnEnter`: `GameTooltip:SetOwner(strip, "ANCHOR_NONE")`, `SetPoint("TOPLEFT", strip, "TOPRIGHT", 2, 0)`; one line per non-empty choice: `|A:atlas:14:14|a` + `NEED`/`GREED`/`PASS` + ": " + names, each wrapped in `RAID_CLASS_COLORS[playerClass]` when that exists, comma-separated, unwrapped (a long list grows rightwards); then a "Waiting" line in gray if any. `OnLeave`: `GameTooltip_Hide`.
- [ ] **Step 5: Events.** A local event frame for `START_LOOT_ROLL`, `LOOT_HISTORY_UPDATE_DROP`, `LOOT_HISTORY_UPDATE_ENCOUNTER`, `CANCEL_LOOT_ROLL`, `CANCEL_ALL_LOOT_ROLLS` → `Refresh`; `HookScript("OnShow"/"OnHide")` on each `GroupLootFrameN` → `Refresh`. Several events in one frame collapse into one refresh on the next frame (`C_Timer.After(0, ...)` behind a pending flag).
- [ ] **Step 6:** Add to the TOC; `scripts/lint.sh` clean; commit `feat(razzhuiloot): show the tally beside the roll window`.

### Task 4: The probe

**Files:**
- Create: `addons/RazzhUILoot/Dev/Probe.lua` (TOC: between `#@do-not-package@` lines)

- [ ] **Step 1:** Starts with `if not ns.dev.enabled then return end`. Logs on tag `ROLLS`, each line with `GetTime()` to 3 decimals: `start rollID rollTime lootHandle name` on `START_LOOT_ROLL`; on `LOOT_HISTORY_UPDATE_DROP` a `drop` line with `encounterID`, `lootListKey`, the link, `self=<playerRollState>`, the four counts, `winner`/`allPassed`, and `ForeverDev.SecretNames` of the IDs and of the first roll info's fields (`secret …`); `cancel rollID`; `ForeverDev.Situation("player")` on the `start` line.
- [ ] **Step 2:** `scripts/lint.sh` clean; commit `chore(razzhuiloot): log what the client sends about rolls`.
