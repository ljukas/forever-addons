# forever-addons

Monorepo of self-made addons for **World of Warcraft: Forever** (Vanilla-era content on the
modern client). Claude writes most of the code; the user tests in game.

**Process lives in `docs/{feature,refactor,bugfix}-workflow.md`**, runnable as `/feature-workflow <idea>`,
`/refactor-workflow <target>` and `/bugfix-workflow <symptom>` (thin skills in `.claude/skills/` that
load the doc). Every one starts in a fresh worktree from `origin/main` (see "Worktrees" below).

## The Forever client

- Interface **16001** (client 1.60.x). TOCs use `## Interface: 16001`; `scripts/lint.sh` fails if
  a TOC doesn't include the current client's interface.
- Game type `forever`, alias `camelot`, in the `mainline` family. Blizzard's own code puts
  Forever-specific variants in `Camelot/` subfolders. Optional per-flavor TOC suffix: `_Camelot.toc`.
- It runs the **modern (Midnight 12.x) addon API**, not the Classic Era API. That includes
  Midnight's combat restrictions: many unit/combat APIs return *secret values* that tainted
  (addon) code can pass along but not compare, do arithmetic on or branch on. Use
  `issecretvalue(v)` when unsure. The API docs flag these with `SecretReturns = true` /
  `SecretArguments = ...`.
- Do not assume a Retail or Classic API exists or behaves the same way. Verify it in
  `.cache/wow-ui-source` (below).

**Forever is live** (launched 4 November 2026). The source tells you what an API *is*; only the
game tells you what it *returns*. Verify behaviour through the feedback loop below, and say
plainly what hasn't been run in game yet.

Confirmed in game (5 November 2026), where the docs alone would mislead:

- `UNIT_COMBAT`'s `amount` is always secret, in and out of combat. Unit, event, flags and
  school are readable. `HEAL` events report school 1 whatever the spell's school.
- Player and target health and power are secret (`ContextuallySecret`) even out of combat.
- `C_UnitAuras.GetUnitAuraBySpellID` / `GetAuraDataBySpellName` can't read auras on hostile
  targets, but can read the player's own HoT on themselves out of combat.

Confirmed in game (9 November 2026):

- `UnitXP` / `UnitXPMax("player")` and `GetQuestLogRewardXP` are not secret, in or out of
  combat.
- `GetQuestLogRewardXP` (and so the quest log) leaves out XP buffs: Well-Rested (spell 429959,
  +1% per stack, up to 3, no `points`) made a 650 XP quest pay 669.

Confirmed in game (12 November 2026), in two 5-player dungeons, in combat:

- `CHAT_MSG_COMBAT_XP_GAIN`'s `text` is readable ("Skeleton dies, you gain 9 experience. (+3
  group bonus)"). Its first number is the total that lands on the XP bar, group bonus included.
  The message arrives before the `PLAYER_XP_UPDATE` for the same kill.
- A level-up arrives as one `PLAYER_XP_UPDATE` with XP and max both changed (23197/23200 to
  6/25200 for a 9 XP kill).
- `CHAT_MSG_SYSTEM`'s `text` is secret there, as its `SecretInChatMessagingLockdown` flag says.
- Global strings (`COMBATLOG_XPGAIN_*` and the like) are in no file under `.cache/`; read them
  from `_G` in game.

Confirmed in game (16 November 2026), rested, solo in the open world, in combat:

