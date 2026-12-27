<img src="art/logo.png" width="64" alt="Dropsy logo">

# Dropsy

**Real-time loot detector for World of Warcraft: Forever.** Hover, target or simply see a mob, and Dropsy shows the drops worth having: recipes, epics, rares and crafting materials, priced with TradeSkillMaster and weighted by how fast they sell.

*This is a beta (0.x). Things may still change between versions.*

## Features

- **Alerts** when a mob with valuable drops is near, with its value per kill and best drops.
- **Tooltips and nameplate badges** with the value per kill.
- **A window** with the mobs worth farming in your zone, what is nearby, and a search for mobs and items. Sort by value, price, drop chance, rarity, selling speed, level or name.
- **Three modes.** Luxury looks for drops worth a lot, however rare. Sweat looks for steady gold per hour. Mixed counts both.
- **Follow a mob** to be told whenever it appears, and set a waypoint to it.

Dropsy does not record your loot. Its drop data comes from other addons.

## Works with

| Addon | What it adds |
|---|---|
| ForeverDB | Drop data, the main source |
| Polestar and its Codex | More drop data, places, and a tab for followed mobs |
| TradeSkillMaster | Prices and selling speed |
| TomTom | Waypoints |
| EllesmereUI | Its accent color, window background and font |

You need ForeverDB or the Polestar Codex for drop data. The others are optional.

## Commands

| Command | What it does |
|---|---|
| `/dropsy` or `/dsy` | Open the window |
| `/dropsy find <name>` | Search a mob or item |
| `/dropsy follow [name]` | Follow a mob, your target if you give no name |
| `/dropsy following` | Followed mobs |
| `/dropsy mode <name>` | `luxury`, `sweat` or `mixed` |
| `/dropsy options` | Settings |
| `/dropsy status` | What data is loaded |
| `/dropsy test` and `/dropsy test clear` | Add and remove made-up mobs |

## Tests

`python3 tests/run.py` runs the checks without the game. It needs Lua 5.4.

## License

All rights reserved, see [LICENSE.txt](LICENSE.txt). The Inter font and the Lucide icons keep their own licenses.
