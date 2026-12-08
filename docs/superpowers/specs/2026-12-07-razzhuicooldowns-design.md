# RazzhUICooldowns: profession cooldowns across characters

Date: 2026-12-07 · Status: approved · Addon: RazzhUICooldowns (new module)

## Intent

The user has profession cooldowns spread over several characters: the druid's Salt Shaker, an
alchemist's Arcanite transmute, a tailor's Mooncloth. Today the only way to know whether one is
ready is to log in on that character. They want one small list, on screen all the time and on every
character, that shows each cooldown, whose it is and how long is left, so they know when a relog is
worth it.

## Goals

1. **One list for every character.** Each row is one cooldown on one character: its name, the
   character and the time left. Soonest first; ready rows on top.

   ```
   Transmute     Razzh     Ready      (green)
   Salt Shaker   Mooboi    14h 20m    (yellow)
   Mooncloth     Clothie   2d 11h     (red)
   ```

2. **Colour by time left** (the user's rule). Ready is green (`GREEN_FONT_COLOR`), less than one
   day is yellow (`YELLOW_FONT_COLOR`), one day or more is red (`RED_FONT_COLOR`). The colour is on
   the time; the cooldown's name is `NORMAL_FONT_COLOR` and the character's name its class colour.
   *(Which parts are coloured is my call.)*
3. **Always on screen, placed in Edit Mode** (the user's choice). The list is an Edit Mode box
   through LibEditMode, as RazzhUIQuestXP's line is: drag to place it, position kept per Edit Mode
   layout. With no row to show it draws nothing; while Edit Mode is open it shows the real rows, or
   three sample rows when there are none.
4. **A fixed list of cooldowns, built in** (the user's choice, approach A below), checked without
   the profession window.
5. **Add your own by ID, in game** (the user asked for this). The options page has a Spell/Item
   choice, an ID box and an Add button, and lists what was added with a Remove button each. *(An
   options page, not a slash command, is my call: tuning lives in options in this repo.)*
6. **Counts down from any character.** A cooldown read on one character is stored as the server
   time it ends, so every other character shows it running down and turning ready without that
   character logging in again.

## Non-goals

- No alerts, sounds or chat messages when a cooldown is ready.
- No auto-detection of cooldowns the list doesn't name (approach B/C below; the user chose A).
- No cooldowns other than the ones listed or added: no class spells, trinkets or instance locks by
  default. (A user may add any spell or item ID; it will be tracked the same way.)
- No tracking of materials, and no button that crafts or uses anything. The list is display only,
  so it holds no secure frames and is safe to show, hide and resize in combat.

## Anti-goals

- **Never show a wrong "Ready".** A value the client won't give (secret, or not loaded yet) leaves
  the stored end time untouched; it never becomes "no cooldown".
- **Never lose the other characters' rows** because the current character couldn't read its own.

## Constraints

- A character's cooldowns can only be read while logged in on it. Each character must log in once
  after the addon is installed before it has rows.
- `C_Spell.GetSpellCooldown` is flagged `SecretWhenCooldownsRestricted`: its `startTime` and
  `duration` can be secret (expected in combat). `isActive` and `isEnabled` are `NeverSecret`.
  `C_Container.GetItemCooldown(itemID)` carries no secret flag. None of this has been run in game.
- Cooldown start times are on the session clock (`GetTime()`), which restarts with the client. They
  are converted on the spot: `endsAt = GetServerTime() + (startTime + duration - GetTime())`.
- Realm names are blank on Forever; a character is keyed `Name-Surname` (CLAUDE.md, 22 Nov).
- Module rules (CLAUDE.md): `## Dependencies: RazzhUI`, `## Group: RazzhUI`, title
  `|cffd6b380RazzhUI|r Cooldowns`, options through `RazzhUI.RegisterOptions`, scaffolded with
  `scripts/new-addon.sh`. LibEditMode comes in through `.pkgmeta` externals at tag 19, as in
  RazzhUIQuestXP.

## Approaches

**A. A fixed list in the addon, plus IDs the user adds (chosen).** A data table names each cooldown
by spell or item ID; the addon asks the client about each one directly. Works at login with no
window to open, and shared cooldowns (all transmutes) are one named group. It tracks only what is
listed, which the manual-add box covers. The user picked this.

**B. Auto-detect from the profession window.** Scan every known recipe with
`C_TradeSkillUI.GetRecipeCooldown` when the window opens. Nothing to maintain, but each character
must open each profession first, it cannot see items (Salt Shaker), and it cannot tell that eleven
transmutes are one cooldown.

**C. B for recipes plus a short fixed list for items.** My first recommendation; covers both kinds
but keeps B's "open the window once" step and the grouping problem.

## Design

### The built-in list (`Data.lua`)

Each entry: `kind` (`"spell"` or `"item"`), `id`, and optionally `group` (entries sharing a group
share one cooldown and make one row, named by the group).

| Row name | Kind | IDs |
| --- | --- | --- |
| Transmute (group) | spell | 17187 Arcanite, 11479 Iron to Gold, 11480 Mithril to Truesilver, 17559 Air to Fire, 17560 Fire to Earth, 17561 Earth to Water, 17562 Water to Air, 17563 Undeath to Water, 17564 Water to Undeath, 17565 Life to Earth, 17566 Earth to Life, 25146 Elemental Fire |
| Mooncloth | spell | 18560 |
| Salt Shaker | item | 15846 |

These IDs are from Vanilla and from memory. Every one is an in-game check: the addon logs each
ID's name as the client resolves it (`C_Spell.GetSpellName`, `C_Item.GetItemNameByID`), and an ID
the client doesn't know is logged and skipped. An ungrouped row is named by the client's own name
for the spell or item, so it is translated; the group name "Transmute" is ours.

A user-added ID is an ungrouped entry of its kind. Adding an ID the built-in list already has does
nothing.

### Reading a cooldown (`Reader.lua`, pure apart from the API calls)

For every entry, at login (`PLAYER_ENTERING_WORLD`), on `SPELL_UPDATE_COOLDOWN` and
`BAG_UPDATE_COOLDOWN` (coalesced to one read per frame), and when the list of added IDs changes:

- **Spell:** `info = C_Spell.GetSpellCooldown(id)`. It is an **active read** when `info` exists,
  `info.isActive` and `info.isEnabled` are true, and `startTime` and `duration` are not secret.
- **Item:** `C_Container.GetItemCooldown(id)` gives `startTime, duration, enable`; an active read
  when it returns values, none secret, and `duration > 0`.
- An active read shorter than **10 minutes** in total is not a reading at all, which keeps the
  global cooldown and crafting time out. *(My call; every cooldown this is for runs a day or
  more.)*
- For a group, the latest end among its members' active reads is the group's end.

**Only an active read ever changes what is stored** *(my call, after the builder check)*. It sets
the row's end to the converted time. Everything else (no info, inactive, on hold, secret, too
short, data not loaded yet at login) is "no reading" and leaves the stored end alone; the row turns
Ready only when `GetServerTime()` passes its end. The client cannot tell "no cooldown" from "not
loaded yet", and Vanilla's profession cooldowns don't reset early, so an "over" read is never
trusted. This is what makes a wrong Ready impossible.

**When a character gets a row** *(my call)*: at its first active read of that cooldown, and not
before. So there is no "unknown" row: every row has a real end time. The cost is that a cooldown
that is ready when the addon is installed, or has never been used, has no row until it is used
once. Holding the Salt Shaker or knowing a recipe does not make a row.

**Once a row exists it stays**, counting down and then Ready, until the user removes it (below).

### What is stored (`Database.lua`)

`RazzhUICooldownsDB`, account-wide, `DB_VERSION = 1`:

```lua
{
  version = 1,
  characters = {
    ["Name-Surname"] = {
      class = "DRUID",                      -- class file name, for the name's colour
      cooldowns = {
        ["group:Transmute"] = { endsAt = 1796700000 },   -- server time; in the past = ready
        ["spell:18560"]     = { endsAt = 1796500000 },
        ["item:15846"]      = { endsAt = 1796650000, name = "Salt Shaker" },
      },
    },
  },
  added  = { ["spell:12345"] = true, ["item:6789"] = true },   -- the user's own IDs
  hidden = { ["Name-Surname|item:15846"] = true },             -- rows the user removed
  frame  = { [layoutKey] = { point, x, y } },                  -- per Edit Mode layout, as RazzhUIQuestXP's `text`
}
```

`name` is the client's name for an ungrouped spell or item, saved so another character can draw the
row before the client has loaded that name. While the surname is unknown or secret, nothing is
stored for the current character.

### The list (`List.lua`, `EditMode.lua`)

- A plain (non-secure) frame holding one row per cooldown: three left-aligned font strings in
  columns (`GameFontNormalSmall` for the name, `GameFontHighlightSmall` for the rest), no
  background or border, so it reads as part of the HUD like the Quest XP line. The frame sizes
  itself to its rows.
- Sorting: by `endsAt` ascending (ready rows first), then cooldown name, then character.
- Time text: `Ready`, else the two largest units (`2d 11h`, `14h 20m`, `45m`, `<1m`). Refreshed by
  one `C_Timer` ticker every 30 seconds and on every read; only changed strings are set.
- The current character's rows are listed like everyone else's.
- **Hover** a row: a `GameTooltip` with the cooldown's name, the character, and "Ready at" as a
  local date and time; for a group, nothing more (we don't know which member was used).
- **Right-click** a row: a `MenuUtil` context menu with "Hide this cooldown for <character>" and
  "Forget <character>" (drops all of that character's rows). Hidden rows come back with a "Show
  hidden cooldowns" button on the options page; a forgotten character returns when it next logs in
  with something to show.
- Edit Mode: LibEditMode `AddFrame` with the per-layout store, copied from RazzhUIQuestXP's
  `EditMode.lua` minus the font-size slider. Default place: `TOPLEFT` of the screen, 200 px in and
  200 px down, clear of the unit frames.

### Options page (`Options.lua`)

Under RazzhUI via `RazzhUI.RegisterOptions(ADDON_NAME)`:

1. A button that opens Edit Mode (as the other Edit Mode modules have).
2. **Add a cooldown:** Spell/Item dropdown, a numeric edit box, Add. An ID the client can't resolve
   to a name is refused with a line saying so. Below it, the added IDs with name and a Remove
   button each, built like ForeverBags' ignored-items list. Removing an ID drops its rows on every
   character.
3. **Show hidden cooldowns:** clears `hidden`.

### Dev instrumentation

Tags, listed in the Core.lua shim: `LOADED` (Core), `DATA` (each ID's resolved name, or unknown),
`READ` (a read whose result changed: key, active, end, or "secret"), `ROW` (a row created or made
ready), `SAVE`/`EDITMODE` (EditMode), `OPTIONS`. A `Dev/Probe.lua`, kept out of releases, logs once
per session, out of combat: `C_Spell.GetSpellCooldown` against `C_TradeSkillUI.GetRecipeCooldown` for
each known transmute, to confirm the spell API sees recipe cooldowns.

## In-game checks (nothing here has run in the client)

1. `C_Spell.GetSpellCooldown(<recipe spell>)` reports a profession recipe's cooldown with the
   profession window closed. **The design rests on this.** If it fails, the fallback is reading
   `C_TradeSkillUI.GetRecipeCooldown` while the window is open (approach B's limit) and the spec is
   amended before the list is built. The probe ships first for that reason.
2. The built-in IDs resolve to the expected names on Forever, and transmutes do share one cooldown.
3. Cooldown values are readable out of combat and secret (not wrong) in combat.
4. A multi-day cooldown's `startTime` converts to the right end after a client restart.
5. `C_Container.GetItemCooldown(15846)` gives an active read with the Salt Shaker in bags. (With
   it in the bank there may be no read; the stored end keeps counting either way.)
6. The stored end counts down correctly on a second character.
7. Look: column alignment, colours, Edit Mode drag and remembered place, the row menu, the options
   list.

## Found in game (8 December 2026)

- **Cooldown starts wrap.** A cooldown that began before the client started has no place on the
  session clock, and the client reports its start as a 32-bit millisecond count that has wrapped
  round: a Salt Shaker read `startTime` 4081605.382 with `GetTime()` at 864.8. Since a start can
  never be later than now, the Reader subtracts 4294967.296 (2^32 ms) from such a start. The
  result, 11h 26m left, matched the item's tooltip (11h 25m).
- **No cooldown data at `PLAYER_ENTERING_WORLD`.** The read at login found nothing and no event
  follows for a cooldown that is already running, so the Tracker reads again 3, 10 and 30 seconds
  after it. The read at 3 s found the Salt Shaker.
- All fourteen built-in IDs resolve to the expected names. `C_Container.GetItemCooldown`'s
  `enable` is a number (1); `C_Item.GetItemCooldown`'s is a boolean.
- Still not run: a recipe cooldown (in-game check 1), on an alchemist or tailor.

## Left to the builder

Column widths and row spacing, the exact wording of menu entries and option labels, how reads are
coalesced, the sample rows' text, and the file split beyond the files named here.
