# HIVEMIND: Grounded 2 Host Tools

![HIVEMIND logo](logo_preview.png)

HIVEMIND is a premium in-game host menu for Grounded 2. It's a [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua mod, so there's no `.pak` and no game files are replaced. The logo, icons, layout and animations are all built at runtime from plain Unreal UI widgets.

## Install

1. Install **UE4SS v4.0.0 or newer** into `Grounded2\Augusta\Binaries\Win64`. `dwmapi.dll` goes next to the game exe, and the `ue4ss` folder goes beside it.
2. Run `install.ps1`, or copy the `HostTools` folder (with `Scripts` and `Assets`) into `Win64\ue4ss\Mods\` and add `HostTools : 1` to `mods.txt`, above the `Keybinds` line.
3. Keep the bundled `CheatManagerEnablerMod` enabled.

## Controls

| Input | Action |
| --- | --- |
| F7 | Open / close (Esc also closes) |
| Q / E | Previous / next section |
| Up / Down | Select |
| Left / Right | Change a value or flip a switch |
| Enter | Run, or start / stop typing in a search box |
| Backspace | Back (or delete a character while typing) |
| F | Favourite the selected item or buff |
| Mouse | Hover to select, click to run |
| Page Up / Page Down | Scroll long lists |

While the menu is open, the game gets none of your input and you can't be hurt. God mode stays on after you close it only if you switched it on.

## Sections

- **Players:** pick anyone in the game.
  - *Protect:* god mode, no hunger or thirst, infinite stamina, heal, revive.
  - *Give:* items and buffs.
  - *Move:* teleport to them, bring them to you, freeze, launch.
  - *Troll:* hurt, starve, clear inventory, kill, kick.
- **Me**
  - *Survival:* god mode, food, stamina, full restore, hunger can't kill, ignore temperature, wide interaction.
  - *Movement:* fly, ghost, move speed, saved spots.
  - *Gear:* one-hit kills, omni-tool tier, enhancement level, tame nearest.
  - *Camera:* free camera, hide HUD, no camera shake.
- **Party:** teleport everyone to you, heal/revive/god/unfreeze everyone, recover backpacks, complete party quests, upgrade points, repair all.
- **Spawn**
  - Any loaded creature, with a count.
  - Spawn and ride 7 mounts at a chosen tier, plus birds.
  - Mount and buggy tools.
  - Raid controls: warning, cooldown, threat, end raid.
  - Clear out creatures.
- **Items:** search across about 2,700 items, favourites, quantity, and give or drop at someone's feet.
- **Buffs:** search across about 2,000 status effects (smoothies, mutations, trinkets) and apply them to anyone, with favourites.
- **World:** time, time speed, slow motion, month and day (seasonal content), respawn resources, clear an area, reveal the map, arachnophobia mode.
- **Quests:** start or complete any quest, complete active quests, reset conversations.
- **Unlocks:** recipes, tech trees, research, perks, key items, POIs, abyss map, map markers, colour themes, science, upgrade points, build all blueprints.
- **Settings**
  - *Appearance:* 5 accent colours, menu size, animations on/off.
  - *Player ESP:* names, distance and a health bar through walls.
  - *Shortcuts:* 13 rebindable hotkeys and saved profiles.
  - Remember your switches after a restart.

Item, buff, quest and creature lists are read from the game's own data tables while it runs, so they stay current after game updates. Settings are saved in `HostTools/settings.lua`.

Most actions use the game's own `SurvivalCheatManager` or its health, survival and status-effect components, so they need host (server) authority. As a guest, those options are greyed out.

## Art

`tools/make_art.py` draws the logo and icons with Pillow. Run `python tools/make_art.py` to regenerate them.
