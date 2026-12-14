# HIVEMIND: Grounded 2 Host Tools

![HIVEMIND logo](logo_preview.png)

HIVEMIND is a premium in-game host menu for Grounded 2. It's a [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua mod, so there's no `.pak` and no game files are replaced. The logo, icons, layout and animations are all built at runtime from plain Unreal UI widgets.

## Install

1. Install **UE4SS v4.0.0 or newer** into `Grounded2\Augusta\Binaries\Win64`. `dwmapi.dll` goes next to the game exe, and the `ue4ss` folder goes beside it.
2. Run `install.ps1`. It installs both mods (`HostTools` for HIVEMIND and `HivemindGraphics`), copies the shared scripts into HIVEMIND Graphics and enables both in `mods.txt`.
3. Keep the bundled `CheatManagerEnablerMod` enabled.

## Controls

| Input | Action |
| --- | --- |
| F7 | Open / close (Esc also closes) |
| Tab | Search every section |
| Mouse wheel | Scroll the list |
| Q / E | Previous / next section |
| Up / Down | Select |
| Left / Right | Change a value or flip a switch |
| Enter | Run, or start / stop typing in a search box (- types _ and . types .) |
| Backspace | Back (or delete a character while typing) |
| F | Favourite the selected item or buff |
| Mouse | Hover to select, click a row or a section icon to run or open it |
| Page Up / Page Down | Scroll long lists |

While the menu is open, the game gets none of your input and you can't be hurt. God mode stays on after you close it only if you switched it on.

## Layout

The menu fills the screen and sizes itself to your resolution: a sidebar with grouped sections on the left, and the list or item grid filling the rest, with as many rows and tile columns as fit. The backdrop opacity is adjustable in Settings.

## Sections

Sidebar groups: **You** (My character, Players), **Give** (Items and Effects, switched with the Show row), **World** (Creatures, Building, World), **Progress** (Story and quests, and Unlocks, switched with the Show row), **More** (Developer, Settings). Players starts with actions for everyone in the game.

- **Players:** pick anyone in the game.
  - *Protect:* god mode, no hunger or thirst, infinite stamina, infinite breath, heal, revive, remove all status effects.
  - *Perks:* set how many perks they can equip.
  - *Comfort:* self-revives, food never spoils in their pockets, rest speed.
  - *Give:* items and buffs.
  - *Move:* teleport to them, bring them to you, freeze, launch.
  - *Troll:* hurt, starve, clear inventory, kill, kick.
- **My character**
  - *Survival:* god mode, food, stamina, breath, full restore, hunger can't kill, ignore temperature, wide interaction, remove status effects.
  - *Body:* jump height, gravity, size, perk slots, resource survey slots.
  - *Comfort:* self-revives, food never spoils in your pockets, rest speed, day and night UI colour themes.
  - *Movement:* fly, ghost, move speed, saved spots.
  - *Gear:* one-hit kills, omni-tool tier, enhancement level, tame nearest.
  - *Camera:* free camera, hide HUD, no camera shake.
- **Everyone:** send a chat message (optionally read aloud), stop food spoiling in every container, teleport everyone to you, heal/revive/god/unfreeze everyone, recover backpacks, complete party quests, upgrade points, repair all.
- **Creatures**
  - Any loaded creature, with a count.
  - Spawn and ride 7 mounts at a chosen tier, plus birds.
  - Mount and buggy tools.
  - *Pets:* every tamed creature in the world: summon, max happiness, make any pet rideable, rename, call over, follow or roam, send home.
  - Raid controls: raids on or off, warning, cooldown, threat, end raid.
  - Clear out creatures.
- **Building:** building switches the developers left in the game.
  - *Cheats:* build without resources, blueprints finish instantly, structural integrity on or off, build all blueprints.
  - *Placement:* grid snapping, weak-spot outline, zooping, grid overlay, builder edit and preview modes.
  - *Hidden:* meta buildings, building customisation, prototype crenellated walls and short roofs, placement debug views.
- **Items:** an icon grid with each item's real in-game name and icon. The game's ~45 item tables (with separate copies per area) are merged into 13 categories: weapons and armour, tools, ammo, trinkets, food and smoothies, resources, deployables, eggs and hatchery, buggies and pets, key items, cosmetics, holiday, and playgrounds; each sorted by name, with no duplicates. Search by name, favourites, quantity, and give or drop at someone's feet.
- **Effects:** search across about 2,000 status effects (smoothies, mutations, trinkets) and apply them to anyone, with favourites.
- **World:** time, jump to any day and hour, time speed, slow motion, month and day (seasonal content), respawn resources, clear an area, reveal the map, arachnophobia mode.
  - *World rules:* the game's own custom-game settings, changed live: difficulty, what happens on death, 21 rule switches (free crafting, encounters, creatures ignore players, integrity, stamina, friendly fire, durability, spoiling, damage, pets can't die and more) and 7 rate multipliers.
  - *Game mode:* switch between Normal, Relaxed, Hard, Custom and the Creative, Creative with creatures and Inventor modes found in the game's code. Set the New Game+ level.
  - *Map:* map fog, every chip and receiver on the map, respawn at any outpost, alternate repair mode, diving deck unlock.