- Kill messages carry no rested bracket (`COMBATLOG_XPGAIN_EXHAUSTION*` exist but aren't sent):
  a rested kill reads "Deepmoss Creeper dies, you gain 252 experience." and that number includes
  the bonus.
- `GetXPExhaustion()` and `GetRestState()` (1, "Rested", factor 2) are not secret. The pool
  drops by the kill's whole gain (7246 to 6994 for 252), and not at all for gains without a kill
  message.
Confirmed in game (22 November 2026), after the Forever 1.60.1 hotfix against layer-swap addons:

- `GetNormalizedRealmName()` and `GetRealmName()` return `""`, and `GetRealmID()` returns `0`, for
  good. Never key data by realm. Key a character as `Name-Surname`: `UnitName("player")`'s second
  value is the Forever surname (not secret), and Blizzard keeps the pair unique.
- The player's own GUID (`Player-6942-…`) is still readable. Midnight 12.1.7 obfuscates the realm,
  server and spawn IDs in creature, vehicle, pet and game object GUIDs, and the hotfix brings that
  to Forever.

Confirmed in game (22 November 2026), druid in Cat Form, solo in the open world:

- `GetComboPoints("player", "target")` is not secret, in or out of combat, despite its
  `SecretWhenUnitPowerRestricted` flag. Points sit on the target, as in Vanilla.

Confirmed in game (27 November 2026), druid casting Regrowth in combat:

- `UNIT_SPELLCAST_START` can fire a second time for a cast under way with a `nil` `castGUID`,
  though the docs say `Nilable = false`. Never use a `castGUID` as "a cast is active" without
  checking it for `nil`.

Confirmed in game (6 December 2026), paladin at level 20, out of combat:

- `C_Spell.GetSpellDescription` numbers already include the player's spell power, with the client's
  full coefficient even for spells learned below level 20: Holy Light rank 3 (data: 150-177) read
  "171 to 198" at 30 bonus healing and "179 to 206" at 41 (0.714 per point). Not every number does:
  Seal of Fury's proc stayed at 9.

## Looking up the API (do this before using any API you haven't verified)

`scripts/setup.sh` fetches reference material into `.cache/` (gitignored; lint runs it if missing):

| Path | What | Use for |
| --- | --- | --- |
| `.cache/wow-ui-source/Interface/AddOns/Blizzard_APIDocumentationGenerated/` | Blizzard's generated API docs **for this exact Forever build** | `C_*` functions, events, enums, widget methods, secret flags |
| `.cache/wow-ui-source/Interface/AddOns/Blizzard_*/` | Blizzard's Forever UI source (Lua + XML) | FrameXML globals, mixins, templates, how Blizzard does it |
| `.cache/wow-api/Annotations/Core/` | Ketho's LuaLS annotations (Retail-based) | Types for LuaLS; may lack or differ for Forever-only APIs |
| `types/forever.lua` | Our own `---@meta` annotations | Add Forever-only APIs here once verified, to silence LuaLS |

Handy searches:

```sh
D=.cache/wow-ui-source/Interface/AddOns/Blizzard_APIDocumentationGenerated
grep -rl 'Namespace = "C_Timer"' $D                # find a namespace's doc file
grep -rn -A15 'Name = "After",' $D/UITimerDocumentation.lua   # function signature
grep -rn -B2 -A12 'LiteralName = "PLAYER_LOGIN"' $D     # event payload
grep -rn 'function EventUtil\.' .cache/wow-ui-source/Interface/AddOns/Blizzard_SharedXML/
```

## Layout

- `addons/<Name>/` – one addon per folder; the folder name must equal the TOC name (`<Name>.toc`).
  PascalCase names. Every released addon except the core (`addons/RazzhUI`) is a module of it (see
  below). Neither the core nor a module has a `## Category` line (a module is nested under the core
  in the AddOns list by its `## Group`); the genre stays in `## X-Category`.
- `addons/RazzhUI/` – the core of the suite the released addons belong to (ADR 0004, roadmap in
  `docs/superpowers/roadmaps/2026-11-17-forever-enhanced-suite.md`): the Esc-menu button, a minimap
  button and the "RazzhUI" category in Options > AddOns, where modules are switched on and off (a
  real addon disable plus a reload) and each loaded module has its options page. It has no
  `## Category` line, so it is a top-level entry in the AddOns list. Its SavedVariables table,
  `RazzhUIDB`, holds the core's own settings only (the minimap button's place and whether it is
  shown); a module's data stays in the module's table.
