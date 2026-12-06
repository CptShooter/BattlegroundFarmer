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
- **Marks of honor are bag items**: WSG 20558, AB 20559, AV 20560, Darkspear Islands 274895. Counted from `GetItemCount(id, true)` deltas (bags and bank). A win gives 3, a loss 1 (settings).
- **Battlegrounds** by instance ID in `Core.lua` (`BG_BY_INSTANCE`): WSG 489 / 2106, AB 529 / 2107, AV 30, Darkspear Islands 2997, EotS 566 / 968.
- **Honor cap** 25,000.
- **PvP rank** via `UnitPVPRank` + `GetPVPRankInfo`; not verified in game yet.
- **UI text is English**: WoW fonts may not render every accented character.
- No libraries; Lua 5.1 (no `goto`, `//`, bit operators).

## Hardcoded data

`Gear.lua`: sets per faction and class, piece prices (honor + marks), seals (epic upgrades, rank + honor), rank rewards, Rank 14 weapons. Taken from the Dungeon Journal addon's `FDJ.PVP_HONOR` (WoW Forever build 1.60.1). **Update it when the PvP vendors change.**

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

Needs: the `CF_API_KEY` repository secret and `## X-Curse-Project-ID` in the TOC (from the CurseForge project page).

## File structure

One concern per file; every file starts with `local ADDON, ns = ...`. Load order (TOC): `Core` (tracking, shared helpers), `Gear` (data), `Model`, `Planner`, `Report` (report, slash commands), `UI` (window, minimap button).
