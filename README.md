# Huntwell

<img src="media/icon.png" alt="Huntwell's medallion" width="140" align="right">

**Everything a Hunter keeps track of, on one medallion.**

**[Download Huntwell on CurseForge](https://www.curseforge.com/wow/addons/huntwell-forever)**

Huntwell is a World of Warcraft: Forever addon for Hunters. It puts your ammo, spells, pet and potions on and around one claw-and-feather medallion, shows what your target is missing, and takes care of the chores that are easy to forget.

![The spell menu open around the medallion](media/menu.png)

## Features

- **Ammo:** how much you can fire, a warning when you're low, and a quiver or pouch that fills itself from your other bags
- **Spell menu:** every spell you know, at your highest rank, sorted into rows around the medallion. It works in combat too
- **Target tracker:** Hunter's Mark, your sting or any debuffs you pick, crossed out while your target is missing them and lit up once they're on
- **Trap timers:** a countdown for your Frost trap and your Fire trap, then for the freeze once something is caught
- **Dungeon check:** one line on the way in about anything you're short of
- **Pet:** a paw badge for its mood, one key that calls, revives, feeds or mends it, and a nudge when it can afford something new to learn
- **Healing key:** your best healing potion, or a Healthstone
- **Reminders:** one click to fix a missing, dead or hungry pet, no Aspect, or the wrong ammo
- **New ranks:** one click swaps them in on your action bars
- **Ammo shopping:** optional, with a spending limit
- **Looks:** Wild, Hawk and Viper

## Installing

1. Install [Huntwell Forever from CurseForge](https://www.curseforge.com/wow/addons/huntwell-forever). The CurseForge app keeps it up to date for you. If you download the zip there instead, copy its `Huntwell` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Restart the game. `/reload` may not pick up new files.
3. Left-click the medallion for your spells, or right-click it for the settings.

## Commands

| Command | What it does |
| --- | --- |
| `/hunt` | list the commands |
| `/hunt config` | open the settings |
| `/hunt track` | turn the target tracker on or off, or add a spell to it |
| `/hunt check` | check what you're short of before a dungeon |
| `/hunt upgrade` | put your highest ranks on your bars |
| `/hunt stock` | turn quiver and pouch stocking on or off |
| `/hunt buy` | turn buying ammo on or off |
| `/hunt show` | bring back spells you've hidden |
| `/hunt diag` | a report for a bug |

## Game versions

Built for World of Warcraft: Forever only.

## Reporting a bug

Open an issue, say what went wrong and whether you were in combat, and paste what `/hunt diag` prints.

## The code

Huntwell is plain Lua with no libraries. The addon is in `Huntwell/`:

| File | What's in it |
| --- | --- |
| `Core.lua` | settings, the spell catalogue, the spellbook and commands |
| `Sigil.lua` | the medallion and the spell menu, including how it works in combat |
| `Target.lua`, `Picker.lua` | the target tracker, and choosing its spells |
| `Traps.lua` | the trap timers |
| `Ready.lua` | the dungeon check |
| `Bags.lua`, `Stock.lua`, `Vendor.lua` | counting, stocking and buying ammo |
| `Pet.lua`, `PetKey.lua` | the pet's mood, food and training, and the pet key |
| `Reminders.lua`, `Healing.lua` | the one-click reminders and the healing key |
| `RankCheck.lua`, `Bars.lua` | old ranks, and putting new ones on your bars |
| `Config.lua`, `Media.lua` | the settings window, and the artwork and shared pieces |
| `Diagnostics.lua` | `/hunt diag`, and the log saved when you log out |

The tests run the addon's real code against a small stand-in for the game and Blizzard's own secure menu code, which the first run downloads:

```
sudo apt install lua5.1
python3 test/run.py
```

[Changelog](CHANGELOG.md)