- A **module** is an addon whose TOC has `## Dependencies: RazzhUI`, `## Group: RazzhUI` and
  `## Title: |cffd6b380RazzhUI|r <Short name>`. Lint checks the three together, and
  `scripts/new-addon.sh` scaffolds them. The core finds its modules by that dependency and keeps
  no list of them. Every released addon is one; lint fails an addon under `addons/` that is neither
  the core, ForeverDev nor a module.
- `addons/ForeverDev/` – dev-only helper addon, **never released** (see the feedback loop below).
- `template/Addon/` – scaffold used by `scripts/new-addon.sh` (`__ADDON__` is replaced).
- `scripts/` – all tooling, see below. `scripts/lib.sh` holds shared helpers and `WOW_DIR`.
- `types/` – extra LuaLS annotations.

## Commands

```sh
scripts/new-addon.sh MyAddon        # scaffold addons/MyAddon from the template and link it into the game
scripts/lint.sh                     # StyLua check + LuaLS diagnostics + TOC checks. Run after every change.
stylua addons template types        # auto-format
scripts/link.sh [Name...]           # (re)link the main checkout's addons into _forever_/Interface/AddOns (worktrees: worktree.sh game)
scripts/devlog.sh [--errors] [--all] [--addon NAME,...] [--all-addons] [--tag TAG]  # print what ForeverDev captured in game (errors, taint, logs); a worktree sees only the addons it holds
scripts/observed.sh [Addon] [filter] # print the evidence addons keep through ForeverDev (e.g. ForeverProfessions' gathers)
scripts/package.sh MyAddon [v1.0.0] # build the release zip locally into .release/MyAddon/
scripts/check-pr-title.sh "<title>" # check a PR title is a Conventional Commit (CI runs it on every PR)
scripts/setup.sh                    # refresh .cache/ (run after a game patch) and fetch libraries
scripts/libs.sh                     # fetch the libraries addons declare as .pkgmeta externals into addons/<Name>/Libs/
scripts/worktree.sh <command>       # setup, game [Addon...], restore, reset or status: share .cache/ with a worktree, move its addons' game links to it and back
```

`WOW_DIR` defaults to `/Applications/World of Warcraft/_forever_` (macOS) or
`/c/Program Files (x86)/World of Warcraft/_forever_` (Windows). Override it in `.env.local`. On
Windows the scripts run in Git Bash, where `ln -s` silently copies: link with `link_path` from
`scripts/lib.sh` (an NTFS junction; folders only), never `ln -s`.

## Feedback loop with the game

This is the normal way to check a change. Addons are linked into the game, so there is no copy
or build step:

1. Claude edits the code and runs `scripts/lint.sh` until it's clean.
2. The user types `/rl` (or uses the ForeverDev keybind or addon compartment entry) in game.
   `/reload` picks up Lua/XML/TOC edits and new files listed in the TOC. A **brand-new
   addon folder** may need a full client restart before it shows in the AddOns list.
3. Claude runs `scripts/devlog.sh` to read the Lua errors, `ADDON_ACTION_BLOCKED/FORBIDDEN`
   (taint) events and `ns.log(...)` lines from that session, and `scripts/observed.sh` for
   the evidence kept across sessions.

SavedVariables (and so the devlog) are only written on `/reload`, logout or exit. To see
the result of a test, ask the user to `/rl` *after* doing it. Instrument code with
`ns.log(...)` rather than `print` when Claude needs to see the output.

## Logging, probing and evidence

All of it goes through ForeverDev's API (`addons/ForeverDev/ForeverDev.lua`), so released
addons carry no dev code beyond the shim at the top of their `Core.lua` (from the template):
`ns.dev` is ForeverDev's logger for the addon, or an inert stand-in (`ns.Inert`) whose calls
do nothing and return nil when ForeverDev isn't loaded (`ns.dev.enabled` is false).

- `ns.log(TAG, ...)` logs a line. `TAG` is one upper-case word (`TICK`, `GATHER`, `PROBE`) that
  `devlog.sh --tag` filters on. Each addon lists its tags, by file, in the shim's comment.
- `ns.dev:LogOnce(key, TAG, ...)` logs once per session and key, and
  `ns.dev:LogChanged(key, value, TAG, ...)` only when `value` differs from the last one. Use
  them instead of hand-rolled "already logged" flags.