- **Story:** story and world flags, plus start, complete or reset any quest, complete active quests, reset conversations.
- **Unlocks:** recipes, tech trees, research, perks, key items, POIs, abyss map, map markers, colour themes, science, upgrade points, build all blueprints.
  - *Locked content:* test-server (PTS) content, monthly tech trees, every menu screen, the SCAB, SCAB and omni-tool customisation, any perk at any tier, any player upgrade.
  - *Story and world flags* (in Story): browse every global variable the story, quests and world events read (from the game's own variable bundles), see its current and default value, and set it.
- **Developer:** developer tools left in the game.
  - *Debug views:* developer fly camera, freeze everything but players, creature spawn points, actor placement, raid wave stats, creature numbers, third-person camera.
  - *Hidden features:* the game's 18 `Feature.*` switches, including 4 unfinished prototype screens (inventory, mutation grid, omni-tool upgrades) and the aim-assist switches.
  - *Asset browser:* all 6,491 Blueprints in the game files in 251 folders, searchable. Creatures spawn as creatures (including ones you never meet in normal play), screens open, and anything else is placed in front of you.
  - *Data tables:* all 345 data tables, including the developers' early "FP" tables. Rows can be used directly: give items, apply effects, start quests, unlock perks, upgrades and recipes, show tutorials.
  - *Dev worlds:* travel (alone or with the party) to the 8 levels in the game files, including the Observation test yard and four creative arenas (Sandbox, Grasslands, Flatland, Blank slate).
  - *Dev assets:* spawn the test helicopter, debug sword, placeholder item and test terrarium shutter; open the developers' debug actions and debug items screens.
  - *Developer commands:* the developers' `oei.*` commands: string IDs on all text, text review mode, play a chatter line, chatter debugging.
  - *Simulation:* creature size variety, sizzle and chill tests, alternate recipe mode, swimming off, world animation speed, swap nearby plants.
  - *Encounters:* spawn an encounter by name, advance a boss phase, win the active defence point, burgle quests.
  - *Testing:* Wendell follow, knock out your pet, teleport to the host or a named place, catch a fish, break gear, show any tutorial.
- **Settings**
  - *Appearance:* 5 accent colours, menu size, animations on/off.
  - *Player ESP:* names, distance and a health bar through walls.
  - *Shortcuts:* 16 rebindable hotkeys and saved profiles.
  - Remember your switches after a restart.

## HIVEMIND Graphics (F8)

A separate UE4SS mod in `HivemindGraphics/`, loaded on its own with its own settings file. Its panel docks on the right. Only one of the two menus is open at a time.

Sections: Overview (live FPS, frame generation and ray tracing status, situation, overlay, one-click Ultra+, smoothness tweaks, restore), Upscaling, Ultra+, Look, Camera, Ray tracing, Smoothness, Pacing, Profiles and Settings.

- *Look:* 7 colour presets (Natural, Vivid, Golden hour, Cool morning, Cinematic, Clean, Noir) and fine-tuning for saturation, contrast, warmth, brightness, vignette, film grain, chromatic aberration and bloom, through a post-process volume layered on top of the game's own.
- *Camera:* field of view past the game's slider (70 to 130), an unlimited photo mode camera (no tether, faster, longer orbit), hide the HUD and set or freeze the time of day for shots.
- *Profiles:* save your settings for Exploring, Raid and Underwater; with automatic switching on, the matching profile is applied when you dive in or a raid starts.
- *Performance overlay:* FPS, frame time, worst frame and a 10 second frame-time graph in the top left while the menu is closed; red bars are stutters.
  - *Frame generation:* DLSS Frame Generation and FSR Frame Generation. The game ships both but its settings menu hides them.
  - *Sharper image:* switch DLSS to the transformer model (the game ships DLSS 310), so you can drop a quality step and keep the same image.
  - *Smoother frames:* animation on all cores, fewer clean-up hitches, a bigger texture pool, grass built in the background, lighter quest-marker scanning.
  - *Beyond the game's max:* view distance, plant and grass draw distance, grass density, object, creature, Nanite and ground detail, shadow sharpness and distance, light draw distance, global illumination and reflection quality, fog and sky quality, 16x texture filtering, contact shadows, depth of field off and sharpening. An **Ultra+** button sets them all.
  - *Hardware ray tracing:* RT global illumination, RT reflections with hit lighting, RT shadows. Only unlocked when the game started with ray tracing support; the tab shows whether it did.
  - *Frame pacing:* a frame cap for VRR screens.
  - Tweaks re-apply after every load, and one button puts the game's own values back.

Tweaks saved by HIVEMIND before the split are brought over the first time it loads.

Item, buff, quest and creature lists are read from the game's own data tables while it runs, so they stay current after game updates. Settings are saved in `HostTools/settings.lua`.

How the hidden switches were found: `tools/make_assets.py` reads the game's IoStore index (`Augusta-Windows_0_P.utoc`) to list every asset; re-run it after a game update. The rest: the game's console variables and commands come from the strings in `Grounded2Steam-Win64-Shipping.exe`, their default values from disassembling where each one is registered, and everything else from the UE4SS reflection dump of the game's classes.

Paid content (the Founder's Pack and other store packs) and achievements are deliberately left out.

Most actions use the game's own `SurvivalCheatManager` or its health, survival and status-effect components, so they need host (server) authority. As a guest, those options are greyed out.

## Art

`tools/make_art.py` draws the logo and icons with Pillow. Run `python tools/make_art.py` to regenerate them.
