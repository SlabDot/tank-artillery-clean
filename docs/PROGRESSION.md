# Progression

What the player earns, unlocks and sees between matches: Medals, levels, tank classes, rank, stats, win streaks and
quests. Values live in [BALANCE.md](BALANCE.md); design intent in [GAME_PLAN.md](GAME_PLAN.md); the Medal economy and
its items in [ECONOMY.md](ECONOMY.md).

## Currency and levels

- One currency, `Medals`, granted by `CurrencyService` through `WalletKit` ([ECONOMY.md](ECONOMY.md)).
- A match pays once, at its end, through `RewardService`: 3, 5 or 8 Medals for playing at least 1, 3 or 5 turns, plus
  4 for a win, before boosts. There is no passive income.
- Quitting early keeps only a quarter of the payout. A cancelled match pays nothing.
- Account levels 1 to 100 (`LevelConfig.TotalXp`) unlock weapons and extra fuel. Each level also has a reward on the
  Level Rewards road, with a second VIP row ([ECONOMY.md](ECONOMY.md#account-xp-and-the-level-road)).
- Weapon levels, mastery stars and the collection level are in [WEAPONS.md](WEAPONS.md#upgrades).

## Tank classes

- `ClassesConfig` lists the tank types (Standard, Heavy, Scout, Sapper, Marksman). Each has base perks and per-level
  perks; `ClassService:Perk` returns a perk at the equipped class's current level.
- Perks: `HealthMul`, `MoveSpeedMul`, `FuelMul`, `DamageMul`, `BlastRadiusMul`, `AmmoAdd`.
- A tank is built from the equipped class when a match starts, so switching mid-match is refused. Bots get a class
  name but neutral perks.
- Class XP is granted to the class used (`GameConfig.Experience`), times the `XPBoost` tier (`BoostService`, which
  nothing sells). `ProgressionKit.Tracks` turns XP into levels from a cost curve.
- Unlocks: free, Medals, a lifetime stat, or a gamepass, granted through the earned shop.
- No screen sells or equips a class today: the earned shop lives only in the code-built Crates & Inventory window,
  which nothing opens ([UI.md](UI.md#rules)). So every player plays Standard, and class XP levels Standard (+1% health
  per level).

## Rank

`RankService` sums lifetime stats times weights (`GameConfig.Rank.PointsPerStat`) and places the total on the
threshold ladder. No screen shows rank; its only gate is Gold Paint at rank 6, in the earned shop.

## Earned shop

`ShopConfig` holds tank classes, paints, decals, trails and blast effects, and `ShopService:Buy` validates price and
requirement on the server. Like the classes, it is reachable only from the unused code-built window, and nothing draws
paints, decals or trails.

## Stats and leaderboards

- `Wins`, `MatchesPlayed`, `Kills`, `Deaths`, `DamageDealt`, `ShotsFired`, `ShotsHit` and `MedalsEarned` are saved under
  `Stats`; `PlayerStatsService` counts `WeaponUses` from `GameEvents.ShotFired`.
- `LeaderboardService` keeps all-time boards across servers for Medals (`TotalMedals`, which includes bought Medals),
  playtime, wins and kills. The lobby panel's tabs are Wins, Kills and Medals, plus the win-streak board
  ([UI.md](UI.md#leaderboards)).
- The player list (`leaderstats`, `LeaderstatsService`) shows Wins and Streak first (each column name starts with an
  emoji), then Medals and Time.

## Loop

Play -> Win or learn -> Earn Medals, XP and weapon XP -> Unlock a weapon or cosmetic -> Play again.

## Win streaks

- `WinStreak` counts consecutive won rounds and `BestWinStreak` keeps the record. `WinStreakService` owns both.
- A win adds 1 (in team modes, every member of the winning team who did not leave). A loss or draw resets it to 0. An
  abandoned round changes nothing. Practice rounds are ignored.
- The streak is zeroed when a round starts and restored plus one on a win, so leaving mid-round always counts as a
  loss. A Streak Save bought mid-round is added to the streak the round carries, so the settle does not overwrite it.
- Reaching a milestone in `WinStreakConfig.Milestones` pays Medals.
- **Streak Save.** Losing a streak of at least `Save.MinStreak` (2) stores it in `LostStreak` / `LostStreakUntil` and
  sends `StreakSaveOffer { streak, expiresAt }`. The authored `StreakSave` popup (`StreakSaveController`) offers it
  for ten minutes, for Medals (`RestoreStreakWithMedals`) or Robux, at the player's price step for today: each restore
  bought that day (`StreakSavesToday` on day `StreakSavesDay`) costs the next `Save.Steps` entry, and the server picks
  the product. A restore brings back the lost streak plus any wins since. An offer still running when the player
  reaches a lobby is sent again.
- The Leaderboards panel's Streak tab lists the top `BestWinStreak` values from an ordered store, refreshed on a timer.

## Quests

`QuestService` runs two `QuestKit` boards from `QuestConfig`:

| Board | Saved under | How it runs |
|---|---|---|
| Beginner | `Quests` | A chain of eight quests, one active at a time. The first (`b_play1`, 150 Medals) is the one the first match finishes; the lobby guide has it claimed and its Medals buy the guide's Skin Crate. `b_win1` pays 6. The last three pay a Universal, Rare and Epic Crate |
| Daily | `DailyQuests` | Five quests drawn from a pool each UTC day, the same for every player (`Day` and `Picks` inside the table record the draw) |

- Progress comes from `GameEvents`: matches played and won (a player who left counts for neither), damage to
  enemies, kills, shots, distinct weapons fired, and Medals earned in matches.
- Completed quests are claimed for Medals or a crate item. Where paid random items are restricted, an item pays
  `QuestConfig.NoRandomMedals` instead, since daily quests can be swapped for Medals.
- A reward that can't be granted at claim time stays in the board's `Pending` list and is retried on the next claim
  and on join (`QuestKit` `RetryPending`, which never runs twice at once, so a yielding handler can't pay twice).
- An unfinished daily quest can be swapped for one not in today's set for the board's `skipCost` (30 Medals,
  `SkipQuest`). No board sells a quest finished. The lobby guide's last step claims any completed Beginner quest left
  unclaimed.
- Once every daily quest is claimed, `DailyResetCost` Medals swap in a fresh set for the rest of the day
  (`ResetDailyQuests {}`), preferring quests that were not in the last set.
- Admins test the boards with `/quests complete|claim|reset [daily|beginner]`: finish every active quest without
  claiming it, claim them all for free, or start the board over (daily draws a new set).
- The Quests panel (`QuestController`, [UI.md](UI.md#quests)) shows both boards and the time to the daily reset.