- **Evidence** (what the addon saw in game, kept across sessions) goes in
  `ns.dev:Observed(defaults, category, key, ...)`, a table in `ForeverDevDB.observed[addon]`,
  with `ForeverDev.Count`, `Extend` and `Sample`. Each addon keeps it in a `Knowledge.lua` that
  documents the layout and starts with
  `if not ns.dev.enabled then ns.Knowledge = ns.Inert() return end`, so for players every
  `ns.Knowledge` function does nothing. `/fdev forget <Addon>` drops the evidence once the
  data it checked has been corrected.
- **Probes** that only log go in `addons/<Name>/Dev/`, listed in the TOC between
  `#@do-not-package@` lines and ignored in `.pkgmeta`, so releases leave them out. They start
  with `if not ns.dev.enabled then return end`. Probes that hold for every addon (restriction
  states, which unit values are secret) belong in `addons/ForeverDev/Probes.lua`.
- Code that always runs may call `ns.log` and any `ns.dev` method, but must not use their
  results, and work done only to feed a log line goes inside `if ns.dev.enabled then`.
  `Observed` and the `ForeverDev.*` helpers (`Situation`, `SecretNames`, `Describe`, `Count`,
  ...) are only for code that runs with ForeverDev: `Dev/` files and enabled `Knowledge.lua`.

## Worktrees

Several Claude sessions work in this repo at once, so all work happens in a worktree, never in
the main checkout: `EnterWorktree` (creates `.claude/worktrees/<name>` from `origin/main`), rename
the branch to `<type>/<slug>`, then `scripts/worktree.sh setup` to link `.cache/` and `.env.local`
from the main checkout. Each of the game's AddOns links points at one checkout, the main one by
default. `scripts/worktree.sh game` points the links of the addons this branch changed (or the
ones named) at the current worktree for in-game testing, and refuses an addon another worktree
holds; worktrees on different addons are live in game side by side. `scripts/worktree.sh restore`
hands this worktree's links back; run it before removing the worktree. `scripts/worktree.sh reset`
(any checkout) points every link back at main. In a worktree, `scripts/devlog.sh` shows only the
addons it holds (plus errors that name no addon), and ForeverDev caps its log per addon, so one
addon's lines never push out another's. ForeverDev itself is shared: whichever checkout holds it
logs for every addon, so claim it only on a branch that changes it, and hand it back soon. RazzhUI
is shared the same way: the checkout that holds its link serves every module, so a branch that
changes only a module leaves the core where it is. `scripts/worktree.sh game` prints a note when
the core comes from another worktree or has no link, and `scripts/devlog.sh` in a worktree also
shows the core's lines.

## Code conventions

- WoW runs **Lua 5.1**: no `goto`, no `//` or bitwise operators (use `bit.band` etc.), no
  integer type. WoW adds `strsplit`, `strtrim`, `wipe`, `tinsert`, `CopyTable`, `Mixin`, etc.
- Each file starts with `local ADDON_NAME, ns = ...` and shares state through `ns` (ForeverDev,
  which exposes its API as the `ForeverDev` global instead, takes only `ADDON_NAME`). Create no
  globals except SavedVariables and names the client requires (`SLASH_*`, `BINDING_*`,
  TOC-referenced functions). Prefix all of those with the addon name.
- Prefer modern client facilities over libraries: `EventUtil.ContinueOnAddOnLoaded`,
  `EventRegistry`, `CreateFrame` with mixins, `C_Timer`, `Settings` (options panels),
  `MenuUtil` (context menus). The repo uses no Ace3 or libs by default. If one is needed, add
  it per addon via `.pkgmeta` externals: a git `url` and a pinned `tag`, at a path under `Libs/`.
  `scripts/libs.sh` fetches it there for the game and lint (gitignored, never edited or committed;
  StyLua, LuaLS, luacheck and the TOC checks skip `Libs/`), and the packager bundles it.
