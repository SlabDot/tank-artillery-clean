# Weapons

How the arsenal works: unlocks, damage, upgrades, the shot protocol, what every weapon does, weapon hands and the
special objects in the air. Numbers live in `WeaponConfig` and the Weapons section of [BALANCE.md](BALANCE.md#weapons);
design intent in [GAME_PLAN.md](GAME_PLAN.md).

## Arsenal and unlocks

- There are 36 weapons: 31 unlocked by level (Variety at 15, which the Starter Pack also gives early) and 5 War weapons. New ones go in `WeaponConfig.Order`.
- A level weapon unlocks when the account level (`PlayerLevel.FromXp` of the saved `Xp`) reaches its `unlockLevel`.
  Five weapons are available from level 1.
- A weapon can also be owned, saved in `OwnedWeapons { [weaponId] = true }`, whatever the level:
  - the Weapons Crate (Medals) rolls the 31 free weapons and saves a new one;
  - the Victory Crate holds Popcorn Party, and the Starter Pack holds Variety (an Epic that unlocks at level 15 and
    drops from the free crates, so the pack only gives it early);
  - War weapons (`paid = true`: Steel Stampede, Warthog Run, Bunker Buster, Doomsday, Skybreaker) are never unlocked by
    level. They come from the War Crate (Robux), the VIP road (Warthog Run at 60, Steel Stampede at 85), or a direct
    buy for accounts that can't open crates. A duplicate pays Medals.
- `Modules/Weapons/Arsenal` (`ForPlayer`, `Has`) is the one list of what a player has: level weapons plus every owned
  weapon.
- A tank brings Pop Shot (unlimited) and a hand of three limited weapons from that list, each with its weapon's `ammo`
  in shots (see [Weapon hands](#weapon-hands)). The tank's `ammo` table holds only the current hand. Nothing about it
  is saved.
- Rarity (Common, Uncommon, Rare, Epic, Legendary, Mythic) is a label and a colour (`WeaponConfig.Rarities`). It does
  not change behaviour.
- `ArenaService` sends `ArsenalSnapshot { level, xp, unlocked = { weaponId } }` when a player's data loads, whenever
  their level or owned weapons change, and on `RequestArsenal` (PacketGuard, 1 s). The in-match picker shows what the
  tank's `ammo` table holds.
- The server refuses a `FireShot` for a weapon the tank does not hold (`UnknownWeapon`) or has no shot left of
  (`OutOfAmmo`).

### Class perks

The server applies class perks, though no screen lets a player change class today
([PROGRESSION.md](PROGRESSION.md#tank-classes)).

- `BlastRadiusMul` (Sapper) scales every blast radius, crater, pull radius, cone range and ring. `DamageMul`
  (Marksman) scales every hit.
- `AmmoAdd` (Sapper) adds shots to each hand card whose weapon has a base `ammo` of at least
  `WeaponConfig.PerkAmmoMinBase` (2), so a 1-shot Mythic stays at one. The rule lives in `DraftService`.

## Damage

Each weapon has `damage` (the designer's A) and `maxDamage` (B). Damage takes a tank's armor first, then its health;
armor refills every third full round (`TankConfig.ArmorRefreshRounds`; a stage's `armorRegen` changes the interval) and
never once Sudden Death has begun (`RoundConfig.SuddenDeath`).

- A round blast deals A at its centre, falling off linearly to `EdgeDamageFraction` (30%) at its edge.
- The tank a shell directly hits takes B, with no falloff. That is the "perfect hit".
- A weapon that makes several blasts gives each blast a `share` of A and B (`tune.*Share`). For example Triple Scoop's
  three scoops each deal a third, so all three on one tank add up to one full hit.
- Some weapons move a blast from A toward B with a bonus instead of a direct hit: Donut Dash by roll speed, Spring
  Chicken by bounce count.
- A shell that reaches a tank blasts where it touches the hull. Its hit radius reaches above the roof, so the blast
  point is moved down onto the hull instead of bursting in the air over it. A plain shell that leaves the side of the map
  makes no blast; a roller or wheel that runs off an edge blasts at the edge, and marker and ring weapons still act
  on any of their spots inside the map.
- Special shapes: a cone (Dragon Sneeze) deals B at its strongest point and A at its edge. Spooky Surprise's moving
  ring edge hits each tank once, as a single-target hit timed to when the edge reaches it, B at the hollow down to A at
  the outer edge. A single-target hit (Unicorn Dart's pierce, Zap Bug's chain, Yo-Yo's contact hits) hits only its
  tank.
- A marker weapon (Duck Drop, Space Snacks, Warthog Run) also makes a harmless radius-0 blast where its marker lands,
  carrying `fx.marks` (`{ x, secondsUntilHit }` per target or strip) so clients can show the targets until the strikes
  land.
- A and B are the level 1 numbers. Weapon levels scale both through `WeaponUpgradeConfig.Stats`.

## Upgrades

- Each weapon has a level from 1 to `WeaponUpgradeConfig.MaxLevel` (4), saved in `WeaponLevels { [weaponId] = level }`;
  a missing entry is level 1.
- A weapon earns 1 XP per point of damage it deals to an enemy tank, bots included, saved in
  `WeaponXp { [weaponId] = xp }`. Hits on yourself or a teammate earn nothing, and so does any practice match (Training
  Camp, campaign and daily stages, custom games). `TurnService` fires `GameEvents.WeaponDamage(attacker, weaponId,
  damage)` and `WeaponUpgradeService` adds it.
- A level is reached by total XP (`Levels[n].xp`: 500, 6,000, 18,000), the same for every weapon, but only applied when
  the player presses UPGRADE on the lobby's Weapons panel ([BALANCE.md](BALANCE.md#weapon-upgrades-weaponupgradeconfig)).
- `WeaponUpgradeConfig.Stats` gives the designer's damage, blast and spread at each level. `Shared/Util/Data/WeaponLevel`
  (used by the server and the Weapons panel) turns level n into ratios over level 1: damage multiplies A and B, blast
  multiplies radius and crater, and spread multiplies the tune value named by `spreadKey` (Triple Scoop's `spread`,
  Kitty Litter's `spreadSpeed`, Dragon Sneeze's `halfAngle`, Porcu-Pop's `range`, Zippy Zipper's `step`, the
  `spacing` of Duck Drop, Cookie Crumble, Space Snacks and Warthog Run, Crayon Rain's `spread`).
- `ArenaService` copies the saved levels into the tank when the match is built and `TurnService` applies them per shot,
  so an upgrade made during a match counts from the next one.
- In a Beginner match, or any match with a player below account level 10, every tank fights at weapon level 1
  (`RoundConfig.WeaponLevelCapBelowLevel`; `ArenaService` sets the arena's `baseWeapons`). Stars and trails still show.
- A level can also be bought with Robux instead of XP (`Levels[n].product`: `WeaponUpgrade2/3/4`, 399 / 899 / 1,499 R$),
  from the SKIP button on the Weapons panel. The client sends `PromptProduct { kind = "weaponUpgrade", weaponId }`;
  `MonetizationService` checks `WeaponUpgradeService:NextLevel`, saves the weapon in `PendingWeaponUpgrade`, then
  prompts. The receipt applies one level to that weapon (`GrantPaidLevel`); if it can no longer level (maxed meanwhile),
  the Robux price comes back as Medals. This sells power, at the designer's request.
- `WeaponUpgradeService` owns the saved levels. On `UpgradeWeapon { weaponId }` it checks the weapon exists, the data is
  loaded, the player has the weapon (`Arsenal.Has`: unlocked by level or owned), is below max and has the XP for the
  next level, then writes the level. Upgrading costs nothing. A 0.5 s per-player gap stops a double click upgrading
  twice. It replies `UpgradeResult { ok, weaponId, level?, reason? }` and re-sends `WeaponLevels { levels, xp }`.
- `WeaponLevels` is pushed when data loads (again after 3 s and 10 s, since there is no request packet), after every
  upgrade attempt, and at the end of any round in which the player's weapons gained XP. On the client
  `WeaponLevelsController` stores it (`GetLevel`, `GetXp`, `GetAll`, `Changed`).
- Lobby UI: the Weapons panel (`WeaponsPanelController`, [UI.md](UI.md#weapons-panel)) lists every weapon with its
  level or unlock level and is where a weapon is upgraded: its stats with the next level's gain, the level track, and
  the XP row with SKIP, which turns into the UPGRADE button once the weapon is ready.

### Mastery stars

- Every weapon has three stars, shown on its card and beside its name. `WeaponMasteryService` counts each weapon's
  damage and kills on enemy tanks (`GameEvents.WeaponDamage`'s fourth argument says the hit destroyed the tank) in
  `WeaponMastery`, and its shots from `WeaponUses`.
- A star needs its two tasks (`MasteryConfig.Stars`, [BALANCE.md](BALANCE.md#weapon-mastery-masteryconfig)) and the
  weapon at the star's level. The player claims it from the MASTERY popup (`LobbyMastery`, `ClaimMastery { weaponId }`);
  it is saved in `WeaponStars` and pays its reward.
- Stars add no power: `ArenaService` copies them into the tank and the shot carries `weaponStars`, which `FxShells`
  draws as a gold, rainbow or flame streak behind every shell.
- `ProgressHintController` nudges the player once when a star is ready to claim, or when its tasks are done but the
  weapon level is missing ([UI.md](UI.md#toasts)).

### Collection level

`CollectionRewardService` scores everything owned (`CollectionConfig.Points`) into a level with a reward each, claimed
in order from the COLLECTION popup (`LobbyCollection`, `ClaimCollection {}`). Numbers:
[BALANCE.md](BALANCE.md#collection-level-collectionconfig).

## Shot protocol

The server simulates the whole shot the moment it is fired, then replays it for real. Clients only draw what they are
sent.

1. `ShotPlan.Build` runs the weapon's behaviour on copies of the ground and tanks (`PlanCore`). A behaviour launches
   projectiles and schedules blasts, pulls and follow-ups on a small event clock. Each blast is applied to the copies at
   its own time, so later projectiles see earlier craters. A shell whose ground was dug away, or whose target tank
   died, before it arrived flies on.
2. `ShotFired` goes out once:

   ```
   { userId, weaponId, weaponLevel, weaponStars, angle, power, ammo,
     samples, flightSeconds, impact,          -- the first projectile, for older readers
     projectiles = { { samples, flightSeconds, delay, kind, variant } },
     duration, blasts }
   ```

   - `samples` are arena-local `{ x, y }` points `SimStep * SampleEvery` seconds apart, so a path lasts exactly
     `(#samples - 1) * Ballistics.SampleSeconds`. `delay` is seconds after the shot starts.
   - `kind` tells clients how to draw it: `Shell`, `Pellet`, `Petal`, `Quill`, `Dart`, `Drop`, `Crayon`, `Marker`,
     `Bubble`, `Goo`, `Gum`, `Bug`, `Ghost`, `Roll`, `Skim`, `Wheel`, `Burrow`, `Bore`, `Mine`, `Pod`, `Seed`, `Cone`.
   - `Burrow` and `Bore` paths (Dirt Shark, Piggy Plunge) also trace a tunnel. The heightmap has no caves, so the tunnel
     is drawn by clients only and the server leaves the ground above it intact.
   - A path whose first and last points are equal is something resting in place (a pod opening, goo, a mine).
     `variant` (optional number) tells siblings apart, such as a scoop's flavour or a wheel's colour.
3. `TurnService` replays the timeline. Each blast is applied to the real arena by the same `BlastOps.Apply` the planner
   used, so the final ground is exactly what was simulated, and one `BlastResolved` is sent per blast in time order:

   ```
   { x, y, crater, radius, first, last, slice, hits, tanks,
     userId, weaponId, index, count, final, shape, mound, fx }
   ```

   - `final` is true on the last blast of the shot; the client ends the shot there.
   - `shape` is `Circle`, `Ring`, `Cone` or `Single`.
   - `fx` carries drawing hints only: `ring = { inner, outer, seconds }`, `cone = { x, y, angle, range, half, rays }`
     (`rays` is where each ray of fire stopped, `{ x, y, grounded }` from one edge of the cone to the other),
     `chain = { x1, y1, x2, y2 }`, `stuck = userId`, `pull = { x, radius }`, `bubble`, `quill`, `roots` (true),
     `charge` (1 front, 2 rear), and per-weapon keys such as `zap`, `bounces`, `stomp`, `tooth`, `wheel`, `yoyo`,
     `spook`, `crayon` / `colour` and `markWidth`.
4. A pull (Bubblegum Boom) moves tanks without a blast; each moved tank is sent as a `TankUpdate`.
5. `Turn.ResolveSeconds` after the last blast the next turn starts.

- Every shot makes at least one blast, so `final` always arrives: a shot that made none (it left the map or was
  swallowed) gets a harmless one of radius 0, which clients do not draw.
- Planning is capped at `MaxShotSeconds` and `MaxBlasts`. Each replay step runs in `pcall`, and the replay stops as soon
  as the round ends, so a shooter leaving mid-shot or a failing blast cannot stall a round.
- Heights always stay inside `ArenaConfig.MinHeight` / `MaxHeight`.

### Code

| Where | What |
|---|---|
| `Shared/Config/Weapons/WeaponConfig` | Weapons, rarities, shared physics knobs, client effect timings |
| `Shared/Util/Match/Ballistics` | `Fly`: deterministic flight from any point and velocity, with wind and gravity scales, apex stop, distance cap, proximity radius, pierce skip lists |
| `ServerScriptService/Modules/Weapons/PlanCore` | Event clock, projectile records, landing re-checks, blast building |
| `.../Weapons/BlastOps` | Carve, mound, tunnel carves, settle tanks, damage shapes, pulls. Used by both planning and replay |
| `.../Weapons/GroundMotion` | Rolling, skimming along or under the surface, waiting in place |
| `.../Weapons/Behaviors/<Behavior>` | One module per behaviour, `return function(ctx)`; `ShotPlan` registers every module in the folder by name |
| `.../Weapons/ShotPlan` | `Build`: runs the weapon's behaviour |
| `.../Weapons/Arsenal` | Level, unlocked and owned weapons, `Has`, `ForPlayer`, the snapshot |
| `Services/Match/Round/DraftService` | Hands, per-hand ammo with the class perk rule (`usesFor`) |
| `Controllers/Arena/Match/ArenaController` | Camera follows the earliest projectile still moving (`shellFocus`); the shot ends on `final` |
| `Controllers/Arena/View/ArenaArsenal` | Unlocked set, rarity order, Q/E cycling that skips empty weapons |
| `Controllers/Arena/Hud/HudWeapons` | Weapon cell and the scrollable picker, grouped by rarity |
| `Controllers/Arena/Fx/FxShells`, `FxWeapons` | Projectile looks by kind; drawing hints shared by a behaviour |
| `Controllers/Arena/Fx/Weapons/<WeaponId>` | Optional per-weapon look (types in `FxKitTypes`, loaded by `FxWeaponKits`): `Look` per projectile (model, built body, tint, scale, trail), `Ride` per-frame effects, `Blast` extra drawing, `Quiet` to replace the default explosion. Authored effects live in `Assets` ([WORLD.md](WORLD.md#weapon-models-and-effects)). Any weapon with a kit or an authored `ImpactFx` gets the generic explosion only as a small accent (`Fx.Blast.OwnFxAccent`); the default weapon keeps it full |
| `Controllers/Arena/Fx/FxDraw` | Drawing helpers shared by the kits |
| `Controllers/Arena/Fx/FxTunnels` | Visual tunnels in front of the ground's face (`Fx.Tunnel.Z`), grown by the Dirt Shark and Piggy Plunge kits as they travel; trimmed below the surface again after every blast, cleared when the arena or range stage resets |
| `Controllers/Arena/Fx/FxFlame` | Dragon Sneeze (called from its kit): the wind-up glow at the barrel, then green vapour along every ray of the cone and orange embers |

## Weapon preview range

Picking a weapon, an explosion, an emote or a tank skin in the Weapons panel shows a little dirt range on a floating
meadow island far out past the lobby, seen through the panel's LIVE PREVIEW window, where your tank (equipped skin)
fires that weapon at a dummy tank on a loop. Nothing on the client decides the shot. The authored range is in
[WORLD.md](WORLD.md#weapon-range).

1. `WeaponRangeController` sends `RequestWeaponPreview { weaponId }`. Locked weapons can be previewed too, since nothing
   is granted.
2. `WeaponPreviewService` (rate-limited by `PacketGuard`) builds the fixed strip from `WeaponRangeConfig`: a flat
   `GroundHeight` with `Bumps`, the shooter at `ShooterX`, the dummy at the weapon's `Setups[id].targetX` or `TargetX`
   with full health and armor (plus `Setups[id].extras` dummies, ids counting down from `TargetId`, for weapons whose
   trick needs more tanks: a chain, a pierce row, a pull, a ring), `Wind`, and no field objects.
3. It searches elevations and powers like the practice bot, and keeps the shot that best shows the weapon: damage on the
   dummy plus a score per stage of its trick (extra projectiles, bounces, real blasts), without self-damage, preferring
   flatter arcs and staying on the drawn strip. It runs `ShotPlan.Build` on throwaway copies and replays the ops with
   `BlastOps` on further copies, exactly as `TurnService` does, without touching any match state.
4. It replies on `WeaponPreview` with the timeline: `{ weaponId, level, shooterId, targetId, heights, tanks, shot,
   events, duration }`. `shot` is a `ShotFired` payload; each event is `{ at, blast }` (a `BlastResolved` payload) or
   `{ at, tanks }` (a pull). Results are cached per weapon and level (the player's saved weapon level) for the server's
   life; concurrent requests for the same key wait for one build. Nothing is saved and no per-player state is kept.
5. The client loops it: the ground refills, the turret swings from `RestAngle` to the shot's angle, then
   `ProjectileFxController:PlayShot` and timed `PlayBlast` calls play the real projectile, blast, damage-number and
   sound code on the range. `BeginStage` points `FxArena` at the range's origin and heights and gives it its own
   folders; arena packets are ignored meanwhile, and a match starting takes the effects back.
6. The dummy knocks back, flashes and, if the shot kills it, blows up. The camera frames the whole path and every blast
   into the panel's `range_window` (or `ClearRegion` without one).
7. While the camera is on the range, the lobby's `Lighting/DepthOfField` (tuned for the close lobby camera) follows the
   strip so the range is sharp; its values are restored exactly when the camera cuts home, when a match cuts away, or
   if the controller stops.

| Where | What |
|---|---|
| `Shared/Config/Weapons/WeaponRangeConfig` | Strip, ids, shot search, loop timing, framing, dummy reactions, ground look |
| `Services/Match/Round/WeaponPreviewService` | Shot search, plan and replay, timeline cache |
| `Controllers/Lobby/World/WeaponRangeController` | Stage, tanks, loop, camera cut (behind the window's doors) and framing: `Show(panel, weaponId, window?)` (the shot framed into `window`'s on-screen rectangle, else `ClearRegion`), `ShowExplosion(panel, explosionId, window?)` (the default weapon's shot; where it lands, only that explosion goes off and the dummy is destroyed, with no blast of its own), `ShowEmote(panel, stickerId, window?)` (the sticker pops over your tank on a loop), `ShowTank(who, skinId, frame?)` (the TANKS showcase), `Hide(panel)`, `Available()` |
| `Controllers/Lobby/World/RangeGround` | The strip in an arena vector ground's look (`GroundStyle`): strata, grass lip, scallops, tufts, scorched crust in craters; digs and refills |
| `Controllers/Arena/Match/ProjectileFxController` | `BeginStage`, `PlayShot`, `PlayBlast`, `UpdateTank`, `EndStage` |

## Weapons

"Share" is the fraction of A and B each blast deals. Numbers are in [BALANCE.md](BALANCE.md#weapons-weaponconfig).

| Weapon | Level | Rarity | Ammo | A / B | What it does |
|---|---|---|---|---|---|
| Pop Shot | 0 | Common | unlimited | 40 / 48 | One shell, one blast. The default weapon. Looks: red rocket with a golden spark trail; an orange puff with five yellow stars and brown smoke. |
| Triple Scoop | 0 | Common | 6 | 51 / 66 | Three shells at once, 4 degrees apart, a third each. Each is one flavour (strawberry, vanilla, chocolate, sent as the projectile variant and as `fx.flavour` on its blast) with its own pastel streak, and bursts into a creamy splat with wafer crumbs instead of a fireball. |
| Tick-Tock | 0 | Common | 6 | 48 / 52 | On landing it hops once (12 studs/s up), then rolls under gravity along the slope; it blows 1.5 s after first touching the ground. Touching a tank sets it off at once. Snooze: if the fuse runs out at the bottom of a dip (the ground at least 1 stud higher 5 studs to each side of where it stopped, `snoozeDepth` / `snoozeReach`), the blast is 1.15x as wide (`snoozeRadiusMul`). Not on a tank touch or off the map edge. |
| Donut Dash | 0 | Uncommon | 5 | 40 / 46 | Rolls like a wheel after landing until it touches a tank or 2 s pass (it does not stop early). Its blast moves from A to B with its fastest roll speed. |
| Yo-Yo | 0 | Uncommon | 5 | 48 / 57 | Lands and rolls 30 studs along the ground in its travel direction, then back along the same path, and is gone. It passes through tanks: each tank it touches except its shooter (teammates too) takes a single-target contact hit of half A on the way out and again on the way back. No blast and no crater; a direct landing on a tank is one contact hit. Walk the dog: if the out leg touched no tank, the return (which retraces the same ground, so it could not either) rolls on past the landing spot by the same 30 studs and back to it, and its contact hits deal 1.5x (`missBonus`, 0.75 A). |
| Dragon Sneeze | 12 | Uncommon | 5 | 56 / 70 | No flight. A big dragon head (13 studs, `WeaponModels/DragonSneeze`) appears at the barrel, rears back as it breathes in for 0.25 s (`Visuals.ConeSeconds`), then lunges and sneezes a cone of fire and embers (`Fx.Flame` colours), 22 degrees each side, strongest up close. Power sets its reach, from 40% of 34 studs at the lowest power to the full 34. The ground stops it (7 rays): a tank is only hit if the line from the barrel to its hull is clear. No crater and no burning ground. Never hurts its shooter. |
| Bubble Trouble | 16 | Rare | 4 | 46 / 54 | Float. Flies a slightly slow arc (0.8x speed), then hovers as a big bubble 3 studs above where it landed (over the hull if it hit a tank). If an enemy is within 16 studs it pops after 0.6 s of arming, otherwise when its 2.5 s timer runs out. The pop is a full round blast that never digs (effect None). |
| Popcorn Party | 24 | Uncommon | 5 | 50 / 65 | Five golden kernels 0.2 s apart on the same aim, a fifth each, each popping into an oversized white popcorn puff. Later kernels fall into the earlier craters. Extra butter: a kernel landing within 3 studs (`stackRadius`) of an earlier kernel's landing deals 15% more (`stackBonus`); on a steady aim that is every kernel after the first, so a full volley adds up to 1.12x A or B. |
| Sprout Scout | 28 | Rare | 4 | 34 / 36 | Mound. Plants itself for 0.5 s, then raises a 16-stud mound where it landed, with a small blast. Tanks on the mound ride up with it. |
| Bloom Boom | 32 | Rare | 4 | 60 / 72 | Bloom. Lands, sits open for 0.6 s, then throws four petals over an 80-degree fan, 35% each: two left and two right, the outer pair landing about twice as far as the inner pair. |
| Knock Knock | 36 | Rare | 4 | 54 / 62 | Breach. The orange front charge blows at 35%; the blue rear charge waits 0.35 s in the hole, then carries on from the same point with the same speed and blows deeper at 65%. Who's there: if the front charge hit a tank directly, the rear charge blows at 75% (`directBonus` 0.1). |
| Porcu-Pop | 40 | Rare | 4 | 64 / 80 | Quills. No blast and no crater. Landing on a tank pokes only that tank at 75% of A. Then eight straight quills (36 studs, no gravity or wind) fan over 160 degrees around the outward normal of what it struck: off the slope, or away from the hull's centre. A quill that hits a tank pokes only that tank at 35%; each tank takes at most one quill, and the tank it landed on is skipped. |
| Zippy Zipper | 44 | Rare | 4 | 60 / 72 | A slider races along the surface in the travel direction; five 30% blasts go off on a timer at fixed spots 7 studs apart, 0.18 s apart, even past a tank that stopped the slider. Its craters are half size (`notchMul` 0.5), shallow notches. |
| Pencil Pop | 48 | Epic | 3 | 74 / 80 | 1.45x speed, 0.4x wind, 5-stud splash, 3-stud chip. Sharp pencil: a direct tank hit fired at 75% power or more (`powerBonusFrom`, a fraction of `TankConfig.PowerMax`) deals 15% more (`powerBonus`). No fireball: a white cross flash, a graphite dot and pencil shavings. |
| Goo Boo | 52 | Rare | 4 | 54 / 57 | Sticky. Flattens into a blob where it lands, pulses twice over 1.2 s, then bursts. Stuck to a tank, it bursts as a direct hit wherever that tank is by then. |
| Dirt Shark | 56 | Epic | 3 | 62 / 66 | Dives in where it lands and swims level, 3.5 studs under the landing point, up to 30 studs in its travel direction. It erupts under the first tank other than its shooter it passes (direct, teammates too), where the ground drops away above it, or at the end. The ground above stays whole: a fin and a ridge of dirt ride the surface over it while clients draw the shark in a tunnel 1.5 studs in radius growing behind it in the ground's cross-section (`FxTunnels`); only the eruption leaves a crater. |
| Bubblegum Boom | 60 | Rare | 4 | 52 / 60 | Pull. On landing it inflates into a gum dome and pulls every tank within 38 studs up to 12 studs toward it (its shooter too), then pops 0.7 s later. |
| Duck Drop | 64 | Epic | 3 | 60 / 75 | A rubber-duck marker lands without exploding and shows five target rings 9 studs apart. 0.5 s later five ducks on parachutes drift down together from 40 studs above the ground at a steady 13 studs/s (`fallSpeed`, no gravity) and splash on their first touch, 40% each, small crater. The ducks drift with 0.3x the wind (`windMul`) while they fall; the planner flies each one ahead of time, so the target rings stand where the ducks will really come down (a duck blown off the map shows no ring). |
| Spring Chicken | 68 | Epic | 3 | 68 / 80 | Bounces off the slope (70% speed kept; a bounce under 30 studs/s stops it) and explodes on its third ground touch or on a tank. Each bounce before that moves the blast half of the way from A to B. |
| Cookie Crumble | 72 | Epic | 3 | 60 / 68 | Mines. Snaps into four cookie wedges that hop 10 studs apart around where it lands. A wedge goes off after 0.3 s if an enemy is within 9 studs of it, otherwise after 1.6 s. 30% each, half-size craters; a wedge that hits a tank mid-hop blows at once with a full-size crater. |
| Unicorn Dart | 76 | Legendary | 2 | 68 / 80 | Flies through up to three tanks, dealing 75% of B to each with a prismatic star flash; the third tank stops it. Terrain stops it with no blast, no crater and no damage. |
| Kitty Litter | 78 | Legendary | 2 | 72 / 84 | At the top of its arc the capsule opens without exploding and drops seven pastel pellets almost straight down: each keeps 15% (`carry`) of the capsule's sideways speed plus a 3 studs/s step apart (`spreadSpeed`), a fifth each. Each pellet makes a small dusty paw-shaped burst (`fx.pellet`). If the capsule lands before its apex, it blows whole. |
| Puppy Patrol | 80 | Legendary | 2 | 56 / 67 | On the way down, the first time an enemy below comes within 40 studs (`sniffRange`) it changes its sideways speed by up to 10 studs/s toward that enemy, once. The projectile's variant is the sample where it turns, so clients perk its ears and light its nose there. |
| Wheelie Trio | 83 | Epic | 3 | 63 / 75 | Where it lands, an orange wheel drives left and a cyan wheel right along the ground for 1.2 s; a purple wheel waits 0.4 s, then drives the same way in the shot direction. Each stops at a tank and blasts for a third. A direct carrier hit is one full blast. |
| Stomp Stack | 86 | Epic | 3 | 64 / 76 | Four 30% blasts, each 7 studs deeper than the last, 0.22 s apart, as the stack sinks. Craters are 0.55 size (`shaftMul`), so they stack into a narrow shaft. |
| Crayon Rain | 89 | Epic | 3 | 72 / 84 | The impact deals A even on a tank and leaves a tiny crater (30%). A direct tank hit draws a rainbow scribble above the hit, then rains five rainbow crayons over 20 studs around that spot, 5% each with half the radius and a tiny crater. The rain is wild: the server rolls each crayon up to `scatter` 6 studs off its even spot and up to `scatterDelay` 0.3 s late, and clients only draw the paths it sends. |
| Zap Bug | 92 | Legendary | 2 | 65 / 77 | Only a tank hit counts: the tank it hits takes B as a single-target zap (no crater), and if that tank is an enemy, 0.25 s later a zap of 60% of A arcs to the nearest other enemy within 60 studs. On the ground it fizzles: no blast, no crater, no damage. |
| Piggy Plunge | 95 | Legendary | 2 | 70 / 80 | After landing it drills on up to 36 studs in a straight line at its incoming angle, then blasts at the end. The ground above stays whole: clients draw a tunnel 2.6 studs in radius (`boreRadius`) growing behind the piggy, shown drilling in the ground's cross-section and throwing dirt chips back (`FxTunnels`); only the blast leaves a crater. It blows early where it breaks out of the ground or on a tank (direct). A direct landing on a tank blows at once. |
| Space Snacks | 98 | Mythic | 1 | 88 / 96 | A snack-UFO marker marks three strips 16 studs apart. Then a pair of glowing snack meteors (5 studs apart) hits the strips in turn in the direction the marker flew (left to right when fired right, right to left when fired left: `followShot`; the slant follows too), 0.95 s apart (the two 0.2 s apart), 45% each; each meteor slants in from behind as it falls. Violet puff with orange cracker bits, small crater. |
| Spooky Surprise | 100 | Mythic | 1 | 80 / 92 | A ghost lantern lands and opens into a hollow ring whose edge sweeps from 10 to 46 studs in 1.2 s, ghost faces riding it. Each tank is hit when the edge reaches it (single-target hits), B at the inner edge down to A at the outer; tanks within 10 studs of the centre are untouched and nothing behind the edge hurts. No crater. |
| Variety | 15 (Starter Pack early) | Epic | 4 | 50 / 60 | Each shot is one of four moody balls, picked at random with equal weight (`redWeight`..`blueWeight`); the pick (`variant` 1-4, 5-8 inside a party volley) rides on every projectile and blast. **Red** grins and chomps: it lands with a full blast, then hops (`redHopHeight` 7, up to `redHopReach` 12 studs, from where it landed so it clears its own crater) toward the nearest enemy and chomps again, `redBites` 3 in all, later bites at `redHopShare` 0.45 and `redHopRadius` 0.75; a bite on a tank is `redBite` 1 x B and ends it. **Yellow** is happy and touches the ground `yellowBounces` 3 times, each bounce turning `yellowSteer` 0.5 of the way to a `yellowHopSpeed` 26 hop at the nearest enemy (one that flew past hops back), leaving a smiley pop (`yellowPopShare` 0.15, `yellowPopRadius` 0.55); the last touch is the real blast, up to B for every bounce. **Pink** cries all the way down: from `pinkTearStart` 0.35 s a tear drips every `pinkTearEvery` 0.22 s (up to `pinkTears` 5, only while `pinkTearHeight` 6 studs up), each falling (`pinkTearDrop` 4, keeping `pinkTearCarry` 0.15 of the ball's speed) to a small splash (`pinkTearShare` 0.14, radius x0.45); the ball lands with a wide splash (`pinkSplashShare` 0.8, radius x1.3). **Blue** is angry: it lands and charges along the ground at the nearest enemy (at least `blueChargeSpeed` 22, for `blueFuse` 1 s), blowing hotter the faster it went (B at `blueFullSpeed` 40) and wider the further it charged (up to +`blueRage` 50% at `blueRageDistance` 30); ramming a tank shoves it `blueShove` 8 studs back. **Party pack** at upgrade level 4 (`partyLevel`): every shot is all four at once, in a random order 0.08 s apart (`partyStagger`), each up to 14 degrees (`partySpread`) and 12% power (`partyPower`) off the aim, every blast at 40% (`partyShare`). The planner keeps each ball's look on its own hops, rolls and blasts (`PlanCore` events restore the `variant` they were scheduled under). Models `Assets/WeaponModels/Variety_Red`..`_Blue`, face to the camera, and `Variety` (all four on a carousel) for the showcase; kit `Fx/Weapons/Variety`. The weapon preview fires the party pack and then each ball (`WeaponPreviewService` sends one timeline per look) |

War weapons (`paid`, never unlocked by level) reuse level behaviours with heavier numbers:

| Weapon | Rarity | Ammo | A / B | What it does |
|---|---|---|---|---|
| Steel Stampede | Epic | 1 | 72 / 90 | Zipper: the deployment shell lands and its lid flips off; three mini tanks charge out along the surface (the lead is the slider, two escorts follow) with the camera riding along; five 30% blasts go off 6 studs apart, 0.26 s apart, as the lead reaches each one, each playing the authored `ImpactFx/SteelStampede` burst. The herd cannot climb: it stops before the first 6-stud stretch whose ground (as it was before the first blast) rises more steeply than 1 (`maxClimb`, 45 degrees), and the blasts beyond are skipped. |
| Warthog Run | Epic | 1 | 80 / 95 | Drops: a red flare lands burning (the authored `WeaponFx/WarthogFlare`, held until the bombs arrive) and paints red targeting lasers on five spots; the jet swoops in from the shooter's side, 1.2 s after the flare lands crosses the first spot and releases five bombs one by one (0.18 s apart, `dropGap`) from 58 studs up, 10 studs apart, 35% each, in the direction the flare flew, each with a burst of gun tracers stitching the ground, then climbs away, with the camera framing the whole run; each bomb plays the authored `ImpactFx/WarthogRun` explosion. |
| Bunker Buster | Legendary | 1 | 90 / 96 | Breach: the drill flies spinning on a flame trail and the camera closes in; a 30% blast opens the ground; the second charge grinds in the hole for 0.6 s (dirt, sparks and shaking that build up), then punches on through at 70% (3/4 the radius if the first charge only struck open ground: when the ground before the first blast nowhere stood 5 studs (`coverMin`, about a hull's height) above the first impact between the two impacts, `openRadiusMul` 0.75; never after a direct tank hit) in an underground eruption of fire and rock (the authored `WeaponFx/BunkerBusterEruption`, with rocks, sparks and a ring drawn on top). |
| Doomsday | Legendary | 1 | 92 / 100 | Impact: one blast that hurts out to 18 studs and digs a 24-stud crater, 0.9x speed, 1.5x wind (`windMul`), so it takes a careful read of the wind. It falls trailing fire and beeping faster, the camera leans in, then a flash, a shockwave and the authored `ImpactFx/Doomsday` blast the camera pulls back to show. |
| Skybreaker | Mythic | 1 | 92 / 100 | Waves (one strike): the beacon drone lands and hovers; a giant satellite (96 studs across) drops into view high in the sky, 55 studs over the strike's start, unfolds its panels and charges (rings close in on the strike zone); then its laser snaps down and one huge strike lands with it, 58 studs up, with the whole damage, boring a shaft 30 studs deep and about 14 wide (radius 7) under the crater; the laser stays planted in the hole for 2.5 s, sinking down the shaft with sparks, before thinning out (radius 14, crater 12) under the authored laser (`WeaponFx/SkybreakerBeam`, stretched from the satellite to the ground, drawn 2.6x thick), and the satellite lifts away. The camera pulls out to 320 studs wide to show the satellite. |

"Enemy" means any other tank in free for all, and the other team in team modes. Blasts, pulls and rings still hurt
teammates and the shooter, as every blast does.

## Weapon hands

- `DraftService` deals every tank (bots too) a hand when the round starts and again at the start of every
  `DraftConfig.TurnsPerHand` (3) of its turns. A hand is `Choices` (3) different limited weapons from the tank's
  arsenal, each equally likely, each with its weapon's `ammo` in shots (plus the Sapper's `AmmoAdd`). A new hand takes
  back whatever is left of the old one. Pop Shot is always available.
- Reroll swaps the hand while no card has been fired and the hand window is open. A Tank Club member's free rerolls
  (`SubscriptionConfig.DailyRerolls` a day) come first; then it costs Medals, `RerollCost` (1) for the round's first
  and `RerollCostStep` (1) more for each after (1, 2, 3...). A second button sells the same reroll for 5 Robux at any time
  (dev product `DraftReroll`).
- All Weapons (once the tank has finished `AllAfterTurns` (6) turns) replaces the hand with `UsesPerCard` (1) shot of
  every limited weapon the player has, for the rest of that hand. It is sold for 15 Robux only (dev product
  `DraftAllWeapons`), never for Medals, once per hand.
- Where `RandomItemPolicy` bars paid random items, Medal and Robux rerolls are refused and their buttons hide; the
  Club's free rerolls and All Weapons (a fixed set) are not.
- The hand window stays `Seconds` (8). Clicking a card only closes it; the cards are usable at once. A Robux reroll or
  All Weapons is delivered when the receipt arrives, reopening the hand with a fresh `Seconds` if the window ran out
  during the purchase; if it can no longer apply (a card was fired, a new hand came), the player gets the Robux price
  back as Medals.
- Packets: `DraftOffer` (server to client `{ choices, rerollCost, canReroll, freeRerolls, allOpen, endsAt, picked? }`;
  empty `choices` closes it, `picked` is a weapon id or `"All"`), `DraftPick { weaponId }` and `DraftReroll {}`. The
  Robux buys go through `PromptProduct { kind = "draft", action = ... }` (`MonetizationService`, then
  `DraftService:PaidTakeAll` for All Weapons). The server checks the hand is open, untouched for a reroll, the turn
  count for All Weapons, and the Medals. `DraftTakeAll` is in `PacketSync` but nothing listens to it.
- All hand state is dropped when the round ends. The UI is the authored `MatchWeaponRoll`, bound by `DraftController`
  ([UI.md](UI.md#weapon-hands)).

## Special objects

Mid-air objects that change shots, from `FieldConfig` (numbers in [BALANCE.md](BALANCE.md#special-objects-fieldconfig)).

- A round is every living tank taking one turn. `TurnService` starts a new round when a tank comes up a second time and
  calls `FieldService:BeginRound` before that turn begins, so nothing appears or vanishes while a shot flies.
- From round 2, each round start removes objects past their 2-round lifetime, then rolls a 60% chance to spawn one, if
  fewer than 3 are up. The kind is picked by weight among those whose earliest round has come; only one damage bubble
  (x2 or x3) may be up. Placement is open air in the shot lane (between the outermost living tanks, plus a margin),
  clear of tanks, their barrels and other objects, never straight over a tank, and spread sideways from the objects
  already up (`Placement`).
- Gravity Orb pulls passing shells and swallows any that reach its core (no blast). Rebound Barrier reflects shells.
  Warp Gates move a shell from one gate to the other, keeping its speed but turned round sideways: it comes out
  heading back toward the side it was fired from, so a gate beyond an enemy hits them from behind. Only one pair is
  ever up (`MaxWarpGates`). Wind Tunnel pushes shells inside it up, left
  or right (switched off: weight 0).
- Bubbles are collected by the first shell that touches them and vanish at once (`FieldState` is re-sent). x2 and x3
  Power multiply damage (the strongest only, never above x3). Blast Bubble widens blasts by 25% without more damage.
  Frost Bubble makes damaged enemies cover 25% less ground per fuel on their next turn (`ArenaService` applies
  `frostMul` when that turn starts). Repair Orb heals the shooter 10% of max health at once; a new one falls in from
  above with a bounce, and a daily stage may make it more common (`repairOrbs`).
- `Shared/Util/Match/Field` holds the pure physics. `Ballistics.Fly` steps every shell through it, so the planned path
  already contains every pull, bounce and warp, and the bot aims with it too. A shot's bubbles apply to every blast
  after the pickup; that is simpler than the spec's per-projectile rule, so a sibling shell already in the air also gets
  the buff.
- `FieldService` owns the objects and broadcasts `FieldState { round, objects }` at every round start and pickup.
  `FieldController` draws them under `ArenaView/Field` from the authored `Assets.FieldFx` effects
  ([WORLD.md](WORLD.md#field-objects)), a little bigger than their hitboxes and with no labels. Their sources are kept
  in `Workspace.On Map Vfx`.

### Airdrops

Now and then a jet flies over and parachutes a crate onto the ground (`AirdropConfig`, numbers in
[BALANCE.md](BALANCE.md#airdrops-airdropconfig)).

- From round 2, each round start rolls a 50% chance to drop one while fewer than 3 are down; a crate lasts 3 rounds.
  No crate drops once Sudden Death has begun, and an Armor crate collected then repairs instead.
  The drop happens between rounds: the next turn waits until the crate has landed (`Util/Match/Airdrop` works out the
  timing for the server and the clients alike, plus `PausePad`), so it never eats a player's turn or crosses a shot,
  and the clients show nobody's turn meanwhile. Not in the first match or the test range (`/airdrop` still works).
  It is a field object of kind `AirdropCrate` (weight 0, so never picked with the others, and not counted against
  their limit), resting on open ground away from the map edges, tanks and other objects.
- Inside is a weapon (50%), health (30%) or armor (20%), shown by its crate (`Assets.AirdropCrates`: WeaponCrate,
  NormalCrate, BlastCrate, copies of the lobby crates), its word (WEAPON / HEALTH / ARMOR) and a beam of its colour.
- A shell passing through it (the planner's pickup, like a bubble) or a tank driving into it (`ArenaService` calls
  `FieldService:DriveOver` while a tank moves) collects it for that tank: 1 shot of a limited weapon it has none of,
  a rarity picked by weight, then one of its weapons (War Crate weapons included; a forced weapon if the crate has one), 25% of max health, or
  50% of max armor (and a full tank of fuel, `ArmorRefuels`). A tank that already holds every weapon gets the health
  instead, and so does an Armor crate for a tank with no max armor.
- Blasts that dig under a crate drop it onto the ground left (`FieldService:Settle`); one over the void is lost.
- `FieldState` carries each crate's `contents`, `droppedAt` and `paused`; `FieldController` plays the arrival
  (`Fx/FxAirdrop`) for a crate dropped in the last few seconds: warning beeps, the camera holding on the drop (only for a
  between-rounds drop, so an admin `/airdrop` never takes over the camera mid-turn), the Warthog jet crossing high over the map (its flyby), the crate popping out and falling free, its parachute
  snapping open (whoosh) and swaying it down, then a thud with a dust puff and a small shake, the crate tipping and
  rocking upright while the chute slides off. `AirdropCollected` pops what was inside over the crate (burst, plus a
  chime for a weapon). Health and armor tell the collector in a message; a weapon gets a reveal instead
  (`AirdropRewardController`, `MatchAirdropReward`): its card pops up mid-screen under NEW WEAPON!, holds, then flies
  into the INVENTORY button, which pops and wears a NEW badge until it is used, so the player sees where it went.
- Spectators buy them (`MatchOffersConfig.SpectatorAirdrop`, 5 R$ or 25 Medals): the spectate panel's `airdrop` group,
  shown while FieldService sets the `AirdropCallReady` attribute, has a Robux button (`PromptProduct
  { kind = "spectatorAirdrop" }`) and a Medal one (`CallAirdrop {}`). The server checks the call before the prompt or
  the spend and again on payment (a Dead player of that Active, undecided match, no Sudden Death, not the first match
  or test range, room under `MaxActive`); the match is told who called it, and the crate appears at once at a random
  open spot, with no jet or parachute (it is sent without `droppedAt`, so FieldController skips the arrival). A paid
  call with no open ground is paid back in Medals.
- Admins: `/airdrop [weapon|health|armor] [weaponId]` drops one into their match now.

## Open questions for the designer

1. The brief says 50 weapons; the value list has 35. Are 15 more coming?
2. Is A / B per shot or per projectile? We read it as the whole shot against one tank: multi-blast weapons split it with
   shares. If it is per projectile, raise the shares.
3. The value list gives damage per level (Pop Shot 40 to 48), so its "40 / 48" reads as level 1 / level 4, not a blast
   / direct hit pair. B still adds a direct-hit bonus on top. Should a direct hit deal the same as a blast centre?
4. Should Bubblegum Boom pull its own shooter? It does, like every blast.
5. Should Spooky Surprise's hollow centre protect the tank it lands on directly? It does ("the safest spot").
6. Dragon Sneeze: power sets its reach (40% to 100%) and the ground blocks it. Confirm both.
7. Rarity is only a colour. Should it limit anything (for example one Legendary per match)?
8. Should the Sapper's extra ammo skip Legendaries too (2 base ammo), or only 1-shot weapons?
9. The five War weapons have stats but no described action. They are built on existing behaviours (Zipper, Drops,
   Breach, Impact, Waves); confirm or describe them.
10. The value list says a weapon's name changes with its level, but gives no names.
11. "All Weapons" is read as one shot of every weapon for the rest of that hand, and "after six rounds" as after the
    tank's sixth turn. Confirm.
12. The value list's blast and spread columns are used as growth ratios on the tuned radius, because their scale
    differs from the arena's. Confirm, or give radii in studs.
