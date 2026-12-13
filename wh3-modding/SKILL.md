---
name: wh3-modding
description: Develop, package, install, publish, and debug Total War WARHAMMER III (WH3) mods, especially Lua script mods packaged as PFH5 .pack files. Use when creating or editing WH3 mods, writing campaign/script mods under script/campaign/mod/, building or verifying .pack files, installing a mod to the game data folder or the Steam Workshop folder, preparing a Workshop release (title/description/change notes and the mandatory 512×512 icon), cleaning up stale debug packs from the game data folder after publishing, or when a WH3 script mod does not take effect. Covers the entry-function naming rule, mod display-name rules, PFH5 pack building, Workshop publishing (missing icon makes the upload spin forever), and debugging via lua_mod_log.txt.
---

# Total War: WARHAMMER III (WH3) Mod Development

## Typical environment / paths

- Game install: `F:\SteamLibrary\steamapps\common\Total War WARHAMMER III`
- Local mods live in: `<game>\data\`
- Workshop downloads: `F:\SteamLibrary\steamapps\workshop\content\1142710\<workshopID>\`
- Enabled-mods list the game reads: `<game>\used_mods.txt`
- Script / mod log: `<game>\lua_mod_log.txt`
- Crash dumps: `%APPDATA%\The Creative Assembly\Warhammer3\crash_report\`
- AppID: `1142710`

> Shell note: Windows PowerShell 5.1 does **not** support `&&`. Use `;`.

## Where mods live and how they are named

| Kind | Location | Name shown in the mod manager |
|------|----------|-------------------------------|
| Local pack | game `data\` | **pack filename** |
| Workshop | `workshop\content\1142710\<id>\` | **Steam workshop title** |

- The official manager's display name comes from the Steam workshop title
  (`name = t.title` in the launcher code); local packs show the filename.
- **Use ASCII-only pack filenames.** A Chinese / non-ASCII *display* name is achieved
  through the Steam **workshop title**, never through the filename.
- Drop a `<name>.png` next to `<name>.pack` to set the launcher thumbnail.

## Script mod structure and the CRITICAL naming rule

- A script mod file lives at `script/campaign/mod/<name>.lua` inside the pack.
- On NewSession the file is loaded; on the first campaign tick `core:execute_mods`
  calls the global function **named after the (lower-cased) file**.
- **RULE: the `.lua` filename and the global entry function must be identical AND
  all lower case.** The engine lower-cases the pack-internal path, so a camel-case
  function such as `AutoSkillPointsForAgents()` never matches and the mod silently
  does nothing:

  ```
  lua_mod_log.txt:
  Loading mod file [script\campaign\mod\mymod.lua]     <- lower-cased path
  mymod() not found, continuing                         <- engine looks for lower case
  ```

- The **.pack filename is independent** (any case is fine); it only affects display
  and load order, not the entry function.

```lua
-- file: script/campaign/mod/mymod.lua
function mymod()                                       -- MUST equal lower-cased file name
    core:add_listener("mymod_created", "CharacterCreated", true,
        function(ctx) ... end, true);