- Guard protected actions with `InCombatLockdown()`, and never touch secure frames in combat.
- A module's options page comes from the core: `RazzhUI.RegisterOptions(ADDON_NAME)` returns a
  subcategory of the "RazzhUI" category (`category, layout`) to fill with the usual `Settings`
  calls, without `Settings.RegisterAddOnCategory`; `RazzhUI.OpenOptions(ADDON_NAME)` opens it. The
  core's API only grows: a change that breaks it updates every module in the same PR. Nothing
  about one module goes into the core.
- Every new Lua/XML file must be listed in the TOC (or included from XML). Lint checks this.
- StyLua formats with tabs and a 120-column limit. `.editorconfig` covers the rest.
- CodeRabbit runs luacheck on every PR (`.luacheckrc`): unused variables and arguments,
  shadowing, and globals assigned by accident. A new intentional global (SavedVariables, a mixin
  named in XML, `SLASH_*`, `BINDING_*`) goes in that addon's `globals` list there. Check locally
  with `luacheck addons template` (`brew install luacheck`).

## Commits and pull requests

Commits follow [Conventional Commits](https://www.conventionalcommits.org/):
`type(scope)!: description`.

- **Types:** `feat` (new behaviour players notice), `fix`, `perf`, `refactor`, `docs`, `style`,
  `test`, `build`, `ci`, `chore`, `revert`.
- **Scopes:** the addon folder name in lowercase (`foreverprofessions`, `foreverminimap`, `foreverdev`),
  or `ci`, `scripts`, `template`, `types`, `deps`. Separate several with commas. Leave the
  scope out for repo-wide changes.
- **Description:** imperative, lowercase start, no trailing period. Keep the whole title within
  72 characters.
- **Breaking changes:** add `!` after the scope, or a `BREAKING CHANGE:` footer, when a change
  breaks players' SavedVariables, settings or slash commands.

Every change goes through a pull request. Work on a branch, never on `main`; the branch's
commits are conventional too.

- PRs are **squash-merged**, so `main` gets one commit per PR. Its title is the PR title plus
  ` (#N)`, and its body lists the branch's commit messages. Merge commits and rebase merges
  are disabled, and merged branches are deleted.
- So the **PR title must be a Conventional Commit**. `.github/workflows/pr-title.yml` checks
  it with `scripts/check-pr-title.sh`. The PR description follows
  `.github/pull_request_template.md` (Summary, Testing).
- A `feat` or `fix` to an addon also adds a line under `## Unreleased` in that addon's
  `CHANGELOG.md`. The changelog is written for players, not copied from commits.

## Releasing an addon

Until the suite is packaged as one download (roadmap step 3), don't tag a module: its zip would need
RazzhUI, which has no release of its own, and the client refuses to load an addon whose dependency
is missing.

1. On a branch, rename `## Unreleased` to `## vX.Y.Z` in `addons/<Name>/CHANGELOG.md` (the
   release notes are taken from that section). Open a PR titled
   `chore(<name>): release vX.Y.Z` and squash-merge it.
2. Tag the merged commit and push the tag:
   `git switch main && git pull && git tag <Name>-vX.Y.Z && git push origin <Name>-vX.Y.Z`.
   A `-betaN` / `-alphaN` suffix makes a pre-release.
3. `.github/workflows/release.yml` builds the zip with the BigWigs packager (`scripts/package.sh`)
   and attaches it to a GitHub release. CurseForge and Wago uploads also run once the TOC has
   `## X-Curse-Project-ID:` / `## X-Wago-ID:` and the repo has the `CF_API_KEY` /
   `WAGO_API_TOKEN` secrets.

Everything is MIT-licensed (`LICENSE`, and `## X-License: MIT` in each TOC). `package.sh` copies
`LICENSE` into every zip. Blizzard's add-on policy requires addons to be free and their code
readable: never obfuscate or minify.

The packager replaces `@project-version@` and strips `#@do-not-package@ … #@end-do-not-package@`
blocks. The template uses such a block to keep the dev-only `OptionalDeps: ForeverDev` out of
releases.
