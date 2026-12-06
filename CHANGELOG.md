# Changelog

All notable changes to this project. Dates in YYYY-MM-DD.

## [1.0.0] — 2026-12-06

First public release.

### Added
- **Match log** of every battleground: result, your scoreboard line, match length, time inside, queue time.
- **Honor measured from the honor currency**, split into during the match, at the end and within 60 s after leaving; honor gained outside battlegrounds is kept apart.
- **Marks of honor** counted per match from your bags.
- **Window** (`/bgf`, minimap button) with four tabs:
  - **Matches**: totals, win rate, honor per match and per hour, the list of matches; leave a match out, fix its result or delete it.
  - **Battlegrounds**: honor and marks per hour of every battleground at a chosen win rate (all wins, your own, 50 / 50, all losses), your win and loss averages behind them, time to your farm goal at every win rate.
  - **Farm planner**: rare or epic set of your class plus trinket, cloak, necklace and weapons; owned pieces found on you, in bags and bank; honor and marks still needed; matches per battleground and hours.
  - **Settings**: chat line after each match, minimap button, marks per win / loss, where to farm the rest of the honor, import, reset.
- **Estimate model**: honor and length per battleground and result, leaning on your other matches while a battleground has few of its own.
- **Report to copy** (`/bgf report`) with CSV sections: per battleground, every match, the model, every win rate, the farm plan.
- One-time import of Battleground Map Forever's match history.
- Own logo and icons: addon list, minimap button, window header.
