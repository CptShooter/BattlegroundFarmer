# Battleground Farmer

<img src="Media/logo.png" alt="Battleground Farmer" width="160" align="right">

A World of Warcraft **Forever** addon for farming the PvP set. It logs every battleground you play (honor, marks of honor, result, match length, queue) and turns your own numbers into an estimate: how many matches, of which battleground, and how many hours the gear you want still takes.

![Interface: 16001](https://img.shields.io/badge/Interface-16001-blue)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

## Features

- **Match log**: battleground, win or loss, your scoreboard line (killing blows, honorable kills, deaths, damage, healing, objectives), match length, time inside and queue time
- **Honor measured from the honor currency**, split into what came during the match, at its end and right after leaving, so you see what kills and the win/loss bonus are each worth
- **Marks of honor** per match: 3 for a win, 1 for a loss (changeable in Settings)
- **Battlegrounds tab**: honor per hour and marks per hour of every battleground at a win rate you pick (all wins, your own, 50 / 50, all losses), next to your own win and loss averages
- **Call to Arms**: the week's bonus battleground is shown in the window, and matches played in it carry a war horn icon in the list, as their honor was raised
- **Farm planner**: pick the rare (blue) or epic (purple) set of your class, plus trinket, cloak, necklace and weapons
  - pieces you own are found on you, in your bags and in your bank (an epic piece also counts its rare piece and upgrade); you can override any of them by hand
  - honor and marks still needed, then matches per battleground and hours of play, for every win rate
- **Report to copy**: everything as text with CSV sections, for a spreadsheet or a planning page
- **Edit the history**: leave a match out of the statistics, fix its result or delete it
- Takes over the match history of **Battleground Map Forever** once, if you have it
- Minimap button, settings, no libraries

## Installation

1. Install it with the CurseForge app, or unzip it into
   ```
   World of Warcraft/_forever_/Interface/AddOns/BattlegroundFarmer/
   ```
2. Restart the game.
3. Click the banner on the minimap, or type `/bgf`.

## Usage

| Command | Action |
|---------|--------|
| `/bgf` | Open or close the window |
| `/bgf bgs` | Battlegrounds compared: honor and marks per hour by win rate |
| `/bgf plan` | The farm planner |
| `/bgf report` | The report to copy (`/bgf report full` adds the honor timeline of every match) |
| `/bgf summary` | Summary in chat |
| `/bgf last` | The last battleground with its honor timeline |
| `/bgf import` | Take over matches from Battleground Map Forever |
| `/bgf debug` | Where the honor is read from, queues, what is being logged |
| `/bgf reset` | Delete everything logged (asks first) |

`/bgfarmer` works too.

### How the estimate works

- The honor of a match depends mostly on how long it lasts and whether you won, and the battleground sets how long it usually lasts.
- So for every battleground the addon keeps your average honor and length for wins and for losses.
- While you have few matches somewhere, the numbers lean on the rest of your matches: your honor per minute in wins (or losses) times that battleground's usual length. Each match of your own counts more; with 2 matches in a battleground its own numbers count half, with 6 three quarters.
- Time per match = match length + the minutes inside before and after it + your queue.
- The planner gets the missing marks first, since each battleground gives only its own, then farms the rest of the honor where it comes fastest.

## Your data

Everything is saved per character in `WTF/Account/<account>/<server>/<character>/SavedVariables/BattlegroundFarmer.lua`. Nothing is sent anywhere.

## Development & contributing

Contributions welcome. See [`CLAUDE.md`](./CLAUDE.md) for the architecture, the WoW Forever quirks and how releases are made, and [`CHANGELOG.md`](./CHANGELOG.md) for the history.

```
BattlegroundFarmer/
├── BattlegroundFarmer.toc   # manifest
├── Core.lua                 # tracking: matches, honor, marks, queues, scoreboard
├── Gear.lua                 # PvP gear data: sets, prices, marks, ranks, weapons
├── Model.lua                # honor and time per battleground x result x match length
├── Planner.lua              # owned gear, goals, matches per battleground by win rate
├── Report.lua               # summary, text report, slash commands
├── UI.lua                   # window (Matches, Battlegrounds, Farm planner, Settings), minimap button
└── Media/
    ├── icon.tga             # addon icon (addon list, window header)
    ├── minimap.tga          # round minimap button icon
    └── logo.png             # logo for CurseForge and this page (not in the release zip)
```

## Credits

- PvP gear item IDs and prices: [Wowhead's WoW Forever database](https://www.wowhead.com/forever) (build 1.60.1), the PvP vendors and their items. The same prices are on [pvp.cptshooter.pl](https://pvp.cptshooter.pl).
- Match history import from Battleground Map Forever.
- Logo and icons: generated for this addon with Z-Image Turbo (Apache 2.0).

## License

MIT, see [LICENSE](./LICENSE). Free to use, fork, modify. No warranty.
