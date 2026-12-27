# CLAUDE.md — developer notes

Short developer reference. User-facing docs are in `README.md`, release history in `CHANGELOG.md`.

## API documentation

Order of trust (highest first):

1. [warcraft.wiki.gg](https://warcraft.wiki.gg/wiki/World_of_Warcraft_API) — community wiki, most up-to-date per patch
2. [Townlong Yak FrameXML live](https://www.townlong-yak.com/framexml/live) — live Blizzard UI source
3. [Gethe/wow-ui-source](https://github.com/Gethe/wow-ui-source) — FrameXML mirror, greppable

WoW Forever (`_forever_`, Interface 16001) runs on the modern client, so the modern API applies (`C_PvP`, `C_CurrencyInfo`, `C_Item`, `BackdropTemplate`), with Classic-era game rules.

## WoW Forever quirks and facts

- **Secret values**: the client can hide values from addons (`issecretvalue`). Every value read from the game goes through `ns.Plain` / `ns.Num` / `ns.Str` and every API call through `pcall`.
- **Honor is a currency**: ID 1792 on WoW Forever, but the addon finds it by name (currency list), then 1792 / 1901, then `GetHonorCurrency`. Measured honor matched the scoreboard's Honor column in tests.
- **Marks of honor are bag items**: WSG 20558, AB 20559, AV 20560, Darkspear Islands 274895. Marks per match are not counted: they follow the result (`ns.MatchMarks`: win = `marksWin` 3, loss = `marksLoss` 1, from the settings). 1.0.0 counted `GetItemCount` deltas, and the count jumps at loading screens (a WSG loss got the whole bag of all four marks); DB version 3 dropped those counts. `GetItemCount(id, true)` is still read for the marks you hold (planner).
- **Battlegrounds** by instance ID in `Core.lua` (`BG_BY_INSTANCE`): WSG 489 / 2106, AB 529 / 2107, AV 30, Darkspear Islands 2997, EotS 566 / 968.
- **Call to Arms** (`CallToArms.lua`): DS → AB → WSG, weekly from Tuesday 08:00 (EU too: the switch is in the log of 8 December 2026), AV not in it. Sources in order: `C_PvP.GetBattlegroundInfo(i).isHoliday`, calendar title "Call to Arms: ...", rotation; `/bgf debug` prints all three (the first two not verified in game yet). Blizzard gives no size for the bonus. Measured on DS: resource honor 27 → 54, win bonus and flags unchanged. WSG showed none in the week of 1 December, AB not measured. By choice the bonus is only a mark, the model and planner ignore it. `m.cta` marks a match (DB version 4 filled old ones from the rotation).
- **Honor rates** (without the Legacy perk, 2 % per rank): DS 25 per resource tick, 50 per flag, 100 win; AB 80 per tick, 160 win; WSG 80 per flag (180 since the 10 December 2026 hotfix); AV 30 per objective.
- **Honor cap** 25,000.
- **PvP rank** via `UnitPVPRank` + `GetPVPRankInfo`; not verified in game yet.
- **Queue time**: `GetBattlefieldStatus` / `GetBattlefieldTimeWaited` per slot, read every tick (2 s) for at least 3 slots (`ns.QueueSlots`). The earliest join among the waiting slots goes to `DB.wait` { since, at } on every scan, apart from the slots: 1.0.0 and the first fix kept it only in the slot entries and logged no queue (a slot stayed "queued" for hours, and a match entered with no slot holding a join time; likely the slots read as free at the loading screen, not confirmed). Queue = entering − the later of `DB.wait.since` (seen within 10 min) and leaving the last battleground. `DB.qlog` keeps the last 40 queue states and the queue each match got; `/bgf debug` prints them. Works in game since 1.0.1. Battleground Map Forever reads the same API (live timer bar only, no history).
- **UI text is English**: WoW fonts may not render every accented character.
- No libraries; Lua 5.1 (no `goto`, `//`, bit operators).

## Hardcoded data

`Gear.lua`: sets per faction and class, piece prices (honor + marks), seals (epic upgrades, rank + honor), rank rewards (2 trinket, 3 cloak, 4 necklace), Rank 14 weapons. Taken from Wowhead's WoW Forever database (build 1.60.1). **Update it when the PvP vendors change.**

How it was built (Wowhead, in a browser: plain `curl` of the HTML pages is blocked, `item=<id>&xml` works):

- **Rare pieces, prices, seals**: the `sells` listview (`g_listviews.sells.data`, cost `[[money, [[1792, honor]], [[mark item, marks]]]]`) of Captain Dirgehammer (Alliance, `npc=12777`) and Lady Palanseer (Horde, `npc=12792`): 120 rare pieces each (15 sets × 8 slots) plus the 8 seals. Every class pays the same per slot.
- **Epic pieces**: `forever/items/name:Premier/quality:4` lists them all. Named `Premier <rank>'s <set word> <piece>`; paired with the rare `Premier <set word> <piece>` by class (`reqclass`), slot and set word (set words differ between factions).
- **Seal ranks**: from the seal tooltips ("Requires Knight-Captain / Legionnaire (Rank 8)"), and the rank titles in the epic names agree: 8 Legionnaire / Knight-Captain (wrist, waist), 9 Centurion / Knight-Champion (feet), 10 Champion / Lieutenant Commander (hands), 12 General / Marshal (shoulders, legs), 13 Warlord / Field Marshal (head, chest).
- **Weapons**: Captain O'Neal (`npc=12782`) for the Alliance; prices by type: two-hand 22,500 + 20 AV marks, one-hand and ranged 12,000 + 10 Darkspear marks, shield and off-hand 10,500 + 10 Darkspear marks.

## Icons (`Media/`)

The addon uses its own art, no Blizzard icons for itself (game icons only stand for game things: honor, marks, items).

- `logo.png` (512 px, CurseForge and README; left out of the release zip in `.pkgmeta`), `icon.tga` (128 px, TOC `IconTexture` and window header), `minimap.tga` (64 px, round with transparent corners). TGA is 32-bit uncompressed (Pillow), sizes are powers of 2.
- Generated locally with ComfyUI and Z-Image Turbo (Apache 2.0, `comfy.py` from the Pyxis repo), 1024 × 1024, seed 662033135, then cropped to drop the rounded corners. Prompt: "Square fantasy MMORPG inventory icon, detailed painterly style with visible brush strokes and rich texture, like an oil painting: a sheaf of golden wheat bound with a red cloth, crossed by two steel swords behind it, glowing warm rim light, deep crimson and dark brown background with smoke. Bold shapes readable at small size, centered, the objects fill the whole frame edge to edge. Original design, no text, no letters, no logos, no faction symbols, no border, no frame."

## The estimate model (`Model.lua`)

- Per battleground and result (W / L): average honor and match length.
- Shrinkage with a prior weight of 2 matches:
  - length leans on the battleground's length (scaled by how long your wins / losses run) and the overall length;
  - honor leans on your honor per second for that result × the battleground's factor (its honor against what your wins / losses predict) × length.
- Time per match = length + time inside before/after (measured, else 120 s) + queue (when known).
- `M.Mix(bg, p)` = expected honor, time, marks at win rate `p` (nil = your own, per battleground). `M.Best(p)` = most honor per hour.
- `Planner.lua` (`Farm`): matches for the missing marks of each battleground first, then the remaining honor in the best battleground (or the one set in Settings), for every scenario in `ns.SCENARIOS`.

## Checking a change

There is no Lua interpreter on the dev machine. Before a release: check syntax and undefined names statically, then test in game with BugSack. `/bgf debug` prints the honor source, queue slots and the match being logged.

## Releasing

1. Update `CHANGELOG.md`.
2. Commit as `vX.Y.Z: short summary`.
3. Tag `vX.Y.Z` and push the tag. `.github/workflows/release.yml` runs the BigWigs packager: it writes the version into the TOC (`@project-version@`), builds the zip (`.pkgmeta` leaves out dev files) and uploads it to CurseForge and GitHub Releases.

Needs: the `CF_API_KEY` repository secret (a CurseForge API token) and `## X-Curse-Project-ID: 1856277` in the TOC (the CurseForge project).

## File structure

One concern per file; every file starts with `local ADDON, ns = ...`. Load order (TOC): `Core` (tracking, shared helpers), `CallToArms` (battleground of the week), `Gear` (data), `Model`, `Planner`, `Report` (report, slash commands), `UI` (window, minimap button).
