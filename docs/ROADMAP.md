# Roadmap

The fixed session shape, the rules for working in parallel, the milestones and the next steps. Tank Game is a 2D
artillery game: players take turns firing at each other across destructible ground. See [GAME_PLAN.md](GAME_PLAN.md)
for the design and [BALANCE.md](BALANCE.md) for the numbers.

## Session shape

These points are fixed; everything else builds on them.

| Decision | Value |
|---|---|
| Structure | Round-based matches, lobby between rounds |
| Players per match | 2 to 10, one shared battlefield: a 2-4 player free for all, a 1v1, and 2v2 to 5v5 teams |
| Perspective | 2D, side-on; terrain and tanks in the X/Y plane |
| Turns | One player at a time, 30 seconds each (25 on a player's first turn) |
| Persists across matches | Medals, cosmetics, owned weapons, weapon levels and XP, mastery stars, account XP, class XP, unopened items, quests, win streaks, campaign stars and the daily board, stats, settings |
| Does **not** persist | The battlefield, tank health, armor, fuel, the hand and its ammo, the turn order |

## Parallel-work rules

1. **One owner per file.** Needing a change in someone else's file means asking that owner.
2. **`PacketSync` is append-only.** Packet ids are positional. New packets go at the end, by one person.
3. **The save schema and `Shared/Config` shapes are frozen.** Add keys and change shapes through their owner.
4. **`GameEvents` is the decoupling bus.** Systems emit; quests, rank, stats and analytics subscribe. No system calls
   another progression system directly.
5. **Round state never enters a profile.** Match state lives in `ArenaService` and `TurnService` tables and dies with
   the round.
6. **Studio work is separate.** The lobby and ScreenGuis live in the place file; code builds against
   [WORLD.md](WORLD.md).
7. **A tunable number goes in `Shared/Config` and gets a row in [BALANCE.md](BALANCE.md) in the same change.**

## Milestones

| Milestone | Playable result | State |
|---|---|---|
| M0 Foundation | Clean boot, queue, round phases, save schema | Code written |
| M1 Core match | Generated terrain, tanks, turns, wind, shots, craters, damage, win/draw | Code written |
| M2 Feel | Sounds, explosion and muzzle effects, camera shake, mesh tank models, trails | Code written, including per-weapon sounds (`WeaponSoundConfig`) and looks for all 35 weapons |
| M3 Progression | Shop, levels, leaderboards, results screen, tank classes | Menus bound to authored screens; tank classes and rank have no screen |
| M4 Content | More weapons, terrain styles, teams, practice | 35 weapons, 9 landforms, 6 maps, skins, explosions, special objects, hands of 3, the level road 1-100 with a VIP row, campaign and daily stages, the Medals-only economy |
| M5 Release | Badges, product ids, playtest pass, publish | Product ids set; badge ids still 0; playtest and publish to do |

## Next steps

1. Build new Campaign chapters before the Campaign Update event (31 Oct 2026). `StageConfig` has one chapter (Sunny
   Meadow, 5 stages ending in Big Bertha) and `CampaignOpen` is false.
2. Create the `LiveEvents` experience config on Creator Hub (format in [UI.md](UI.md)) and link it to the Roblox
   experience event; until then the popup falls back to Roblox's own events list.
3. Set the `ArenaOrigin` and `LobbyOrigin` Workspace attributes, or confirm the arena's default origin (0, 300, 0)
   stays clear of the lobby ([WORLD.md](WORLD.md#workspace-attributes)).
4. Playtest with two real clients (still pending). Check that the server's impact point matches the client's
   animation, and that the follow camera keeps tanks readable (wheel or pinch zooms out to the whole field).
5. Tune [BALANCE.md](BALANCE.md) from that playtest.
6. Set the badge ids (`GameConfig.Badges`, all 0).
7. Listen through the weapon sounds in [AUDIO.md](AUDIO.md), swapping any that don't fit.
8. Decide whether tank classes, rank and the earned shop get a screen, or retire them
   ([PROGRESSION.md](PROGRESSION.md#tank-classes)).

## Known gaps

- **Badges:** every id in `GameConfig.Badges` is 0, so no badge is awarded.
- **Playtest:** no real two-client playtest has been run.
- **No screen:** tank classes and rank work on the server but have no screen; the earned shop is unreachable.
- **Group reward:** not built; only its packets and save key exist.
- **Redeem codes:** none.

## To test

Built on 2026-10-14 but not play-tested yet.

- **Loading screen:** a new player's first match opens with the YOU GOT 5 WEAPONS! reveal and each starter weapon's
  first shot showing at once (no art popping in). On a lobby join the lobby is fully drawn as the doors open. TAP TO
  SKIP (CLICK, or PRESS A on a pad) shows after 8 s, never before the save has loaded, and opens the doors at once.
- **Guide skip:** SKIP TUTORIAL never covers the hint's text (the LEVEL UP! step's "Click your level" line), on PC
  and on a phone.
- **Results and VICTORY! splash:** `MatchResults` (the scoreboard card and its ribbon) and `MatchRoundWon` (the
  title's stars) sit below Roblox's top bar, and the results dim still covers the whole screen, top bar included.
- **Other screens that ignore the top bar:** check each on a narrow phone and fix the ones that clash, the same way
  as `MatchResults` ([WORLD.md](WORLD.md#matchresults)).

  | Screen | What to look at |
  |---|---|
  | `MatchVersus` | The TANK vs TANK side text starts at the very top corners, under Roblox's menu and leaderboard buttons (likely overlap) |
  | `MatchWeaponRoll` | The title plate at the very top, centred |
  | `MatchVote`, `MatchWaiting`, `MatchAirdropReward` | Their titles start about 35 px down |
  | `Notifications` | The toasts are authored at the top-left corner, where Roblox's menu button sits |

## Open questions

- Should the turn clock pause while a shell is in flight, or keep running for the next player?
- The designer's remaining questions are listed in [WEAPONS.md](WEAPONS.md#open-questions-for-the-designer),
  [ECONOMY.md](ECONOMY.md#open-questions), [COSMETICS.md](COSMETICS.md#open-questions) and
  [MAPS.md](MAPS.md#open-questions).