end;
```

## Useful engine APIs (campaign)

- Events: `CharacterCreated`, `CharacterRecruited`, `UniqueAgentSpawned`,
  `CharacterExitsLimboEvent`, `CharacterEntersLimboEvent`.
- Character: `cm:char_is_agent(char)`, `char:faction()`, `char:command_queue_index()`,
  `char:is_wounded()`, `char:is_alive()`.
- Faction: `faction:is_human()`, `cm:get_local_faction_name()`.
- Delayed call: `cm:callback(function() ... end, 0.5)`.

## UI context commands (automate campaign UI from script)

```lua
common.get_context_value("CcoCampaignCharacter", cqi, "AutoManagementContext.IsAutoManaging")
common.call_context_command("CcoCampaignCharacter", cqi, "AutoManagementContext.ToggleAutoManaging()")
```

- Syntax is `"Object.Method()"` / `"Object.Property"`, and is chainable, e.g.
  `"ActiveMissionList.At(i).MissionRecordContext.Key"`.
- `cqi` = `character:command_queue_index()`.

## Build -> install -> verify workflow

1. Edit source under the workspace `src/`.
2. Build the pack:
   `python scripts/build_pack.py <src_dir> <out.pack>` (PFH5, uncompressed, type 3 = Mod).
3. Verify: `python scripts/read_pack.py <out.pack>` and compare extracted bytes with source.
4. Install: copy the `.pack` (and same-named `.png`) to the target folder — game `data\`
   for local testing, or the workshop download folder for a published mod.
   - **Standing instruction (2026-12-13, user): for the mods in this repo the assistant
     does this itself**, right after building — do not stop at "here is the pack,
     copy it yourself", and do not wait to be told that the game is closed. Start
     `scripts/install_on_exit.py` as a **background job** and report the result when it
     finishes:

     ```
     python wh3-modding/scripts/install_on_exit.py -m <mod directory>
     ```

     It blocks while `Warhammer3.exe` is running (default timeout 4 hours), then backs
     the installed pack up to `<mod>/tools/_ws_backup_v<version>.pack`, copies
     `dist/<Pack>.pack` over the workshop download and verifies the copy with SHA-256.
     With the game already closed it installs at once; a second run is a no-op. A
     `.ps1` version does not work on this machine (script execution is disabled), so
     the script is Python. Uploading through the launcher ("Update") is not part of
     this step.
5. Test and check `lua_mod_log.txt` for `Executing mod function <name>()`.
   - For a rebuilt workshop pack, the mod's own log must print the **new** version string
     (e.g. `[auto_equip_rare_ancillaries] v1.61.0 loaded`). If it still prints the old
     one, the game is loading a stale pack — see the checklist below.

## Debugging workflow (published vs local)

- Because a **published** mod is loaded from its **workshop download folder**, and the
  manager's "Update" uploads from there, you can iterate by overwriting the pack in that
  folder. It is Steam-managed though, so verify/update/re-subscribe may revert it — keep
  your authoritative source in the workspace and re-copy when needed.
- **Never keep two enabled copies** (local `data\` + workshop). The same internal lua
  filename means only one loads (`package.loaded` dedup), and which one wins is
  order-dependent.
- Local dev loop: keep the test pack in `data\` and disable the workshop copy in the launcher.

## Cleanup after publishing (DO THIS EVERY TIME)

Once a mod is **published** on the Workshop, the workshop download folder is the single
source of truth. **Promptly delete every stale debug copy from `<game>\data\`:**

- `data\<Name>.pack` — the local test build of the same mod
- `data\<Name>.png` — its thumbnail (leave it only if the pack is still there)
- any backup you made, e.g. `data\_data_copy_v140.pack` — **move it out of the game
  directory** (into the project's `tools\` folder). Every `*.pack` inside `data\` is
  loadable, so a "backup" sitting there is not inert.

Why it matters: `data\` is an implicit working directory, so a same-named local pack and
the workshop pack both qualify for `mod "<Name>.pack";` and which one wins is
order-dependent. The classic failure mode is:

> Code is edited, the workshop pack is rebuilt and copied, but in game the mod still
> behaves like the old version and `lua_mod_log.txt` keeps printing the **old version
> string**.

Checklist before reporting "the new version is installed":

```powershell
# 1. what does the game actually see?
grep/Select-String each of: <game>\used_mods.txt   # "mod \"<Name>.pack\";"
# 2. is there a duplicate anywhere?
Get-ChildItem "<game>\data" -Filter "*<Name>*.pack"
Get-ChildItem "F:\...\workshop\content\1142710" -Recurse -Filter "*<Name>*.pack"
# 3. confirm at runtime
#    lua_mod_log.txt must show the new version, e.g.  [mymod] v1.1.0 loaded
```

A local pack in `data\` is **not** auto-enabled — the launcher rewrites `used_mods.txt`
on every start, so it has to be ticked in the mod list. Do not "fix" a missing enable by
hand-editing `used_mods.txt`; tell the user to tick it.

## Workshop publishing: metadata folder + REQUIRED icon

Before uploading, prepare a `workshop/` folder next to `src/` and `dist/`:

| File | Purpose |
|------|---------|
| `title.txt` | Steam Workshop title |
| `description.bbcode` | description box (BBCode) |
| `change_notes.txt` | Change Notes field (not the description) |
| `cover_*.png` | alternate 512×512 covers |
| `README.md` | local publishing checklist |

- **The Workshop icon is mandatory.** Steam's uploader requires a **512×512 PNG**
  preview icon. Without it the publish progress spinner never finishes — the upload
  appears to hang forever.
- Put the icon at `dist/<PackName>.png` (this is also the launcher thumbnail next to the
  pack) and keep a copy in `workshop/cover_*.png`.
- Copy `dist/<PackName>.png` next to the installed pack in `<game>\data\` so the local
  launcher shows the same thumbnail.
- Reference implementations: `hero-auto-skill`
  (`dist/AutoSkillPointsForAgents.png` + `workshop/cover_*.png`) and
  `auto-equip-rare-ancillaries`
  (`dist/AutoEquipRareAncillaries.png` + `workshop/cover_*.png`).

## Common pitfalls

- Entry-function case mismatch -> silent failure (see naming rule above).
- **Missing Workshop icon (512×512 PNG) -> publishing hangs / spins forever.** Always set
  the preview image before uploading.
- Stale duplicate in `data\` -> the old build keeps loading even after you update the
  workshop pack; always purge `data\` after publishing (see cleanup section).
- Non-ASCII pack filename -> avoid; use ASCII + a workshop title for localized names.
- Bundling dev files: pack only the contents of `src/`; never `tools/` or helper scripts.
- Lua errors do not hard-crash the game; they are only logged.
- PowerShell 5.1: use `;`, not `&&`.

## Additional resources

- PFH5 pack binary format details: [reference-pack-format.md](reference-pack-format.md)
- Scripts: `scripts/build_pack.py` (build), `scripts/read_pack.py` (parse/verify), `scripts/install_on_exit.py` (wait for the game to exit, then install `dist/*.pack` into the workshop folder)
