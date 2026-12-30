# Changelog

Notable changes, newest first. Each entry says what changed, why, and what it leaves unfinished.

---

## 2026-10-14 - Sudden Death, airdrops, jackpots, live events

Long matches dragged, and Medal-only players could never land a premium item.

- Matches: Sudden Death from round 6 (`RoundConfig.SuddenDeath`: armor gone, 1.5x damage, `/suddendeath`). Airdrop
  crates last 3 rounds, heal 25% / armor 50% plus a refuel, hold the next turn until landed, and stop in Sudden Death.
  Bot Takeover can be bought with 39 Medals (`TakeOverWithMedals`).
- Weapons: Yo-Yo replaces Kitty Litter in the starting five; Kitty Litter is a level-78 Legendary (7 pellets). The
  level road swaps its level 20 and 78 rewards to match.
- Crates: the Weapons, Skin and Blast crates hold their Robux crate's premium items as rare jackpots (about 1 in
  330-500). The odds panel and duplicate lines were reworked.
- Lobby guide: a player who left on READY? and rejoins skips it and plays on their own.
- Lobby: an EVENT button and popup with RSVP (`EventController`), fed by the `LiveEvents` experience config through
  `LiveEventService`.
- Looks: wind gust streaks, the aim guide, the victory stage line-up for big teams, the SUDDEN DEATH banner and the
  spectate HUD; popups lock background scrolling, and quest boards scroll.

Unfinished: none of this has been play-tested. The `LiveEvents` config does not exist on Creator Hub yet, and the
Campaign needs new chapters before the Campaign Update event on 31 Oct (see ROADMAP.md).

---

## 2026-10-13 - Docs cleanup

The docs had grown into single-line paragraphs, duplicates and stale claims. Every doc was restructured and checked
against the code, the configs and the place file.

- UI.md describes screen behaviour, WORLD.md the authored instance names, UI_STYLE.md the look, and BALANCE.md every
  number; the other docs link to them instead of repeating them.
- History moved out of the reference docs; BALANCE.md keeps its balance log.
- Recorded changes the docs had missed: the free and VIP level road, weapon upgrade XP 500 / 6,000 / 18,000, the
  results screen's LOBBY / PLAY AGAIN choice, the first match's drawn ground and flag, field object art from
  `Assets.FieldFx`, notification badges and NEW items (`SeenService`), `ErrorReportService` and `/errors`, string
  requires, tank health 150 with armor refreshes and hero armor, the weapon level cap for new players, easier mastery
  stars, the new crate order and odds, and daily stage kinds.

Unfinished: tank classes, rank and the earned shop have no screen; boost products cannot grant yet; the
`LobbyOrigin` and `ArenaOrigin` attributes are unset (see ROADMAP.md).

---

## 2026-10-05 - Designer task list and value list

Built from the designer's task list and the designer's lists.

- Progression: the exact XP curve to level 100 and a reward on every level. Free skins and explosion effects unlock by level, and starting fuel is 70, rising to 100.
- Weapons: per-level damage, blast and spread for all 35 weapons. Weapons level up from weapon XP earned by dealing damage, upgraded at the lobby weapon base or bought with Robux.
- Matches: 25 s turns, a 20 s first turn and a 6 s pre-game where everyone may drive. 1 fuel is 0.05 tank lengths. A hand of 3 random weapons, one shot each, every 3 turns, with Reroll and All Weapons.
- Special objects: Gravity Orb, Rebound Barrier, Warp Gates, x2/x3 Power, Wind Tunnel, Blast, Frost and Repair bubbles, spawned per round.
- Economy: Medals are the only currency (old Coins converted at 100:1 on load) and a match pays 1 to 3 Medals by turns played. The War Crate sells the five War weapons. Skin, Blast and Weapons crates also sell for Medals. Starter crate rolls on first join, and a Streak Save for 99 R$.
- UI: Emoji volume and a Stickers switch in Settings, and Wins and Streak columns in the player list.

Unfinished: nothing here has been run in Studio. Product ids are 0. The War weapons' actions, the Weapons Crate contents and all Medal prices are proposals (see the open questions in WEAPONS.md and ECONOMY.md). Robux upgrades and War Crate weapons break the old "nothing paid changes a shot" rule at the designer's request.

---

## 2026-10-02 - ShellShock-style feel, content update

The arena was reworked towards ShellShock Live, then filled with the designer's content spec.

- Feel: zoomed follow camera bounded to the map, drag-to-aim circle, flat layered 2D ground over rock, cartoon tanks, layered explosions, comic quips and kill feed, a docked ShellShock-style HUD.
- Structure: the arena, HUD and scenery/effects controllers were split into `Arena/`, `ArenaHud/` and `ArenaFx/` helpers after the HUD hit Luau's 200-local limit; scenery and effects are pooled and scale with device quality.
- Terrain: eleven weighted landforms with flat spawn pads ([TERRAIN.md](TERRAIN.md)).
- Maps: eight themed maps with their own skies, backdrops and undergrounds ([MAPS.md](MAPS.md)).
- Weapons: the 30-weapon arsenal unlocked by account level, planned as server timelines of projectiles and blasts ([WEAPONS.md](WEAPONS.md)).
- Cosmetics: 15 skins and 10 explosion styles as colour schemes, with a locker ([COSMETICS.md](COSMETICS.md)).
- Economy: crates with odds and a paid-random-item policy check, medals, keys, inventory, a 7-day daily streak, playtime gifts and account XP ([ECONOMY.md](ECONOMY.md)).

Unfinished: nothing here has been run in Roblox Studio. Developer product ids are 0, several crate contents, medal amounts and reward tables are placeholders (see the open questions in each doc), skins and explosions are colour-only until the art pass, and the arena "special occasions" (orbs, barriers, warp gates, power bubbles) are not built yet.

## 2026-10-01 - Ported to a 2D artillery game

The repository was ported from a co-op horror project and reworked into a turn-based 2D artillery game.

- Removed the horror game's enemy logic, house, crafting, objectives, hiding, hunger, tutorial and rig code, their configs and docs, and unused packages (ZonePlus, Moonlite, RagdollModule).
- Added the match core: `ArenaService` (terrain and tank state), `TurnService` (turns, wind, shots, blasts), a rewritten `RoundService` and `RewardService`, and the pure `Terrain` and `Ballistics` modules.
- Added `ArenaController`, which builds the battlefield, tanks, HUD and side camera on the client.
- Replaced the packet list, save schema, events, classes, shop, rank and payout configs with tank-game versions. `Maps` now knows only the lobby.
- Rewrote `README.md` and the docs for the new game.

Unfinished: nothing has been run in Roblox Studio. Tanks are placeholder Parts, there is no audio, and the lobby, shop and results GUIs still have to be authored in the place file. the design brief is the old game's brief, kept as read-only history.
