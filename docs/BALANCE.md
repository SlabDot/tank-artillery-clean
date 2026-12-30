# Balance

The record of intent for every tunable: each row names the value, its unit, the config that holds it, and why. A new
tunable ships with its row in the same change. Configs live in `src/ReplicatedStorage/Shared/Config/<Area>/`.

Related: [GAME_PLAN.md](GAME_PLAN.md) (design), [WEAPONS.md](WEAPONS.md), [ECONOMY.md](ECONOMY.md),
[MONETIZATION.md](MONETIZATION.md), [TERRAIN.md](TERRAIN.md), [MAPS.md](MAPS.md).

## Match

### Battlefield (`ArenaConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Columns x ColumnWidth | 1200 x 0.5 | columns x studs | 600 studs wide for up to 4 tanks (duels still spawn as close as on the old 480-stud map; see SpawnSpan), wider for bigger matches (see Size); tanks are drawn at `TankConfig.Scale` (1.75x) so they read on the whole map, which the camera opens on |
| ViewScale | 1/32 | x full size | The client draws the whole arena (ground, tanks, shells, effects, backdrop, camera) at 1/32 of its simulated size about its origin, so the picture is unchanged but the farthest backdrop is about 100 studs from the camera instead of about 3,000. Low graphics levels stop drawing anything whose nearest point is past about 300 studs (measured at level 1, unchanged with 12,000 extra parts on screen); before this, phones on low graphics lost the ground, tanks and backdrop. Gameplay, the server and every number in these tables stay full size |
| Size.BaseTanks, ColumnsPerExtraTank, MaxColumns | 4, 200, 2000 | tanks, columns | Every tank past 4 adds 100 studs: 3v3 is 800 wide and 4v4, the biggest mode, 1000, so big matches have room to spread out and drive |
| Size.SegmentStuds, Blend | 400, 90 | studs | A widened map is stitched from one landform per 400 studs (800 wide: 2, 1000: 3), never the same one twice in a row, cross-faded over 90 studs each side, so a 4v4 gets a canyon here and peaks there instead of one shape stretched thin |
| Size.FuelPerExtraWidth | 0.5 | fuel share | Every tank's fuel grows by half for each base map width added: x1.17 on 800 and x1.33 on 1000, so the longer drives on a big map stay possible |
| CraterSoften, CraterSoftenPasses | 2.5 studs; 2 | studs; passes | After every carve the rim may only drop toward the mean of its neighbours, so craters are round bowls, not sheer holes; it never adds ground |
| Depth | 10 | studs | Thick enough to read as a solid wall from the side camera |
| MinHeight / MaxHeight | 0 / 220 | studs | Blasts can dig right through the map: ground dug to within `TankConfig.Fall.OutStuds` of 0 is the void (drawn as a dark hole, `Scenery.Ground.VoidColor`). The tallest peaks plus mound room stay inside the camera |
| TerrainFloor / TerrainCeiling | 14 / 184 | studs | Generated ground band: 8 studs of digging below, and 36 studs of mound room and sky above. See [TERRAIN.md](TERRAIN.md) |
| TerrainKnee | 24 | studs | Heights ease into the floor and ceiling instead of being cut flat, so tall hills keep round tops |
| SurfaceSmoothing | 5 | studs | The finished ground is rounded over this reach, so spawn pads, ramps and hills flow into each other like the art |
| Landforms | RollingHills 14, BigHill 10, TwinHills 10, Valley 10, Plateau 4, Dunes 11, Slope 4, Bowl 7, Mountains 8, Canyon 7, Peaks 6, Mesas 7, Terraces 5 | weight | One rounded, cartoon-style landform per match; the ramp-built Plateau and Slope are rarer because they read geometric |
| MapStyles | Classic "CLASSIC" (every landform), Mountains "HILLY" (BigHill, TwinHills, Mountains, Canyon, Peaks, Mesas; roughness 2), Spiky "SPIKY" (RollingHills, Dunes, Mountains; roughness 14 every 9 studs, smoothing 1) | - | The ground types players vote between on a match server's result screen; most votes wins, a tie is random, no votes keeps the last ground |
| LandformScale | 2 | x designed size | Every landform's hills, dips and waves are drawn 2x their designed studs to fill the map. Mountains are 2-3 peaks 104-140 studs tall that block flat shots; BigHill's peak is 90-124 |
| HillMaxSlope | 1.3 | rise over run | No hill, dip or pad blend gets steeper; a bump too narrow for its height is widened instead, so nothing reads as a spike |
| Roughness, RoughnessSpacing | 0.8; 48 | studs | A gentle eased wobble on every surface; no kinks |
| Relief.Min, MeanLow, MeanHigh | 60; 55 to 105 | studs | Hills and dips stretch until the ground spans at least 60 studs top to bottom, and the map shifts so its average height sits between 55 and 105, leaving sky to lob through |
| Features.PerStuds; Knoll, Dip, Ridge, Shelf | 220; half-width 18-30 / 16-26 / 10-16 / 14-24, height 10-20 / 8-16 / 16-28 / 10-16 | studs | One small knoll, dip, ridge or shelf per 220 studs, dropped between spawns, so no stretch of ground is dull |
| Detail.Amplitude, Spacing | 2.5, 18 | studs | A fine bumpiness over everything |
| SpawnPadHalfWidth, SpawnPadBlend | 11; 8 | studs | Every seat of this match's tank count gets ±11 studs of flat footing, then eases into the landform; the blend widens (up to half the way to the next pad) so a pad cut into a hill never leaves a cliff. Only this match's seats get pads, so small matches keep their hills |
| SpawnPadMaxTilt | 0.25 | rise over run | A pad may lean with the land but stays far under MaxSlope |
| NeedleStep | 2 | studs | A lone 0.5-stud column may not stand more than this above or below both neighbours, so no glitch-looking needles |
| SpawnInset | 0.08 | fraction of width | Keeps spawns off the map edges |
| TeamSideBySideChance | 0.8 | chance | In team modes each side usually spawns together (3 left, 3 right), team 2 on the left like its header cards; otherwise the sides alternate across the map |
| SpawnSpan.Duel, PerExtraTank | 403.2, 75 | studs | Spawns sit on a centred span: a duel's is the old map's (tanks about 200 apart), each extra tank adds 75, capped at the width inside SpawnInset, so from 3 tanks up the seats fill the map: 4 tanks about 126 apart, 6 about 112, 8 about 105, 10 about 100 |
| Gravity | 60 | studs/s^2 | Roblox gravity is 196.2 and feels too heavy for a slow arc; 60 gives a readable float |
| SpeedPerPower | 2.3 | studs/s per power | Full power (100) is 230 studs/s: about 880 studs of range at 45 degrees, past the widest spread of seats (about 760 studs between the outer seats of the 1000-stud map). A duel's 400-stud gap is about 65 power |
| SimStep | 1/60 | s | One step per frame keeps thin tank hits from being skipped |
| MaxFlightSeconds | 20 | s | A shell that has not landed by then left the map |
| SampleEvery | 4 | sim steps | The path sent to clients is 15 samples a second |
| ShooterGraceSeconds | 0.25 | s | A steep shell cannot hit its own muzzle |
| WindMax | 14 | wind units | Enough to need correcting, not enough to make shots random |
| WindAcceleration | 0.6 | studs/s^2 per wind unit | At WindMax a shell drifts about 8 studs/s^2 sideways |
| Land.Enabled | false | switch | Caves, overhangs and floating islands are off: every map is a plain height map and blasts dig craters. The land settings below only apply once it is turned back on |
| Land (default style) | Cell 2, Warp 14 over 90, Overhang 6 over 40, Tunnels width 0.045 scale 120 squash 2.6, Pockets 0.36 over 55, Roof cover 12 fade 10, no islands, MinThickness 4, MinGap 3.5, MinChunk 250, PadBlend 14, PadClear 50, Bedrock 10 | studs / noise share | Worms-style rock: gentle overhangs from the warp and flat, winding galleries a tank can drive through, always under at least 12 studs of roof so they never slit the hills open from above (the first try, with a warp of 30 and tunnels up to the surface, cut sheer slots and thin arms). CLASSIC is calmer (warp 8, narrow galleries); HILLY is wildest (warp 24, wide galleries, a floating island every 500 studs) |
| WindShift, WindGustChance | 5, 0.2 | wind units, chance | The first turn's wind is random; after that it drifts at most 5 from the last turn's, so players can read the trend, and one turn in five a gust rerolls it outright (both scaled by a stage's wind multiplier) |
| WindMinLevel, WindyMapStyles | 15, Mountains + Spiky | level, map styles | New players learn to aim in still air: a match has wind only once every player in it is level 15 or more, or on the harder HILLY and SPIKY map styles. A campaign stage's own wind multiplier (Windy Hill x2, calm stages x0) overrides both. The first match is calm, so its wind lesson never runs |
| FallSpeed | 40 | studs/s | Not read |

### Tank (`TankConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| MaxHealth | 150 | hp | LV 4 weapons and the 80-90 damage specials must not end a fight in two or three hits |
| MaxArmor | 50 | hp | Soaks damage before health: 200 in all, about five Pop Shot direct hits |
| ArmorRefreshRounds | 3 | full rounds | At the start of every 3rd full round (rounds 4, 7, 10...) every living tank's armor refills to its max, with an ARMOR REFRESHED! toast. A daily stage's `armorRegen` divides the interval: a refresh every round(3 / `armorRegen`) rounds |
| HeroArmorPerExtra | 25 | armor per missing tank | In uneven teams a tank on the smaller side starts with `MaxArmor` + 25 x the shortfall, and that higher max (1v3: 100) |
| KillArmor | 25 | armor | Each enemy a smaller-side tank destroys gives it 25 armor back, up to its max |
| Scale | 1.75 | x designed size | Tanks are drawn and hit at 1.75x their designed size (body 14 x 5.25, hit radius 7, barrel 10.5), so they read on the whole-map camera. Every size row below is multiplied by it, and so are the hit-word heights and `Fx.Hits.DirectStuds` |
| HitRadius | 4 x Scale = 7 | studs | Reach for bots and side checks; a weapon's own `hitRadius` widens the hitbox by how far it differs from this |
| Hitbox.HalfWidth, Height | 4.75, 5 x Scale (8.3, 8.75) | studs | What shells and blasts must reach: a plain box from the tracks up, a bit bigger than the hull and turret (16.6 wide, 8.75 tall), so near misses count and hits are easy to read. Blast damage falls off with distance to the nearest point of this box, so a blast on the turret is a direct one |
| MuzzleClearance | 1.5 x Scale | studs | Shells start this far out from the barrel |
| PivotLift, PivotBack | 1.5, 1 (x Scale) | studs | Where the barrel turns, from the top of the hull at the tank's centre (up, and back from the way it faces); matches the skins' turrets so shells leave near the drawn barrel. Moves every shot's start, the aim guide's and the bot's alike |
| Fuel | 130 | fuel | Starting fuel, refilled every turn and never carried over: 6.5 tank lengths, room to reposition properly (90 felt too short) |
| StudsPerFuel | 0.05 x BodySize.X = 0.7 | studs | Designer's rule: 1 fuel is 0.05 tank lengths, so 100 fuel is 5 tank lengths (70 studs) |
| FuelBonuses | +10 at levels 30, 65 and 100 | fuel | Designer's level rewards; a level-100 account has 160 |
| MoveSpeed | 10 | studs/s | A full tank (130 fuel, 91 studs) drives for about nine seconds |
| MaxSlope | 6 | rise over run | About 80 degrees: every hill can be driven, only a near-vertical crater wall blocks the tank |
| Fall.SafeStuds, DamagePerStud, MaxDamage | 3, 3, 35 | studs, damage | A tank whose ground is blown away drops and takes 3 damage per stud past the first 3 (a 9-stud crater under it: 18), so sitting still on a dug-out spot costs health |
| Fall.OutStuds | 1 | studs | Ground blasted down to within 1 stud of the bottom of the map drops the tank into the void: it is destroyed. Tanks cannot drive into the void, they stop at its lip |
| MoveIntentTimeout | 0.5 | s | A dropped stop packet cannot leave a tank driving |
| AngleMin / AngleMax | -30 / 210 | degrees | The half circle plus 30 degrees below level each side, to shoot down off a hill or into a pit |
| PowerMin / PowerMax | 5 / 100 | power | A shot always leaves the barrel |
| AngleStart / PowerStart | 55 / 55 | degrees / power | A sensible opening shot, the aim every tank spawns with (facing the middle). After that the aim stays where it was left, turn to turn, so a near miss is corrected from the last shot |
| AimSendGap | 0.1 | s | Barrel preview for spectators at 10 updates a second |
| KillFloorMargin | 30 | studs | A shell this far below the ground's floor counts as out of the map |

### Rounds and modes (`RoundConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Phases.Countdown | 7 | s | The transition doors use about 3 s, leaving the Versus intro about 4 s |
| Phases.Ending | 5 | s | How long the results card shows on its own before LOBBY and PLAY AGAIN appear |
| Phases.EndingChoice | 90 | s | The result screen's outer limit (an AFK safety): the choice and the vote (`RematchConfig`) run inside it, and the round closes as soon as everyone has gone, so nobody is thrown out mid-read. The victory scene plays first when this window can hold it, its doors and Ending |
| Phases.LobbyCooldown | 10 | s | Not read |
| CustomWins.MinTurns, MinSeconds | 3, 150 | turns, seconds | A custom game's win counts only for a player who took 3 turns of their own in a round of 2.5 minutes or more, about a short real match, so friends can't farm quick wins |
| Leavers.StandInBots, StandInSuffix | true, " (BOT)" | switch, text | In a team match a leaver's tank is driven on by a bot under their name, so their team is not a tank down; in a free-for-all or duel the tank leaves the field |
| SuddenDeath.Round, DamageMul, StripArmor, RampRound, RampPerRound | 9, 1.5, true, 25, 0.5 | round, x damage, switch, round, x damage | From round 9 (round 6 came too soon) armor is gone for good (no refresh, no kill armor, Armor crates repair instead), every hit deals 1.5x (at 2x nearly every Epic-and-up direct hit one-shot a full tank) and no airdrops come, so long matches end soon. From round 25 damage rises by 0.5x more every round (x2, x2.5, x3...), each step announced as DAMAGE UP!, so a long match ends in the fight instead of being called by health at MaxRoundsPerPlayer (which felt unfair); MaxHitDamage still caps one blast. Not in the first match, solo training or the test range |
| FriendlyFire.DamageMul, WarnDamage, PunishDamage, TeamKills | 0.5, 50, 100, 2 | x damage, damage, damage, kills | Team modes: a teammate takes half damage, so a bad aim or a troll hurts less. A player's team damage in one match warns them at 50; at 100 (about three stray hits) or a second teammate destroyed, their shots stop hurting teammates for the rest of the match and the half-damage hits their own tank instead. Bots and stand-ins are never punished |
| Turn.Seconds | 30 | s | Designer's pace: enough to move and shoot |
| TeamTurns.Enabled, Seconds, ShotPause | true, 45, 1 | switch, s, s | Real team matches (not practice, Campaign or Daily Challenges): the whole side aims at once for 45 s (it fires as soon as all are LOCKED IN), then the shots fire one at a time, bots' first and players' last, each 1 s after the one before has landed and settled, so every shot is watched on its own (overlapping shells were too chaotic) and a player's own shot ends the chain. MaxRoundsPerPlayer counts team turns per side |
| Turn.FirstTurnSeconds | 25 | s | Every tank's first turn; the pre-game already let it get into position |
| Turn.PracticeSeconds | 150 | s | A player's turn in a match against bots only (practice duel, Daily Challenges, Campaign, training): nobody waits on them, so they get time to line a shot up |
| Turn.HurryAt | 60, 15 | s left | Your own turn pops a red HURRY UP! callout (and a tick) at these seconds left; 60 only shows on long turns |
| Turn.PreGameSeconds | 6 | s | After the Versus intro every tank may drive (not aim or fire) before turn 1 |
| Turn.ResolveSeconds | 1.2 | s | Lets a blast read before the next turn |
| Turn.FinalBlowSeconds | 2.5 | s | Extra hold after the shot that settles the round (the round is not called while a shot resolves), so the death explosion plays before the results |
| Turn.MaxRoundsPerPlayer | 30 | turns | Each tank gets at most 30 turns (120 in a 4-player match), then remaining health decides; 12 called close fights while players were still in them, and Sudden Death (round 9) ends most matches long before this |
| Turn.MaxIdleTurns | 3 | turns | An AFK player is dropped instead of stalling everyone |
| Scoring.TurnLimitWinnerByHealth | true | flag | Not read: the turn limit always calls the round by health |
| WeaponLevelCapBelowLevel | 10 | account level | In a Beginner match, or any match with a player below this level, every tank fights at weapon level 1, so new players never face upgraded damage |
| DefaultMode | FFA | mode | The queue zone and a bare `JoinQueue` pick it |
| ModeOrder | FFA, Duel, Beginner, Teams, Teams3, Teams4, Teams5 | list | Which full queue starts first when several fill in the same tick |

| Mode | Players | Teams | Notes |
|---|---|---|---|
| `FFA` (Free for all) | 2 to 4 | none | Every tank for itself; the default queue |
| `Duel` (1v1) | 2 | none | |
| `Beginner` (Beginner 2v2) | 4 | 2 | Only players at or below level 10 (`maxLevel`) |
| `Teams` (2v2) | 4 | 2 | |
| `Teams3`, `Teams4`, `Teams5` | 6, 8, 10 | 3, 4, 5 | `Teams5` is `comingSoon`: shown locked on the Play menu, refused by the queue and rooms |

Every mode starts at once when full, or with bots in the empty seats after `MatchmakingConfig.BotFillSeconds`.

### Matchmaking (`MatchmakingConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| BotFillSeconds | 30 | s | A full match starts at once; once the longest-waiting party has waited this long, whoever is queued starts with bots in the empty seats, so a quiet game never leaves anyone stuck in the queue |
| NewPlayerMatches, NewPlayerBotFillSeconds | 3, 5 | matches, s | A player with fewer than 3 matches played (the tutorial included) queues in their own lobby, and bots fill their match after 5 s: many new players left between the lobby guide and a 2nd match, and a 30 s search right after the tutorial was part of it |
| FakeFillSeconds | 18 | s | Over the last 18 s of the bot-fill countdown the searching bar fills the empty seats one by one (PLAYERS JOINING...), reaching MATCH FOUND as the bots take them; only the bar changes, the server still fills at BotFillSeconds |
| Rooms.AutoStartSeconds, FullStartSeconds | 60, 5 | s | A PLAY HERE game starts by itself a minute after it opens (bots in the empty seats when they are on; with bots off it waits for a second player), or 5 s after its last seat fills, so a host alone is never stuck; the host can still press START sooner. Turning bots on after the timer ran out gives 5 s before it starts |
| Rooms.BotRooms | fewer than 2 player games; sizes 1 and 2-3 bots; FFA or Teams; lives 35-75 s, respawn 4-12 s; join start 10 s | | An empty PLAY HERE list reads as a dead lobby, so bot-hosted games fill it: real, joinable games, listed below the players' own (the bot stays the host so it reads as someone else's game; it starts 10 s after a player joins, with its bots and bots in the empty seats). Left alone each closes when its countdown ends, as if it had started, and another opens a few seconds later |
| MaxLocalMatches | 30 | matches | Local matches one server runs side by side, each in its own arena. Practice, bot duels and stages play here too (no teleport), so a 25-player lobby can need one per player. Clients draw only their own arena, so the cost is the server's simulation; a full lobby sends the next local match to a match server of its own |
| DefaultScope | Global | queue | The queue zones, and Play Again from a match server, use the shared queue |
| Global.TicketSeconds, TicketRefreshSeconds | 60, 15 | s | A queued party's ticket in the shared queue lapses a minute after its lobby last refreshed it, so a lobby that crashed leaves nobody behind |
| Global.MatchSeconds, LockSeconds | 2, 8 | s | Lobbies with someone queued try to match each of their modes every 2 s; one lobby holds a mode at a time |
| Global.AssignmentPollSeconds, AssignmentSeconds | 1.5, 120 | s | How quickly a matched party learns its match server, and how long that note is kept |
| Global.RosterSeconds | 900 | s | A match server's roster outlives any wait for it |
| Global.SizeSeconds | 10 | s | How often lobbies read the shared queue sizes they show |
| Global.ArriveSeconds, ReadySeconds | 25, 2 | s | A match server waits up to 25 s for its players (a bot takes a no-show's seat), then starts 2 s after everyone is in |
| RematchConfig.ChoiceSeconds | 15 | s | Each player's own time to choose PLAY AGAIN or LOBBY, counted from when their buttons showed; ends early once everyone has chosen. No choice = lobby, a bot takes the seat |
| RematchConfig.SeenFallbackSeconds | 25 | s | A client that never reports its buttons is timed as if they showed this long after the round ended |
| RematchConfig.VoteSeconds | 10 | s | Then the players staying vote on the terrain (less once all have voted); a tie goes to a VIP's pick, else random |
| RematchConfig.GoSeconds | 1.2 | s | The doors shut over the switch before the rematch starts or the leavers go |
| RematchConfig.MinPlayers | 2 | players | A real match rematches in place only with this many of its players staying; a lone one goes back through the queue. Practice and bot games always rematch |
| RematchConfig.Vote | Real on; Custom, Practice off | | Which matches vote on the ground: custom games keep the host's map, practice restarts as it was |
| Global.RosterWaitSeconds | 20 | s | A match server that never gets its roster sends its players back to a lobby |
| Global.Retries, RetrySeconds | 3, 2 | tries, s | Reserving a match server and teleporting are retried before giving up |
| Global.BotJoinSeconds | 1 to 6 | s | In the waiting room, bots appear to join one by one, like players arriving |

### Weapon draft (`DraftConfig`)

Rules: [WEAPONS.md](WEAPONS.md#weapon-hands).

| Key | Value | Unit | Why |
|---|---|---|---|
| Choices | 3 | weapons | Designer spec: a hand of three different weapons, every unlocked limited weapon equally likely |
| UsesPerCard | 1 | shots | Shots of each weapon All Weapons gives. A hand card gives its weapon's `ammo` (the Sapper class adds its `AmmoAdd`) |
| TurnsPerHand | 3 | turns | Designer spec: a new hand every three of the tank's turns |
| Seconds, GraceSeconds | 8, 0.5 | s | How long the hand stays up; latency slack for late clicks |
| RerollCost, RerollCostStep | 1, 1 | Medals | The round's first reroll costs 1, each after it 1 more (1, 2, 3...); only while no card of the hand has been fired |
| AllAfterTurns | 6 | turns | Designer spec: All Weapons appears after six turns |
| AllRobux | 15 | Robux | Robux only, never free (dev product `DraftAllWeapons`); the price is set on the dev product |
| RerollRobux | 5 | Robux | Offered instead of `RerollCost` Medals when the player is short (dev product `DraftReroll`). Medal and Robux rerolls are refused where paid random items are barred; Tank Club's free rerolls (`SubscriptionConfig.DailyRerolls`) are not |

### Special objects (`FieldConfig`)

Rules: [WEAPONS.md](WEAPONS.md#special-objects).

| Key | Value | Unit | Why |
|---|---|---|---|
| FirstRound, SpawnChance | 2, 0.6 | round, chance | Designer spec: round 1 is clear, then a 60% roll at the start of every round. Never in the first match (the tutorial) or the test range, like airdrops |
| MaxActive, MaxDamageBubbles, MaxWarpGates | 3, 1, 1 | objects | Designer spec; a Warp Gate pair counts as one, and two pairs at once were too many to read |
| MaxBubbleDamage | 3 | x | Cap on the damage multiplier of the power bubbles one shell passes through (`PlanCore`) |
| Lifetime | 2 | rounds | Designer spec; collected bubbles go at once |
| Weights (earliest round) | Gravity Orb 10 (4), Rebound Barrier 18 (2), Warp Gates 6 (3), x2 Power 20 (2), x3 Power 3 (5), Wind Tunnel 0 (3), Blast Bubble 10 (2), Frost Bubble 8 (3), Repair Orb 7 (2), Airdrop Crate 0 (never) | weight | Designer spec. Wind Tunnel is switched off (weight 0: it never spawns) until it gets art; a daily stage may multiply the Repair Orb's weight (`repairOrbs`). Airdrop crates are listed only for their label and radius: they drop on their own roll (`AirdropConfig`) |
| PowerBubble2/3 damageMul | 2, 3 | x damage | A shell that flies through one deals double or triple for every blast after it; two never multiply, the strongest counts |
| GravityOrb radius, core, pull | 24, 3, 1,200 | studs, studs, accel x distance | Pulls about 50 studs/s^2 at its edge, under gravity, so shots bend rather than orbit |
| ReboundBarrier radius | 9 | studs | Big enough to plan around |
| WarpGates radius, minGap | 6, 70 | studs | Gates far enough apart to matter. A shell leaves the exit gate turned round sideways (`Field.Touch`), so a gate beyond an enemy is a way to hit them from behind; going on the same way only moved the shot along and was rarely useful |
| Bubble radius | x2 Power, Blast and Frost 6; x3 Power 3 | studs | Designer spec: the x3 bubble is half the x2's size |
| RepairOrb radius | 6 | studs | Same as the bubbles |
| DrawScale | 1.2 | x radius | Objects are drawn a little bigger than their hitbox |
| short, LabelGap | GRAVITY, BOUNCE, WARP, 2X DMG, 3X DMG, WIND, BIG BLAST, FREEZE, HEAL, AIRDROP; 2 studs | words, studs | Each object's name floats this far over its top, so players can tell the orbs and bubbles apart at a glance |
| Glow.Core, CoreTransparency, Halo, HaloTransparency | 0.3, 0.15, 0.75, 0.82 | x drawn radius, transparency | Every authored object has a solid neon core and a soft halo under its particles, so it always shows: low graphics levels thin particles out until the object flickers |
| DropIn, DropHeight, DropSeconds | Repair Orb; 45 studs; 0.7 s | kinds, studs, s | A new Repair Orb falls in from above with a bounce |
| WindTunnel size, push | 16 x 44, 80 | studs, studs/s^2 | Up, left or right; strong enough to see on a passing shell |
| BlastBubble radiusMul | 1.25 | x radius | Designer spec, damage unchanged |
| FrostBubble moveMul | 0.75 | x distance per fuel | Designer spec, for the hit enemy's next turn |
| RepairOrb healFraction | 0.1 | x max health | Designer spec, never above full |
| Placement | edges 24, air 14 to 50, tanks 18, muzzles 16, gap 10; 40 attempts | studs | Open air over the highest ground under the whole object (every column, so a thin ridge is never clipped), clear of tanks, barrels and other objects, and never straight over a tank (its own shots would fly into it) |
| Placement.LaneOverhang, MinLane, Candidates | 40, 160, 6 | studs, studs, spots | Objects spawn where shots fly: between the outermost living tanks plus 40 studs either side (a lane at least 160 wide). Before, x was anywhere on the map, so in a duel about 60% of objects landed behind a tank, out of play. Of up to 6 open spots the one farthest sideways from the other objects is taken, so they no longer clump on one side |

### Airdrops (`AirdropConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| FirstRound, Chance, MaxActive, Lifetime | 2, 0.5, 3, 3 | round, chance, crates, rounds | A crate about every other round once the match is going (players asked for more; was 0.35 and 2 at once); three rounds gives a far crate time to be reached. None once Sudden Death has begun |
| Weights | Weapon 50, Health 30, Armor 20 | weight | Weapons are the exciting drop |
| Radius, Reach | 5, 7 | studs | A shell within Radius of the crate's centre, or a tank within Reach of it, collects it |
| EdgeMargin, TankClearance | 30, 20 | studs | Crates land on open ground, never on a tank |
| HealFraction, ArmorFraction | 0.25, 0.5 | x max | A quarter of max health (about a hit) or half of max armor: worth a detour, never a full reset; never past full |
| ArmorRefuels | true | switch | An Armor crate also refills the collector's fuel, so driving out to grab it never strands them |
| WeaponUses, RarityWeights, IncludePaid | 1; Common 40, Uncommon 30, Rare 18, Epic 8, Legendary 3, Mythic 1; true | shots, weight | One shot of a weapon the collector has none of: a rarity is picked by weight (so Mythic is 1% of weapon crates however many Mythics there are), then one of its weapons; War Crate weapons can drop too, as a taste |
| CrateStuds, PlaneStuds | 15, 38 | studs | Crate about tank-sized; the Warthog jet as in its weapon |
| Beacon Height, Width, Transparency | 70, 1.6, 0.55 | studs, studs, - | A beam of the crate's colour so it is easy to spot |
| Approach, PlaneAbove, PlaneSpeed, Freefall, FallSpeed, Settle | 180, 55, 200, 0.6, 60, 0.4 | studs, studs, studs/s, s, studs/s, s | The jet comes in from 180 studs away (about the edge of the drop's camera frame) and crosses over the highest ground; the crate drops free for a beat, then sinks under its parachute (three striped panels, wider than the crate, so it reads from across the arena) for about 1.5-2 s and settles. Players said the drop held the turn too long: was 260, 70, 140, 0.4, 32, 0.6 (about 6-7.5 s from drop to settled), now about 3-4 s |
| PausePad | 0.3 | s | A between-rounds drop holds the next turn until the crate has landed and settled, plus this (was 0.5) |
| ShowArrivalSeconds | 6 | s | A crate dropped longer ago than this (a resync) just appears |

### Queue-fill bots (`BotIdentityConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Words, Tails, Patterns | 60 words, 20 tails, 12 shapes | text | Usernames built the ways real players' are (WordTail12, word_word34, xXWordXx, Word_1234, ...), unique within a match |
| DisplayAsUsername | 0.6 | chance | Display names are usually the username, otherwise the word part, as players' often are |
| LevelSpread, MinLevel | 4, 1 | levels | A bot's level is the average of the match's players, moved up or down by up to 4 |
| SkinTones, Faces, Hair, Hats, Glasses, Shirts, Pants | 6 tones, 6 faces (Smile weighted x3), 35 hair, 6 hats, 2 glasses, 13 shirts, 8 pants | catalog ids | Free, Roblox-made catalog items only, so a bot never wears another user's creation; hats 25% and glasses 15% of the time |
| Head | 2432102561 (Roblox Classic Head) | catalog id | Roblox's default dynamic head ignores classic faces, so every bot had the same blank stare and read as a bot; the classic head shows the face. The old classic yellow and grey skin tones went for the same reason |
| TierWeights | Common 4, Uncommon 3, Rare 2, Epic 1, Legendary 0.4, Mythic 0.2 | weight | Bots wear any skin or explosion (crate ones too) and carry crate weapons by these odds, so lobbies look like real players' |
| RareFullLevel, RareMinShare | 30, 0.15 | level, share | Rare and rarer items reach full odds at level 30; a low bot keeps 15% of them |
| CrateWeaponChance, CrateWeaponsMax | 0.5, 2 | chance, weapons | About half of bots carry a crate weapon, some two (crate-only, or free ones above their level) |

### Practice bot (`BotConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| TestRange.Name, Health, Ammo, TurnSeconds | Target Dummy, 300, 9, 120 s | -, health, shots, s | The admin `/testrange`: a dummy that never shoots, every weapon refilled to 9 each turn, long turns to line up shots |
| UserId | -1 | id | Negative so it never collides with a real account |
| Name | Training Bot | text | Name shown over the bot's tank |
| Mode | Duel | mode | A practice duel is a 1v1 |
| Level | 5 | level | The bot's arsenal is unlocked as for an account at this level |
| ThinkSeconds | 1.3 | s | Reads as thinking but keeps bot turns brisk, so bot-heavy matches don't drag |
| ThinkJitter | 0.5 | s | Thinking time varies either way, so bots never move on a fixed beat |
| AimSweepSeconds, AimSendGap | 0.6, 0.1 | s | The barrel sweeps to its aim, relayed like a player's drag, instead of snapping |
| AimSeconds | 0.35 | s | The barrel swings before the shot so the player sees the aim |
| AngleLow, AngleHigh | 20, 80 | deg | Elevations tried toward the target |
| AngleSteps, PowerSteps | 7, 6 | samples | Coarse search grid (42 shots) |
| RefinePasses, GoodEnough | 2, 1.5 | passes, studs | Two refine rounds at half the step each around the best so far (8 shots each), the same final precision as the old 13 x 12 grid at about a third of the cost; a shot landing within GoodEnough studs ends the search early |
| PlansPerFrame, PlanBudgetSeconds | 20, 0.003 | shots, s | Simulated shots per server frame, shared by every bot on the server, and at most 3 ms of them, so up to 30 bot matches side by side never hitch |
| SpecialChance | 0.45 | chance | How often the bot spends a limited weapon instead of the default (never the same special twice running) |
| AngleJitter | 4 | deg | Aiming error added after the best shot is found |
| PowerJitter | 6 | power | Power error added after the best shot is found |
| ZeroIn, ZeroInFloor | 0.85, 0.7 | x | Each shot a bot fired scales its error by ZeroIn (never below ZeroInFloor of it, or its stage skill's): first shots miss, later ones walk in, so matches end. The floor keeps a settled bot missing about half its shots instead of walking in to every one (at 0.8 / 0.3 bots hit nearly every shot from their third). Not the first-match rookie |
| Styles | Sniper (aim 0.85, special 0.25, Nearest, drive 0.4), Bruiser (1, 0.75, Weakest, 0.55), Scrapper (1, 0.45, Leader, 0.85), Wildcard (1.4, 0.5, Random, 0.7), equal weights | - | Queue and practice bots each get a play style, so a match's bots feel like different opponents (and most turns they drive first, so they read as players, not turrets); stage bots and the first match's rookie keep their own tuning |
| MissStuds, AimWobble | 22, 0.25 | studs, share | Misses are planned: the bot aims at the ground up to 22 studs beside its target (times Miss or its stage skill's Miss, style aim, zero-in and comeback, times a random MissFloor..1), so a miss lands close enough to read as a try; inside the 7-stud hit radius it hits. A quarter of the old angle/power jitter still wobbles the barrel |
| Miss, MissFloor | 1.8, 0.3 | x, share | A queue or practice bot's factor on MissStuds, and the least share of it every miss keeps, so dead-on hits are rarer. With ZeroIn a typical weapon (an 18-stud hit window) lands about 22%, 33%, 47%, then 50% of a bot's shots (Sniper 33% to 66%, Wildcard 3% to 24%) |
| Comeback.Strength, Smoothing, Min, Max | 2, 0.4, 0.85, 2.6 | x | For shots at a player only: the miss factor drifts 40% of the way per bot turn toward 1 + (the others' average health share - the player's) x 2. A player far behind sees wider misses, one far ahead only slightly tighter ones (a settled bot hits about 66%, not every shot); slow, so it never reads as a switch |
| MaxShareOnOne | 0.5 | share | In free-for-all at most half the other bots (rounded up, at least one) aim at the same player |
| Spread.Style, Revenge, PerAimer, Player, Wander | 1, 0.8, 0.6, 0.4, 0.5 | score | Testers felt every bot shot at them. A queue or practice bot scores each enemy it may shoot: its style's pick +1, whoever last hit it +0.8, -0.6 for each other bot already aiming there, -0.4 for a player while a bot is also on offer, plus up to 0.5 at random, and shoots the highest. A second bot rarely joins the first on one player; revenge usually wins. Stage bots and the rookie keep their plain pick, so challenge difficulty is unchanged |
| Emotes.Cooldown, DelayMin, DelayMax | 30, 0.4, 1.3 | s | Bots send stickers like players: at most one per bot every 30 s, a beat after the moment so it reads as a reaction. Never the first match's rookie or the test range dummy |
| Emotes.HardHit, MissWaitSeconds | 30, 20 | damage, s | A hit of 30+ (or any kill) counts as a big hit, dealt or taken; a shot that hit no enemy by the time its turn moves on (at most 20 s) is a miss |
| Emotes.Moments | GoodHit 12% (Crying Laughing, Too Cool, Evil Grin); HitHard 10% (Fuming, Jaw Drop); Missed 5% (Bruh, Clown Shot, Snooze); Destroyed 25% (Big Sob); Won 35% (Too Cool, Crying Laughing, Blown Kiss) | chance, stickers | Kept rare on purpose (owner: "sometimes, not that much"); the win (the last enemy destroyed) and its own wreck are the moments a bot reacts to most |
| Drive.MinSeconds, MaxSeconds, SettleSeconds, BlockedStuds | 1, 2.4, 0.35, 30 | s, s, s, studs | A style's drive before a shot (60% toward its target), and when no aim lands within 30 studs (a hill in the way) it drives toward the target and aims again instead of wasting the shot |

### First match (`FirstMatchConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Enabled | true | flag | A new player (no matches played) is sent straight into a 1v1 against the Rookie Bot |
| TeleportGiveUpSeconds | 25 | s | Still in the lobby after this: the starter rolls play there instead |
| RollsDelaySeconds | 1.5 | s | The starter rolls open once the Versus splash has swept away |
| ClaimWaitSeconds | 45 | s | The first turn never waits longer for the rolls to be claimed |
| DropStepSeconds | 30 | s | The guide's Supply Drop step still unreported this long after it starts: the server fills the drop and moves on itself (players sat on it 5-30 min while the client waited for a clear screen) |
| RollsCollectSeconds | 4 | s | The starter rolls collect themselves this long after TAP TO COLLECT shows: some new players never claimed them and sat on a frozen reveal |
| ResultsSeconds | 25 | s | The first match's result screen closes into the lobby this long after the last shot, instead of the 95 s a real match holds for its rematch vote: new players were leaving while it sat there with only LOBBY. Must hold the victory scene (about 16-20 s) |
| Bot.Level | 1 | level | The tutorial opponent gets a player-like name and look from BotIdentity around this level (no crate weapons); a low level keeps its arsenal small |
| Bot.ThinkSeconds | 3 | s | Slower than the Training Bot, so the new player can follow its turn |
| Bot.AngleJitter, Bot.PowerJitter | 2, 3 | deg, power | Small wobble on its aimed miss, so its shots still look like real tries |
| Bot.MissDistance | 45 | studs | The Rookie Bot aims at the ground this far short of the new player, so it always lands in front of them; the server also undoes any damage it still does to them, so the new player always wins |
| Ground, DriveSpot, DriveSpotReach | drawn profile, 239, 4 | studs | The first match's fixed ground: the player spawns at about 199 in a dip at height 40 (x 186 to 210) behind a hill rising to 92 (x 228 to 252), the bot at about 401 across a valley. The flag at 239 is about 57 fuel of 90 away; within 4 studs counts as there |
| Bot.Health, Bot.Armor | 60, 0 | hp | Two or three hits finish it (a player's tank has 150 + 50 armor) |
| Bot.SpecialChance | 0 | chance | Only the default weapon, no surprise specials |
| HintStartDelay | 0.8 | s | The beat after the first turn starts before the first hint (the first match shows no map title, which used to hold the lesson back 3.6 s) |
| TurnSeconds | 150 | s | The new player's turns in the Rookie Bot match: room to read each hint without the clock running out; no HURRY UP! shows there |
| PreGameSeconds | 2 | s | The first match has no draft to read (its hand is dealt with no draft screen), so its pre-game is only a beat |
| LessonWind, WindScale | 5, 0.5 | wind, share | Unused while `ArenaConfig.WindMinLevel` keeps a new player's match calm. If it is lowered: the first shot flies in still air; the second (the wind lesson) in a breeze of 5 either way, plain on the gauge and in the ring; after that the wind drifts at half its usual strength |
| GoalSeconds | 2.5 | s | How long the goal hint stays up |
| NiceSeconds | 0.6 | s | The PERFECT! beat after each finished step in the match, and NICE! in the lobby guide |
| ResultSeconds | 1.6 | s | How long HIT! or SO CLOSE! stays up once one of the player's shots has played out |
| AimChange | 3 | deg / power | When no aim can hit the bot this turn, moving the aim this much finishes the aim hint instead of matching the ring |
| LobbyGuideEnabled, ForceLobbyGuide | true, false | flag | Turns the lobby guide off entirely, or (Studio only) runs it from the start for everyone on every join for testing, handing out the crates it opens |
| LobbyFlow | Crate, Tanks, WeaponCrate, Weapons, Complete, BuyCrate, Play, Invite | steps | The lobby guide's order: claim the level-up crate on the level road, equip its skin, claim the victory crate from the Supply Drop, upgrade its weapon (its XP is filled to the first upgrade), claim the first Beginner quests and TRAINING DONE!, buy a Skin Crate with it (skipped where paid random items are barred), a real match. No second tutorial match: players stay in the lobby collecting, then play on their own. Seven numbered steps (STEP n/7; where BuyCrate is skipped the count jumps from 5 to 7); one unlock or spend between each explanation keeps every step paying off. Invite comes after that first real match |
| InviteAfterMatches | 2 | matches | The invite nudge waits until the player is back from their first real match (the tutorial match counts) |
| CompleteSeconds | 2.4 | s | TRAINING DONE! (after the quest claims) is up at most this long; a tap (or A) moves on at once |
| CloseNudgeSeconds, CloseNudgeMaxSeconds | 2, 12 | s | A guide step done with its panel still open (the garage after EQUIP or UPGRADE, the shop after a buy): once they have done nothing for 2 s, or been there 12 s in all, ALL DONE HERE! rings the close button, since the funnel showed many new players never found it |
| RevealTiers | MedalBag = Legendary | tier | The Training Chest always reveals as a jackpot (confetti, sting), whatever its odds say; nothing grants it any more |
| LevelCrate, CrateSkin | LevelUpCrate, Scrapyard | item, skin | Level 2 pays the Level Up Crate, which always holds Scrapyard: the new player's first unlock is a crate to open and a skin to equip |
| VictoryCrate, CrateWeapon | VictoryCrate, PopcornParty | item, weapon | The first win pays the Victory Crate, which always holds Popcorn Party (normally level 24). It flies like a shell, so the aim ring can show a shot that hits; Dragon Sneeze's short cone could not reach the bot from its spawn |
| MedalBag, BuyCrate | MedalBag (unused by the guide), FreeSkin | item, crate | The first Beginner quest (Play 1 match) pays exactly one Skin Crate's price (QuestConfig), so the first crate a player buys is bought with Medals they won. The first match itself pays about 7-9 (3-5 by turns plus the win's 4), so they leave the guide with about that much |
| CrateHintSeconds | 1.6 | s | VICTORY! is up at most this long before the Victory Crate fills the Supply Drop and its CLAIM is ringed; a tap (or A) moves on at once |
| LobbyGuideMaxMatches | 4 | matches | The lobby guide (spread over the first four lobby visits by `LobbyPaceConfig.GuideSteps`) only runs for a player this new; it also keeps older players out of it |
| LobbyGuideDelay | 0.5 | s | Beat before the guide's first step; short, so rewards come straight away |

### Campaign and Daily Challenges (`StageConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Skills | Easy 2.2 s / 7 deg / 9 power / 20% specials / Miss 2.6 / floor 0.62; Normal 1.8 / 4 / 5 / 40% / 2 / 0.7; Hard 1.4 / 2 / 3 / 55% / 1.6 / 0.75; Boss 1.6 / 2.5 / 3.5 / 60% / 1.6 / 0.71 | think s, angle and power jitter, special chance, miss factor, zero-in floor | A settled bot lands about Easy 30%, Normal 40%, Hard 55%, Boss 60% of its shots with a typical weapon (first shots far fewer); a boss leans on its specials and health |
| PlayerHealthMul, BotHitboxPad | 1.5, 3 | x, studs | In any stage the player's tank has 1.5x max health and every bot's hitbox is 3 studs wider all round, so challenges forgive a near miss |
| Chapter 1 stages | 1-1 Training Ground (Rookie Rex Lv 3 Easy); 1-2 Lv 5 Normal, wind x2; 1-3 two Lv 4 Easy (team); 1-4 Lv 8 Normal, fuel x0.35; 1-5 Big Bertha Lv 12 Boss, 300 HP | stage | A gentle ramp to a first boss |
| Chapter 1 firstClear | 25, 30, 40, 50, 100 | Medals | About one to two won rounds each, paid once |
| Chapter chestMedals, starsToUnlock | 200; 0 | Medals; stars | Clearing the chapter is worth a few matches; chapter 1 is open from the start |
| Stage stars (health, turns) | 1-1 50%/8, 1-2 50%/8, 1-3 40%/10, 1-4 50%/9, 1-5 30%/14 | share, own turns | Winning is one star; the other two ask for a clean, quick win |
| CampaignOpen | false | flag | The Campaign tab shows COMING SOON and its stages can't be played (client and server) until it is set; Daily Challenges run regardless |
| DailyCount, DailyMedals, DailyBossMedals | 3, 20, 40 | stages, Medals | A challenge is a harder bot match than a queue match (9 to 12 Medals a win), so it pays about two wins; the Boss Brawl (`boss`, a level-14 boss with extra health) is the hardest and pays double. Testers found 12 for every challenge, boss included, not worth it |
| DailyKinds | Duel, Twist, Outnumbered | kinds | Each day draws one stage of each kind, seeded by the UTC day, and shows them in this order |
| DailyPrizes, DailyPrizeNoRandomMedals | Wheel Spin, 30 Medals, Pick Any Card, Universal Crate, 30 Medals, Universal Crate, Rare Crate (one per day, cycling); 30 | prize, Medals | Clearing all three pays that day's one prize, an item opened at once or Medals; an account barred from random items gets 30 Medals instead |
| DailySkipProduct, DailySkipRobux | DailySkip, 15 | product, R$ | SKIP on a daily card counts it as cleared, Medals and bonus included; an empty board refunds 15 Medals |
| DailyMapStyles | Mountains, Spiky | map styles | Each daily is fought on HILLY or SPIKY ground, picked at random per match; gentle ground made the bots too easy to hit and dodge. The Campaign keeps the default ground |
| Daily pool | Duel: Sniper Duel (no wind, Hard), Boss Brawl (260 HP boss), Frost Duel (Hard). Twist: Last Stand (35% start), Hurricane (wind x3), Running on Empty (fuel x0.25), Armor Up (armor refreshes twice as often), Repair Rush (Repair Orbs x4), Sudden Death (everyone on a third of their health). Outnumbered: Gang Up (1 vs 2 Normal and a Hard), Twin Trouble (1 vs 2 Normal), Hero Mode (1 vs 3 Easy, Repair Orbs x2), Bodyguard (you and an ally bot vs a 220 HP boss and a grunt) | stage | Thirteen stages, so a day's three rarely repeat. A stage may set `allies` (bots on your team), and `wind`, `fuel`, `startHealth`, `armorRegen` (armor refresh frequency) and `repairOrbs` (Repair Orb weight) multipliers |

### Boss Challenges (`ChallengeConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Challenges | BossEasy, BossNormal, BossHard | challenge | One giant boss each, solo or a party; plays and pays as the practice duel, so it can't be farmed |
| boss.healthPerPlayer | Easy 2.25, Normal 3, Hard 4 | x TankConfig.MaxHealth per player | Uneven teams alternate turns (A, B, A, B), so the boss fires once per player turn and its health must grow with the party; solo Easy is 337 HP, a party of four on Hard 2400 HP (plus hero armor, +25 per player past one) |
| boss.scale | 2 (all three) | x tank size | Drawn twice as big and hit as big (hitbox grows by (scale - 1) x Hitbox.HalfWidth on every side), so it is easy to hit but has to be worn down; its shots leave its longer barrel |
| boss.skill | Easy, Normal, Hard | StageConfig.Skills hand | Aim gets sharper with the difficulty |
| boss.level | 20, 50, 90 | level | Shown on its name card only: its weapons are its signature list |
| boss.weapons | Easy KnockKnock, PopcornParty, BloomBoom; Normal PorcuPop, PencilPop, DirtShark, SteelStampede; Hard CrayonRain, SpaceSnacks, BunkerBuster, SteelStampede | weapons | Its draft hands come from these only (beside PopShot), so every special it fires is a strong one |
| boss.skinId, explosionId | Arcade; GalaxyGulp on Normal and Hard | ids | Big Bertha's look |

### Watching games (`SpectateConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Enabled | true | - | Players may watch a game in progress on this server from PLAY HERE (admins always may) |
| MaxWatchersPerMatch | 8 | watchers | Every watcher gets every packet of the match; caps the extra traffic per game |
| Watchable | Real, Custom, Bot, Stage on; Solo, First off | practice kind | The first match is a scripted tutorial and a solo training round has nothing to watch |
| TestRange | false | - | An admin's `/testrange` is a weapon test, not a game |
| FriendsOnlyByFriends | true | - | A friends-only room's game is listed only to friends of one of its players; false hides it from everyone |
| RequestGap | 1 | s | Least time between one player's watch requests |
| ListGap, ListRefreshSeconds | 2, 5 | s | Least time between asks for the games-in-progress list; how often PLAY HERE asks while open |
| AdminListGap | 1 | s | Least time between an admin panel's asks for every player's state (it asks every 1.5 s while open) |

## Weapons

### Weapons (`WeaponConfig`)

Ammo is the number of shots a hand card of that weapon gives (see [Weapon draft](#weapon-draft-draftconfig)); Pop Shot
is unlimited. Damage is `damage` (the designer's A) / `maxDamage` (B): A is the peak of an ordinary blast, B the peak
of a direct tank hit or a weapon's full bonus. A weapon that fires several blasts gives each a share of A and B. Rules
and behaviours: [WEAPONS.md](WEAPONS.md).

| Weapon | Unlock | Rarity | Ammo | Damage A / B | Radius | Crater | Speed | Behaviour and `tune` | Why |
|---|---|---|---|---|---|---|---|---|---|
| PopShot | 0 | Common | unlimited | 40 / 48 | 12 | 9 | 1 | Impact | Always available; the baseline every other weapon is measured against |
| TripleScoop | 0 | Common | 6 | 51 / 66 | 9 | 7 | 1 | Spread: count 3, spread 4, share 1 / 3 | Each scoop deals a third; all three on one tank match a strong single hit |
| TickTock | 0 | Common | 6 | 48 / 52 | 12 | 9 | 1 | Roller: fuse 1.5, hop 12, stopWhenSlow 0, fullSpeed 0, snoozeRadiusMul 1.15, snoozeReach 5, snoozeDepth 1 | Spec: a light hop then a roll, blowing 1.5 s after landing; rewards reading slopes. Rolling into a tank counts as a direct hit, so anything up to about 50 studs short paid B; B 58 made a free Common the best sloppy weapon (about twice Pop Shot's average within 40 studs), 52 keeps the roll worth it. Snooze: run out in a dip (ground 1+ stud higher 5 studs to both sides) and the blast is 15% wider, so rolling it into a valley or crater pays; about +3 to +4 damage on a tank near the edge |
| DonutDash | 0 | Uncommon | 5 | 40 / 46 | 11 | 8 | 1 | Roller: fuse 2, stopWhenSlow 0, fullSpeed 40 | Spec: bursts after 2 s of rolling or on a tank; the blast grows from A toward B with peak roll speed (full at 40 studs/s). Players called it OP: a 2 s roll reaches about 70 studs on the flat and rolling into a tank is a direct hit, so a landing anywhere that far short paid B. 48 / 55 -> 40 / 46 (upgrades 40-48): the roll still pays, under a Pop Shot direct hit |
| YoYo | 0 | Uncommon | 5 | 48 / 57 | 9 | 6 | 1 | YoYo: distance 30, speed 45, share 0.5, missBonus 1.5 | Contact hits only, half A each way along a 30-stud run; a tank caught both ways takes A. No crater (spec). Walk the dog: an out leg that touches nothing returns 30 studs past the landing spot and back at 1.5x (0.75 A, 36), so overshooting a tank still pays, but less than catching it both ways |
| DragonSneeze | 12 | Uncommon | 5 | 56 / 70 | 34 | 0 | 1 | Cone: halfAngle 22, rays 7, minRange 0.4 | No flight: a cone of vapour from the barrel, strongest up close; power sets its reach from 40% to the full 34 studs and the ground blocks it (7 rays); no crater and no burning ground; never hits its shooter |
| BubbleTrouble | 16 | Rare | 4 | 46 / 54 | 13 | 6 | 0.8 | Float: hover 3, armSeconds 0.6, timeout 2.5, trigger 16 | Normal arc; hovers 3 studs over where it lands and pops after 0.6 s if an enemy is within 16 studs, else after 2.5 s. Never digs (crater unused). The pop is never a direct hit, so B only shows on the weapon cards; it was 42, below A, and read as "46-42 DMG" |
| PopcornParty | 24 | Uncommon | 5 | 50 / 65 | 7 | 5 | 1 | Sequence: count 5, gap 0.2, share 0.2, stackRadius 3, stackBonus 0.15 | Five kernels 0.2 s apart (a close procession) at a fifth each; later kernels fall into the earlier craters. Extra butter: a kernel within 3 studs of an earlier landing deals 15% more; on a steady aim that is kernels 2 to 5, so a full volley is 1.12x (B 73 on a tank; 25% made it out-damage its tier) |
| SproutScout | 28 | Rare | 4 | 34 / 36 | 9 | 16 | 1 | Mound: plantSeconds 0.5 | Plants for 0.5 s, then adds a 16-stud mound instead of a crater; the small blast is a bonus |
| BloomBoom | 32 | Rare | 4 | 60 / 72 | 8 | 6 | 1 | Bloom: openDelay 0.6, petals 4, petalSpread 80, petalSpeed 38, share 0.35 | Opens for 0.6 s, then four petals at 35% each over an 80-degree fan: two each way, the outer pair about twice as far as the inner (24 vs 11 studs on flat ground). The landing makes no blast and one tank catches two petals at most, so at a quarter each a direct hit dealt about 23, half a Pop Shot; 35% brings it to about 31, a near-side landing about 37 |
| KnockKnock | 36 | Rare | 4 | 54 / 62 | 10 | 13 | 1 | Breach: gap 0.35, firstShare 0.35, secondShare 0.65, secondCraterMul 0.7, directBonus 0.1 | Orange 35% blast opens the ground; the blue charge waits 0.35 s in the hole, then flies on at 65%, or 75% after the orange charge hit a tank directly (who's there) |
| PorcuPop | 40 | Rare | 4 | 64 / 80 | 10 | 8 | 1 | Quills: quills 8, fan 160, range 36, speed 90, share 0.75, quillShare 0.35, quillRadiusMul 0.45 | No blast and no crater: a tank it lands on takes a 75% poke of A (48, a Pop Shot direct hit; 60% was 38, so against one tank it was weaker than the free weapon); eight straight 36-stud quills over a 160-degree fan around the struck surface's normal poke each tank they hit once at 35% |
| ZippyZipper | 44 | Rare | 4 | 60 / 72 | 8 | 6 | 1 | Zipper: count 5, step 7, gap 0.18, share 0.3, notchMul 0.5 | Five 30% blasts, 7 studs apart, 0.18 s apart, in the direction of travel; half-size craters read as shallow notches |
| PencilPop | 48 | Epic | 3 | 74 / 80 | 5 | 3 | 1.45 | Impact: windMul 0.4, powerBonusFrom 0.75, powerBonus 0.15 | 1.45x speed, 0.4x wind, 5-stud splash and a tiny chip of ground: a sniper weapon. Sharp pencil: a direct hit fired at 75%+ of `PowerMax` deals 15% more (B 92), rewarding long, flat shots |
| GooBoo | 52 | Rare | 4 | 54 / 57 | 11 | 8 | 1 | Sticky: fuse 1.2 | Sticks for 1.2 s; stuck to a tank it bursts as a direct hit wherever that tank is |
| DirtShark | 56 | Epic | 3 | 62 / 66 | 12 | 11 | 1 | Burrow: distance 30, speed 40, depth 3.5, tunnel 1.5 | Swims level 30 studs underground and erupts under the first enemy it passes (a direct hit, B); 45 made any landing up to about 50 studs short a full hit; `tunnel` is also the radius of the drawn tunnel (visual only; the ground above is not dug) |
| BubblegumBoom | 60 | Rare | 4 | 52 / 60 | 12 | 8 | 1 | Pull: pullRadius 38, pullDistance 12, gap 0.7 | Pulls tanks within 38 studs up to 12 studs inward, pops 0.7 s later; catches its shooter too |
| DuckDrop | 64 | Epic | 3 | 60 / 75 | 8 | 6 | 1 | Drops: count 5, spacing 9, delay 0.5, height 40, fallSpeed 13, windMul 0.3, share 0.4 | Marker shot shows five targets 9 studs apart; five parachute ducks drift down from 40 studs at a steady 13 studs/s (about 3 s, slow enough to read) at 40% each. The ducks take 0.3x wind while falling (about 12 studs of drift at full wind 14, a little over one spacing); the targets are planned where they really land |
| SpringChicken | 68 | Epic | 3 | 68 / 80 | 13 | 10 | 0.95 | Bounce: bounces 3, keep 0.7 | Explodes on the third touch (spec); each of the two bounces moves the blast half of the way from A to B |
| CookieCrumble | 72 | Epic | 3 | 60 / 68 | 9 | 6 | 1 | Mines: count 4, spacing 10, hopSeconds 0.5, timeout 1.6, armSeconds 0.3, trigger 9, share 0.3, craterMul 0.5 | Four wedges 10 studs apart at 30% with half-size craters; 0.3 s fuse if an enemy is within 9 studs, else 1.6 s |
| UnicornDart | 76 | Legendary | 2 | 68 / 80 | 9 | 8 | 1.25 | Pierce: pierces 3, pierceShare 0.75, pierceLift 0.35 | Up to three pierced tanks take 75% of B each; after each pierce the dart levels out to 35% of its downward speed so it can reach the next tank; it vanishes in the ground with no blast (radius and crater unused) |
| KittyLitter | 78 | Legendary | 2 | 72 / 84 | 10 | 8 | 1 | Splitter: count 7, spreadSpeed 3, carry 0.15, share 0.2 | Seven pellets at a fifth each (1.4 A if all land) fall almost straight down from the apex in a narrow curtain; `carry` is the share of the capsule's sideways speed they keep. A late Legendary, not a starter: dropping from the apex is hard for a new player to control |
| PuppyPatrol | 80 | Legendary | 2 | 56 / 67 | 11 | 10 | 1 | Seeker: sniffRange 40, maxCorrection 10 | Falling, the first enemy below within 40 studs makes it turn once, up to 10 studs/s sideways; a small turn, not a homing missile. B was 50, below A, so a direct hit dealt less than a blast beside the tank; 67 is its level 4 value, as for most weapons |
| WheelieTrio | 83 | Epic | 3 | 63 / 75 | 9 | 7 | 1 | Wheels: speed 30, seconds 1.2, wait 0.4, share 1 / 3 | Left and right wheels roll 1.2 s (36 studs), the third waits 0.4 s then follows the shot direction; a third each, so all three on one tank is B. At 1.8 s (54 studs) two wheels found a tank from about 60 studs short, the most forgiving Epic |
| StompStack | 86 | Epic | 3 | 64 / 76 | 9 | 9 | 1 | Drill: count 4, step 7, gap 0.22, share 0.3, shaftMul 0.55 | Four 30% blasts, 7 studs deeper each, 0.22 s apart; 0.55-size craters dig a narrow shaft |
| CrayonRain | 89 | Epic | 3 | 72 / 84 | 12 | 9 | 1 | Shower: count 5, spread 10, scatter 6, scatterDelay 0.3, height 52, delay 0.4, showerShare 0.05, impactCrater 0.3, crayonRadius 0.5, crayonCrater 0.3 | The impact deals A even on a direct hit and digs only a tiny crater; the direct hit instead adds five 5% crayons over 20 studs around that spot (half radius, tiny craters), each landing up to 6 studs off its even spot and up to 0.3 s late (the server's roll, sent as the crayons' paths), so about three land on the tank: about 15 more (about 88 in all). Six crayons over 16 studs all landed on the tank (about 25 more, 97 in all) and fell as one neat row; players asked for a wilder, weaker rain. At 10% the six crayons added about 50 (122 in all: a two-hit kill on a full, armored tank, more than any Mythic's direct hit) |
| ZapBug | 92 | Legendary | 2 | 65 / 77 | 11 | 10 | 1 | Chain: range 60, delay 0.25, chainShare 0.6 | Only a direct tank hit counts: B on that tank, then a zap of 60% of A to the nearest second enemy within 60 studs; the ground fizzles it (radius and crater unused) |
| PiggyPlunge | 95 | Legendary | 2 | 70 / 80 | 14 | 14 | 1 | Bore: length 36, speed 60, boreRadius 2.6 | Bores up to 36 studs on along its incoming angle, then blasts; blows early on breaking out of the ground. `boreRadius` is only the radius of the drawn tunnel (visual; the ground above is not dug) |
| SpaceSnacks | 98 | Mythic | 1 | 88 / 96 | 11 | 10 | 1 | Waves: waves 3, perWave 2, spacing 5, stripGap 16, dropGap 0.2, waveGap 0.95, delay 0.6, height 58, slant 10, share 0.45, followShot 1 | Marker marks three strips 16 studs apart; a pair of meteors 5 studs apart hits each strip in turn at 45% each, so a tank in one strip takes about two hits, about 80 to 90, level with the War weapons (40% was about 70; 50% felt too strong); `followShot` 1 runs the strips (and the 10 studs/s `slant`) the way the marker flew instead of always left to right |
| SpookySurprise | 100 | Mythic | 1 | 80 / 92 | 46 | 0 | 1 | Ring: hollow 10, seconds 1.2 | The edge sweeps from 10 to 46 studs in 1.2 s and hits each tank as it passes, B at the inner edge down to A at the outer; tanks within 10 studs of the centre are safe; no crater |
| Variety | 15 (Starter Pack early) | Epic | 4 | 50 / 60 | 11 | 8 | 1 | Variety: weights 1 each; red redBite 1, redBites 3, redHopShare 0.45, redHopRadius 0.75, redHopReach 12, redHopHeight 7; yellow yellowBounces 3, yellowKeep 0.72, yellowSteer 0.5, yellowHopSpeed 26, yellowPopShare 0.15, yellowPopRadius 0.55; pink pinkTears 5, pinkTearEvery 0.22, pinkTearStart 0.35, pinkTearHeight 6, pinkTearCarry 0.15, pinkTearDrop 4, pinkTearShare 0.14, pinkTearRadius 0.45, pinkSplashShare 0.8, pinkSplashRadius 1.3; blue blueFuse 1, blueFullSpeed 40, blueChargeSpeed 22, blueRage 0.5, blueRageDistance 30, blueShove 8; party partyLevel 4, partyStagger 0.08, partySpread 14, partyPower 0.12, partyShare 0.4 | Designer ask: a random ball each shot, each doing what its face says and all seeking the nearest enemy a little, so a miss still pays something; at max level all four at once. Upgrades 50/54/57/61, blast 4-6, spread (redHopReach) 12-20. Players called it OP: red's hops and blue's charge home in and end as direct hits, so at 54 / 66 a landing up to about 40 studs off either side still paid 66-76 (about 60 on average, three times a Pop Shot's), from level 15, and the level 4 party pack averaged about 160 (a full tank) on a sloppy shot. Now: A / B 50 / 60; red's bite B (redBite 1, was 1.15) after hops of at most 12 studs (was 18); yellow 3 touches steering half way (was 4 at 0.75); blue charges 1 s (was 2.6, about 100 studs); party balls 40% each (was 55%). Sloppy average about 45, party about 90 |
| SteelStampede | War Crate | Epic | 1 | 72 / 90 | 7 | 7 | 1 | Zipper: count 5, step 6, gap 0.26, share 0.3, maxClimb 1 | A stampede of five blasts along the ground (full-size craters: no notchMul); the 0.26 s gap paces the charge at about 23 studs/s so the herd can be watched. It stops before a 6-stud stretch rising more than 1 (45 degrees, on the ground before the first blast): generated hills reach 1.3 (`HillMaxSlope`) and crater walls more, while tanks climb up to `MaxSlope` 6, so aim it along open or downhill ground |
| WarthogRun | War Crate | Epic | 1 | 80 / 95 | 10 | 9 | 1 | Drops: count 5, spacing 10, delay 1.2, dropGap 0.18, height 58, share 0.35 | A strafing run over the marked spot (no `fallSpeed`, so its bombs fall fast); `delay` is the jet's run-in after the flare lands and `dropGap` releases the bombs one by one in the direction the flare flew; upgrades widen `spacing` |
| BunkerBuster | War Crate | Legendary | 1 | 90 / 96 | 13 | 20 | 1 | Breach: gap 0.6, firstShare 0.3, secondShare 0.7, secondCraterMul 0.8, coverMin 5, openRadiusMul 0.75 | Cracks cover, then punches through; the 0.6 s grind in the hole is the build-up before the punch. Fired at open ground (the old ground nowhere 5 studs, about a hull's 5.25, above the first impact between the two impacts) the punch is 3/4 as wide (13 to 9.75 studs); a direct tank hit never counts as open |
| Doomsday | War Crate | Legendary | 1 | 92 / 100 | 18 | 24 | 0.9 | Impact: windMul 1.5 | The nuke: one huge blast whose 24-stud crater (Pop Shot: 9) visibly reshapes the map without swallowing it (30 dug too much and filled the screen); its damage reaches 18 studs, not the whole crater, and its peak matches the free Mythics, so a bought weapon is never a straight upgrade on what players earn (100 over radius 24 out-hit both Mythics: pay to win); 1.5x wind makes the one shot take skill |
| Skybreaker | War Crate | Mythic | 1 | 92 / 100 | 14 | 12 | 1 | Waves: waves 1, perWave 1, spacing 9, dropGap 0.2, waveGap 1, delay 0.9, height 58, share 1, shaftDepth 30, shaftRadius 7 | One huge laser strike from a giant satellite parked high over the marked spot that bores a shaft 30 studs straight down under its crater (`shaftDepth`/`shaftRadius`, extra carves in `Behaviors/Waves`); `delay` lets the satellite arrive and charge, and `share` 1 puts the whole damage in the one hit |

| Name | Value | Why |
|---|---|---|
| Default | PopShot | The always-available weapon, and the fallback look for anything new |
| EdgeDamageFraction | 0.3 | A round blast falls off linearly to 30% at its edge |
| PerkAmmoMinBase | 2 | A class's `AmmoAdd` only tops up weapons with at least two shots, so a 1-shot Mythic is never doubled |
| BounceMinSpeed | 30 studs/s | A bounce slower than this pops where it lands instead of dribbling along the ground |
| BounceLift | 0.75 studs | A bouncing shell restarts just above the ground so it cannot re-hit the spot it left |
| RollKeep, RollGravityMul, RollFriction | 0.65, 0.8, 9 studs/s² | Rollers keep two thirds of their landing speed, speed up downhill, and slow down on the flat |
| RollStopSpeed, RollMinSeconds | 3 studs/s, 0.5 s | A slow roller counts as stopped once it has rolled for half a second |
| SurfaceLift | 0.8 studs | Rollers, skimmers and mines ride just above the ground |
| DropSpeed | 25 studs/s | Starting speed of shells dropped from above; drops ignore wind so they land where they are aimed |
| PullEdgeMargin | 6 studs | A pulled tank never ends up against the map edge |
| MaxShotSeconds, MaxBlasts | 20 s, 40 | Hard caps so no shot can stall a turn |
| MaxHitDamage | 140 | Most one blast deals one tank after level, power bubble and Sudden Death multiply, so a x3 bubble or Sudden Death never one-shots a full tank (200 with armor, 150 in Sudden Death); fall damage is not capped |
| Visuals.ChainSeconds, PullSeconds | 0.45, 0.7 s | Client timings of the zap and pull effects |
| Visuals.ConeSeconds | 0.25 s | Dragon Sneeze's wind-up: air is sucked into the barrel (a Dragon skin's jaws gape) this long before it sneezes; the server waits this long before the cone blast |
| Visuals.SnapSeconds, PierceSeconds, GrowSeconds, GooSplatSeconds | 0.3, 0.35, 0.7, 0.25 s | Client timings of the gum snap, dart pierce flash, mound grow puff and goo splat |

Level weapons unlock by account level (`PlayerLevel.FromXp`). Paid routes also change shots: War Crate weapons, crate
weapons owned ahead of their level, Robux weapon upgrades and All Weapons
([MONETIZATION.md](MONETIZATION.md#designer-exceptions)). Ground added by a mound is clamped to `ArenaConfig.MaxHeight`,
and nothing digs below `MinHeight` (0, the void).

### Weapon upgrades (`WeaponUpgradeConfig`)

Weapon XP is 1 per point of damage dealt to an enemy tank (bots included; practice matches pay none), claimed on the
Weapons panel's WEAPONS tab, and saved per weapon in `WeaponLevels` and `WeaponXp`. Rules:
[WEAPONS.md](WEAPONS.md#upgrades). `Stats` holds the designer's damage, blast and spread for every weapon at levels 1
to 4; a shot scales the weapon's tuned values by level n over level 1. In a Beginner match, or any match with a player
below level 10, every tank fights at level 1 (`RoundConfig.WeaponLevelCapBelowLevel`).

| Key | Value | Unit | Why |
|---|---|---|---|
| MaxLevel | 4 | level | Every weapon starts at level 1; three upgrades |
| Levels[2..4].xp | 500, 6,000, 18,000 | total weapon XP | The same for every weapon. Level 2 comes quickly (about 10 good hits); levels 3 and 4 are long goals (about 120 and 360 good hits), fed by damage and the Universal Crates' weapon XP |
| Levels[2..4].product | `WeaponUpgrade2/3/4`: 399, 899, 1,499 | R$ | The Robux SKIP for each level |
| Stats.*.damage | e.g. Pop Shot 40, 43, 45, 48 | damage | Designer's values, used as a ratio: level 1 equals `WeaponConfig.damage`, and a shot's A and B both grow by level n over level 1 (Pop Shot level 4: x1.2). Level 4 is not tied to `maxDamage` |
| Stats.*.blast | e.g. Pop Shot 6, 7, 7, 8 | growth | Designer's values, used as a ratio on the tuned radius and crater (Pop Shot level 4 is x1.33) because their scale differs from the arena's studs |
| Stats.*.spread, spreadKey | e.g. Triple Scoop 12, 12, 16, 20 on `spread` | growth | Designer's values, used as a ratio on the named tune value; weapons without a width knob ignore it |

### Weapon mastery (`MasteryConfig`)

Every weapon earns the same three stars, in order, from the MASTERY popup on the Weapons panel. A star needs both its
tasks done and the weapon at the star's level, then is claimed for its reward. Counters are lifetime: shots from
`WeaponUses`, damage and kills on enemy tanks (bots count, as for weapon XP) in `WeaponMastery`; stars are saved in
`WeaponStars`. Stars add no power: each gives the weapon's shells a trail.

| Star | Needs | Tasks | Reward | Trail | Why |
|---|---|---|---|---|---|
| 1 | Weapon LV 2 | Fire 25 shots; deal 1,500 damage | Wheel Spin + 25 Medals | gold | About 25 matches with the weapon |
| 2 | Weapon LV 3 | Destroy 8 tanks; deal 6,000 damage | Rare Crate + 2x Medals for 15 minutes | rainbow | About 100 matches: marks real use |
| 3 | Weapon LV 4 | Destroy 25 tanks; deal 18,000 damage | Epic Crate + 1 Key + Pick Any Card | flame | About 300 matches: the long goal for a favourite weapon |

Tasks count before the weapon reaches the level; the star is claimable once both are true (`WeaponMasteryService`
checks the level on claim).

### Weapon sounds (`WeaponSoundConfig`)

Which sound each weapon plays is in [AUDIO.md](AUDIO.md#weapon-sounds).

| Value | Setting | Why |
|---|---|---|
| ShellWhistleMinFlight, ShellWhistleLoop, ShellWhistlePitch | 0.8 s; 3.4 to 4.9 s; 0.8x to 1.3x | The lead shell of every barrel shot that flies 0.8 s or more carries a quiet whistle (the clip's steady stretch, wrapped round) whose pitch follows its height, up to the top of the arc and back down, cut at the landing. The old whoosh played only on long, steep falls and testers found flights silent; a whistle that only rose to the landing missed the climb |
| ReferenceRadius | 12 studs | A Pop Shot-sized blast plays at normal volume and pitch |
| RadiusVolumeMin, RadiusVolumeMax | 0.7, 1.25 | Impact loudness follows the square root of radius over the reference; a higher top pushes big blasts into clipping |
| RadiusPitchMin, RadiusPitchMax | 0.8, 1.15 | Bigger blasts sound lower |
| SubBlastVolume, SubBlastGap | 0.55, 0.4 s | Chains stay readable and the last blast is never dropped by the throttle |
| EarDepth, EarSpread, EarReach | 8 studs, 9 studs, 3 screen half-widths | Folds the far arena into hearing range; on-screen sounds pan by side |
| `PREMIUM_VOLUME` (a local constant) | 1.1x | War Crate weapons sound heavier; kept low because the radius scale already makes their booms loud |

### Sound mix (`SoundMixConfig`)

How every clip's loudness is built is in [AUDIO.md](AUDIO.md#mix). Levels are Roblox `Volume` units (0.5 is the
engine default).

| Value | Setting | Why |
|---|---|---|
| SfxHeadroom | 0.5 | The effects group plays at 0.5 x Master x Sfx. About 6 dB down, so players don't have to turn their devices down to 20-40% |
| MusicHeadroom | 0.16 | Music sits about 11 dB under a blast (0.041 against 0.144 at default sliders); testers found 0.3 still too loud, then asked for 0.2 less a fifth, so a full slider plays what 80% did. At 0.4 a song (0.4 x 0.26 = 0.1) played louder than a button click (0.086), so testers heard no UI sounds at all |
| OceanVolume | 0.12 | The lobby ocean bed, inside the music group |
| MaxClipVolume | 1 | Upper limit on one clip after level, bus and caller scale, so stacked multipliers can't clip; the group's limiter catches peaks. At 0.75 it held the quiet engine loop down |
| DefaultLevel, DefaultBus | 0.4, Ui | Any sound without its own level or bus |
| Buses Ui, Arena, Reward, Sticker | 1, 1, 0.8, 0.7 | Clicks, hovers and panel pops at their own levels: the click is a 0.03 s tick and the hover 0.13 s, so they read quieter than their number, and at 0.6 they were lost under the music. Reward chimes just under gameplay |
| Levels | 0.25 to 0.65 per name | ButtonClick 0.55 and UI_Hover 0.3 (at default sliders about 0.18 and 0.1, against a song's 0.077), Shell_Whoosh 0.25 (it repeats), booms 0.4 to 0.45, Turn_Start 0.5, Shell_Whistle 0.25 (it runs the whole flight, so it stays under the blasts), Tank_Moving 1 (a quiet recording, lost under the music lower) |
| SfxLimiter | on, -12 dB, 4:1, 5 ms attack, 0.25 s release | Soft peak limiter on the effects group for a kill, its death boom and a layer landing together |
| MusicDuck, MusicDuckHold, MusicDuckRelease | 0.55x, 0.6 s, 1.2 s | Music dips about 5 dB under big booms (MusicDuckOn: Blast_Big, Blast_Doom, Doom_Boom, Tank_Kill, Match_Win, Match_Lose), then eases back |
| Throttle.HoldSeconds | 1 s | A copy counts toward its name's cap only for its first second; long tails (Blast_Small rings 3.8 s) must not lock out the next blasts |
| Throttle.CrowdStart, CrowdDuck | 6 clips, 0.7x | Past six live clips, new ones play 3 dB softer |
| Throttle.DefaultGap; Gap UI_Hover, UI_Pop, Timer_Tick, Angle_Adjust, ButtonClick, MoneyLand, Chaching, Notification | 0.06; 0.08, 0.05, 0.1, 0.08, 0.04, 0.13, 0.12, 0.25 s | A restart of the same name inside its gap is dropped, so hover sweeps, pop bursts and coin showers don't machine-gun |
| Throttle.DefaultMaxLive; MaxLive UI_Hover, Tank_Kill, MoneyLand, Chaching | 4; 2, 2, 3, 2 | Limits how many copies can sound at once |
| Throttle.Duck | 1, 0.7, 0.5, 0.4 | Each copy of a name already sounding plays the next one softer |

### Weapon preview range (`WeaponRangeConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| ShooterX, TargetX | 220, 270 | studs (arena x) | 50 studs apart: far enough for an arc, close enough to frame between the panels |
| DrawFrom, DrawTo | 156, 340 | studs (arena x) | The drawn stretch of the strip (184 studs, centred on 248 so the Stage's centre still maps to it), roomy enough for rollers, bouncers and long shots; matches the `Lobby/WeaponRange/Stage` length |
| GroundHeight | 20 | studs | Flat base height of the strip, with room below for craters |
| Bumps | at 245 (4 high, halfWidth 11), at 292 (3 high, halfWidth 9) | studs | Small humps (22 and 18 studs wide) so ground weapons and lobs have something to work with |
| Wind | 0 | wind | A showcase shot reads clearest without wind |
| ShooterId, TargetId | -10, -11 | id | Negative so they never collide with a real account or the bot (-1) |
| AngleLow, AngleHigh | 20, 80 | deg | Elevations tried toward the dummy |
| AngleSteps, PowerSteps | 13, 12 | samples | Coarse search grid before one refine pass, as the bot does |
| PlansPerFrame | 12 | shots | Simulated shots per server frame, so building a preview never hitches |
| DamageWeight, SelfHitWeight | 10, 60 | score per damage | The preview hits the dummy hard and never hurts the shooter |
| HeightWeight | 0.3 | score per stud | Among equal hits the flatter arc wins, so it stays in frame |
| StageWeight, MaxStages | 120, 8 | score per stage | Rewards showing the weapon's trick (each projectile after the first, each bounce, each real blast), so bouncers bounce and rollers roll instead of just hitting the dummy |
| TimeScale | 0.7 | share of real time | Range shots (flight, launch delays, blasts) play slower than a match so splits, bounces and drops can be read; short effect tweens stay real time |
| SlideSpeed | 6 | per second | Tanks glide to a new spot (the next weapon's dummy spot, a loop reset, a pull) instead of popping there |
| FrameMaxHeight | 42 | studs above ground | The camera frames lobs only this high; a taller apex leaves the frame briefly instead of shrinking the whole shot |
| TouchStuds | 1.5 | studs | A dip of the lead shell this close to the ground counts as a bounce |
| OffStripWeight | 15 | score per stud | Penalty for a shot going past either end of the drawn strip |
| Setups | per weapon | studs / score | Dummy position (`targetX`), trick weight (`stageWeight`) and further dummies (`extras`) per weapon: Zap Bug 258 + 286 (a second enemy to chain to), Unicorn Dart 260 + 275, 290 (a row to pierce), Bubblegum Boom 262 + 290 (two tanks to pull), Spooky Surprise 258 + 284 (the ring passing two tanks), Dragon Sneeze 246 (short reach), Yo-Yo 262, Tick-Tock and Donut Dash 282, Wheelie Trio 290, Spring Chicken 288, Dirt Shark 286, Piggy Plunge 284 (trick 400), Zippy Zipper 284, Steel Stampede 300 (far, so the tanks have room to charge out of the shell); the rest use TargetX |
| RequestGap | 0.2 | s | PacketGuard gap on `RequestWeaponPreview`; quick card switching still gets through |
| WarmDelay, WarmGap | 5, 0.1 | s | The server builds every weapon's level 1 preview in the background after it starts, so the first pick is instant |
| PreloadDelay, PreloadSeconds | 3, 2 | s | The client downloads the sound effects in the background after joining (models and effects are not preloaded, to save memory on phones); a weapon's first preview shot waits up to 2 s for its own models and effects, which otherwise draw nothing until downloaded |
| RequestTries, RetrySeconds | 3, 4 | tries, s | The client re-asks if a reply is lost |
| DummySkin, DummyAngle | Scrapyard, 150 | skin, deg | The dummy looks like a scrap target and faces the shooter |
| RestAngle | 12 | deg | Barrel rest before each shot, so the aim swing reads |
| GlideSeconds | 1.1 | s | Not read |
| AimSeconds | 0.7 | s | Turret swing before firing |
| HoldSeconds | 2.4 | s | Pause after the last blast before the loop restarts; long enough for big blasts (Doomsday) to finish |
| ExplosionHoldSeconds | 2.5 | s | Explosions tab: each burst of the style over the dummy (effect only, no shot) plays out this long before RestSeconds and the next |
| RestSeconds | 4 | s | The tanks idle after each reset before the next shot, blast or emote (the first plays at once), so the preview never spams |
| FadeSeconds | 0.45 | s | Craters refill (with a little overshoot) before the next shot |
| RecoilStuds, RecoilSeconds | 1.2, 0.25 | studs, s | Same barrel kick as the arena |
| SettleSpeed | 10 | 1/s | How fast a tank settles into a new crater |
| FitPadding, FitMargin | 8, 1.15 | studs, x | Room around the shot's path and blasts in the framing |
| GroundShare | 0.2 | fraction | The range's ground line sits this share up from the bottom of the range window, so the shot gets the sky; the camera backs off if the shot's top would leave the window |
| ClearRegion | left 0.31, right 0.97, top 0.1, bottom 0.68 | screen fractions | Fallback only: the shot is framed into the showing panel's `range_window` (its on-screen rectangle), and into this region when a panel has none |
| MinDistance, MaxDistance | 48, 125 | studs | Camera distance limits; at 125, framed anywhere the shots reach (centre about world x 760..860), the range window still sees only the range, its island and the painted backdrop on screens from 16:9 to 21:9 (the backdrop is 480 x 268 studs; the plateau runs on to x 656..964 and the island to 642..978) |
| FocusRadius, FocusFarIntensity, FocusNearIntensity | 40, 0.12, 0 | studs, 0-1, 0-1 | Depth of field while the range shows: the focus follows the strip, everything within 40 studs of it is sharp and only the far horizon softens. The lobby's own `DepthOfField` values return with the camera |
| FitSeconds | 0.8 | s | Camera reframe when switching weapons |
| KitMaxDistance | 230 | studs | Furthest the camera pulls back for a weapon's own camera move (`FxCamera.Frame`: Skybreaker's satellite, Warthog Run's jet) |
| KitGlideSeconds | 0.35 | s | Camera glide to a weapon's own camera move |
| KnockPerDamage, KnockMax, KnockSeconds | 0.03, 1.6, 0.35 | studs per damage, studs, s | The dummy jolts away from a hit, more for big hits |
| FlashSeconds, FlashColor | 0.3, (255, 80, 60) | s, colour | The dummy's red hit flash |
| Showcase.Yaw, Showcase.BarrelAngle | -35, 22 | deg | The TANKS tab shows your tank three-quarters on, front toward the camera, barrel slightly up |
| Showcase.Pitch | 24 | deg | The camera looks down on the tank from above instead of the range's near-level view |
| Showcase.ClearRegion | left 0.33, right 0.97, top 0.06, bottom 0.7 | screen fractions | The tank fills the open middle of the screen, right of the info column and above the dock, with no window around it |
| Showcase.Padding, Showcase.MinDistance, Showcase.MaxDistance | 1.5, 10, 32 | studs | The tank is framed big into that region, with a little room around it |
| Showcase.DragDegreesPerPixel, Showcase.TurnSpeed | 0.45, 14 | deg per px, 1/s | A drag across the window turns the tank under the finger |
| Showcase.ReturnDelay, Showcase.ReturnSpeed | 2.5, 3 | s, 1/s | After a drag the tank eases back to its showcase angle; entering the tab it turns into it from side-on at the same pace |
| Showcase.UnturnSeconds | 0.6 | s | Leaving the tab, the tank turns back side-on for the shot instead of snapping |
| Showcase.DriveOutDistance, DriveOutSeconds, TurnShare | 40, 0.8, 0.5 | studs, s, share | Picking another skin: the old tank turns side-on over the first half of the drive and drives off right along the strip, out of shot |
| Showcase.DriveInDistance, DriveInSeconds | 24, 1.0 | studs, s | The new skin drives in from 24 studs left of its spot (x 196) and brakes on it (`ShooterX`); `ShooterX - DrawFrom` caps the distance so it never leaves the ground |
| Showcase.Pad.Radius, Lift, Thickness, RimWidth, EdgeStuds | 9, 0.45, 0.7, 0.7, 1.5 | studs | The garage turntable under the showcased tank: rises out of the strip as the TANKS tab opens, turns with the tank, sinks away for shots; a skin driving out rolls down off its edge |
| Showcase.Pad.RiseSpeed, Bolts, GlowTransparency | 8, 12, 0.35 | 1/s, count, share | How fast the pad rises and sinks, the bolts round its rim (they show it turning), and its soft blue glow ring |
| SegmentStuds | 1 | studs | Width of one ground piece; finer looks smoother but costs parts |
| GroundStyle | Meadow | `SceneryConfig.VectorGrounds` | The strip copies that arena ground's dirt, strata, grass lip, scallops, tufts and crater crust, so it reads like a match |
| GrassOverlap | 0.3 | studs | Grass pieces overlap so the slope seams never show |
| StrataBases | 17, 13.5 | studs (arena y) | Strata lines, top first, inside the dirt that shows above the lobby grass (the strip top is 20) |
| DigDepth | 0.4 | studs | Ground that sank this far loses its grass for the scorched crust; raised ground keeps it |
| DecorSeed | 4117 | seed | Scallop and tuft layout, the same every time |
| TuftRows | z 4.6 / 1.5 / -2.5, spacing 2.6 / 5 / 6, scale 1 / 0.9 / 0.85 | studs, x | Grass tufts along the front lip and across the top |

## Rewards and economy

Rules: [ECONOMY.md](ECONOMY.md) and [PROGRESSION.md](PROGRESSION.md). Robux prices are targets; the price set on the
Creator Dashboard is what is charged.

### Match rewards (`GameConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Payouts.ByTurns | 1 turn = 3, 3 turns = 5, 5 turns = 8 | Medals | Staying in the fight pays most |
| Payouts.WinBonus | 4 | Medals | Added for a win (every player on a winning team), before boosts |
| Payouts.DamagePerMedal, PerKill, PerformanceCap | 50, 1, 6 | damage, Medals, Medals | One Medal per 50 damage to enemies and one per kill, at most 6 a match, before boosts and the leaver cut: longer matches with more fighting pay more, but no match farms more than 6 |
| Payouts.LeftMultiplier | 0.25 | x | A player who left or was dropped keeps a quarter, rounded down (0 under 3 turns, 1 at 3-4, 2 at 5 or more), before boosts |
| Payouts.PremiumMultiplier | 1.1 | x | Roblox Premium members' match Medals, after the best boost; small, since Roblox also pays the game for Premium playtime |
| Payout multipliers | max(boost tier, VIP, gift boost) x Premium x friends | x | Applied once, to match Medals only. Only the biggest of the tier, VIP and the gift boost counts (multiplied together they would reach 32x). Friends add 5% each (`FriendBoostService`); the gift boost is `RewardsConfig.CoinBoost` |
| CoinsPerMedal | 100 | Coins | Saves that still hold Coins convert at this rate, once, on load |
| Experience | round 40, win 120, kill 30 | class XP | XP for the class of the tank used |
| AccountXp | participation 30, 0.2 per damage (cap 250), kill 20, win 60, left x0.25 | account XP | A typical match pays about 80, so level 2 takes one match and level 10 (950 XP) about 12. No purchased multiplier applies, because the account level unlocks weapons |
| Rank.Thresholds, PointsPerStat | 0, 300, 900, 2,000, 4,000, 7,000, 11,000, 17,000, 25,000, 36,000; wins 60, kills 25, matches 10 | points | A ladder over lifetime stats |
| Badges | first win, 25 wins, 50 kills, 100 matches | stat | Ids are 0, so no badge is awarded yet |
| Data.AutosaveSeconds | 120 | s | Profiles save at least this often |

### Permanent boosts (`BoostConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| CurrencyBoost, XPBoost tiers | 2x, 4x, 6x, 8x at 9, 29, 69, 129 | x, R$ | Permanent match Medal and account XP multipliers bought one tier at a time; 8x is the cap so the economy can't break. The profile saves the tier index, so tiers stay in ascending order and are never removed. `Price` is display only |

### Tank classes (`ClassesConfig`, `ShopConfig`)

| Class | Base perks | Per class level | Price | Why |
|---|---|---|---|---|
| Standard | none | health +1% | free | Baseline |
| Heavy | health x1.4, speed x0.7, fuel x0.8 | health +2% | 12 Medals | Tough but slow to reposition |
| Scout | health x0.8, speed x1.3, fuel x1.6 | fuel +3% | 20 Medals | Fragile, repositions every turn |
| Sapper | blast radius x1.2, +1 shot per hand card | blast radius +1% | 28 Medals | Reshapes the ground |
| Marksman | damage x1.2, health x0.9, fuel x0.8 | damage +1% | 36 Medals and 10 wins | Rewards experienced players |

Class levels run to `MaxLevel` 10; the XP from one level to the next is `XpBase` 120 x `XpGrowth` 1.45^(level - 1). No
screen sells or equips a class today, so every player plays Standard ([PROGRESSION.md](PROGRESSION.md#tank-classes)).

### Match offers (`MatchOffersConfig`)

Robux offers around a match; each is a button the player chooses, never a popup (research: prompts on reward
screens drive players away, opt-in ones don't).

| Key | Value | Unit | Why |
|---|---|---|---|
| DoubleMedals.Robux, MinMedals, WindowSeconds | 5, 5, 120 | R$, Medals, s | An impulse price; shown only when the match paid at least 5 Medals, for 2 minutes after the payout, once per match |
| BotTakeover.Robux | 9 | R$ | Cheap enough to buy on the spot after being destroyed; once per match |
| BotTakeover.Medals | 39 | Medals | The same takeover without Robux, at a steep price so spending the Medals is a real choice (a match pays about 5-15); refunded if the bot is gone by the time it lands |
| SpectatorAirdrop.Robux, Medals | 5, 25 | R$, Medals | A destroyed player can still play a part: CALL IN AN AIRDROP on the spectate panel buys a crate that appears at once at a random spot, with no jet or parachute. An impulse price; the Medal one is about two matches' pay. Unlimited, capped by `AirdropConfig.MaxActive` crates on the map. Refused in Sudden Death, while `AirdropConfig.MaxActive` crates are down, in the first match and the test range; a paid call with no open ground comes back as Medals (the Robux one at 5) |
| StageRespawn.Robux, ContinueSeconds, PromptGraceSeconds | 15, 10, 30 | R$, s, s | A stage run is worth more than a takeover; 10 s to decide, and opening the purchase prompt holds the countdown 30 s so paying never races it; unlimited, each one paid |

### Crates and shop (`CrateConfig`, `PremiumShopConfig`, `MedalPriceConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Crates order | Weapons Crate, War Crate, Skin Crate, Premium Skin Crate, Blast Crate, Premium Blast Crate | order | How the shop lists them |
| Crates.Skin packs (Premium Skin Crate) | 1 = 99, 10 = 899, 100 = 7,999 | R$ | Designer spec; bulk packs are about 9% and 19% off |
| Crates.Skin weights | Pirate 58, Balloon 25, Pixel 10, Arcade 5, Dragon 0.5 | weight | Designer spec, with the rarest drop at 0.5. Every crate shows each drop as weight / its crate's total (98.5 here; the Medal crates' totals include their jackpot) |
| Crates.FreeSkin weights | Cardboard 30, Scrapyard 22, Wooden 16, Brick 11, Pencil 8, Garden 5, Snow 3.5, Burger 2.5, Roadwork 1.5, Bumper 1 | weight | Designer spec, with Bumper at 1 so the top skin is a chase, not a lottery (about 100 crates). The weights total 100.5, plus 0.295 of jackpot (100.795) |
| Crates.Explosion packs (Premium Blast Crate) | 1 = 99, 10 = 899, 100 = 7,999 | R$ | Designer spec |
| Crates.Explosion weights | GalaxyGulp 58, DragonHiccup 30, JackpotJamboree 10, RoyalCatastrophe 0.5 | weight | Designer spec, with the rarest drop at 0.5 |
| Crates.FreeExplosion weights | ClassicKaboom 45, BubbleBurst 28, SlimeSplash 15, FrostyFizzle 7, PetalPop 3, PartyPoof 0.5 | weight | Designer spec, with the rarest drop at 0.5. The Blast Crate adds 0.275 of jackpot (98.775); the Effect Crate item rolls these drops without it |
| Crates.War packs | 1 = 499, 10 = 4,499, 100 = 39,999 | R$ | Designer spec |
| Crates.War weights | SteelStampede 58, WarthogRun 25, BunkerBuster 10, Doomsday 5, Skybreaker 0.5 | weight | Rarest last, matching each weapon's rarity |
| Crates.War duplicateMedals | SteelStampede 100, WarthogRun 150, BunkerBuster 250, Doomsday 400, Skybreaker 800 | Medals | A 499 R$ crate is worth about 1,250 Medals at bundle rates; a duplicate gives back under 10% for the commonest and at most about two thirds for the rarest |
| Crates.Weapon weights (by rarity, each weapon) | Common 15, Uncommon 6, Rare 0.5, Epic 0.25, Legendary 0.1, Mythic 0.03 | weight | The 31 free weapons (3 Common, 4 Uncommon, 8 Rare, 9 Epic, 5 Legendary, 2 Mythic) total 75.81, so each Common weapon shows 19.8% and each Mythic 0.04%: the rare weapons stay a chase |
| Crates.Weapon duplicateXp (by rarity) | 250, 500, 1,000, 1,500, 2,500, 4,000 | weapon XP | Most rolls are weapons a player already has, so a duplicate levels that weapon up instead of paying Medals |
| Free skin / free explosion duplicateMedals | 15, 15, 15, 15, 15, 25, 25, 40, 40, 75 (skins); 15, 15, 15, 25, 40, 75 (blasts) | Medals | A duplicate pays back 10% of the 150-Medal crate for the commonest and half a crate for the rarest; a crate rolled with everything owned returns about 16 Medals. The commonest were 10 (7%) while the Dupe Meter made up for it; with the meter off they pay a little more |
| Premium duplicateMedals | Skins 25, 40, 60, 100, 200; blasts 25, 40, 60, 200 | Medals | A 99 R$ crate is worth about 250 Medals at bundle rates; the commonest duplicate gives back 10% of that, the rarest under one crate |
| Cosmetic crate price, Weapons Crate price | 150 (10 for 1,350); 100 (10 for 900) | Medals | Skin and blast crates are the rare, pricey treat; the Weapons Crate costs less since a weapon already owned still pays weapon XP, but not so little that it undercuts the Universal Crate's weapon XP |
| Weapons Crate odds (WEAPON_CRATE_ODDS) | Common 13, Uncommon 6.5, Rare 0.8, Epic 0.4, Legendary 0.15, Mythic 0.05 | weight per weapon | Slightly better than the base free-weapon odds (15, 6, 0.5, 0.25, 0.1, 0.03) the Universal Crate uses, to pay for the higher price |
| Medal crate jackpots (WEAPON_JACKPOT, SKIN_JACKPOT, EXPLOSION_JACKPOT) | Weapons Crate: Steel Stampede 0.08, Warthog Run 0.04, Bunker Buster 0.02, Doomsday 0.01, Skybreaker 0.005 (about 1 in 490 crates for any, 1 in 15,100 for Skybreaker). Skin Crate: Pirate 0.15, Balloon 0.08, Pixel 0.04, Arcade 0.02, Dragon 0.005 (about 1 in 340). Blast Crate: Galaxy Gulp 0.15, Dragon Hiccup 0.08, Jackpot Jamboree 0.04, Royal Catastrophe 0.005 (about 1 in 360) | weight per item, against the crate's own total | A player who only grinds Medals can still land the premium items; the Robux crates stay the sure way. Never pickable from a full dupe meter |
| DupeMeter | off (empty) | duplicates | Every duplicate from a cosmetic crate still pays its Medals and also fills that crate's meter; a full meter is a free pick of anything from it the player is missing, so a run of duplicates always ends in something new |
| DuplicateXpBoost | Chance 0.35, SecondsPerMedal 12, MinSeconds 300, MaxSeconds 1,800 | chance, s | A cosmetic duplicate pays a 2x XP boost instead of its Medals about a third of the time: 5 minutes for a common, 15 for a 75-Medal rarity, 30 at most |
| Starter | Pop Shot, Triple Scoop, Tick-Tock, Yo-Yo, Donut Dash | weapons | Designer spec: five rigged rolls shown once to a new player |
| Starter.revealTiers, delaySeconds | Yo-Yo Rare, Donut Dash Epic, others Common; 4 s | reveal tier | Designer ask: 3 Common, 1 Rare, 1 Epic so the rolls feel like a haul; presentation only |
| Items.CardboardCrate drops | 5 / 10 / 15 / 20 Medals at 35 / 25 / 12 / 15, 250 weapon XP at 13 | Medals, weight | A small daily-streak treat at the Pick Any Card scale, about 10 Medals expected |
| Items.PurplePack drops | 15 / 25 / 35 / 50 Medals at 30 / 22 / 17 / 8, 500 weapon XP at 18, Galaxy Gulp at 5 (25 Medals if owned) | Medals, weight | The better day-5 pack: about 20 Medals expected plus a small effect chance |
| Items.WheelSpin slices | 5 Medals 22, 20 Medals 15, 10 Medals 18, 250 XP 14, 15 Medals 12, 50 Medals 8, 25 Medals 8, 125 Medals 3 | weight | Eight slices in wheel order with a rare 125-Medal jackpot, about 17 Medals expected |
| Items.WeaponCrate drops | 250 / 500 / 1,000 / 2,500 weapon XP at 50 / 30 / 15 / 5 | weapon XP, weight | Nothing grants it; kept so saved ones still open |
| Items.UniversalCrate drops | 10 / 20 / 40 / 100 Medals at 22 / 18 / 8 / 2; 250 / 500 / 1,000 weapon XP at 18 / 10 / 4; a free skin 6, blast 5, sticker 4, weapon 3 (each list's own odds scaled to that share) | weight out of 100 | The normal tier and the reward the game hands out most: about 10 Medals and 135 weapon XP expected, with an 18% chance of a skin, blast, sticker or weapon |
| Items.RareCrate drops | 25 / 50 / 100 / 250 Medals at 16 / 15 / 7 / 2; 500 / 1,000 / 2,500 weapon XP at 16 / 9 / 4; skin 10, blast 9, sticker 6, weapon 6; flatten 0.75 | weight out of 100 | About 24 Medals and 270 XP expected, an item 31% of the time |
| Items.EpicCrate drops | 60 / 120 / 250 / 600 Medals at 10 / 12 / 6 / 2; 1,000 / 2,500 / 5,000 weapon XP at 14 / 8 / 3; skin 15, blast 12, sticker 8, weapon 10; flatten 0.5 | weight out of 100 | About 47 Medals and 490 XP expected, an item 45% of the time |
| Items.LegendaryCrate drops | 150 / 300 / 600 / 1,500 Medals at 4 / 10 / 5 / 1; 2,500 / 5,000 / 10,000 weapon XP at 12 / 6 / 2; skin 20, blast 15, sticker 10, weapon 15; flatten 0.3 | weight out of 100 | About 81 Medals and 800 XP expected, an item 60% of the time. Bumper and Party Poof about 1% each, the Jaw Drop sticker about 0.5%, a Mythic weapon about 0.37% |
| STICKER_ODDS | Common 20, Rare 10, Epic 4, Legendary 1 (duplicates 8, 15, 30, 60 Medals) | weight per sticker | The seven stickers that aren't free (Blown Kiss Common; Fuming, Bruh, Snooze Rare; Evil Grin, Clown Shot Epic; Jaw Drop Legendary) drop only from the universal crates |
| UNIVERSAL_TIERS flatten | 1, 0.75, 0.5, 0.3 | exponent | Each item weight is raised to this before scaling, so higher tiers even the odds out and the rare skins, blasts and weapons turn up far more often (Bumper 0.06% in the normal tier, 1.1% in Legendary) |
| Items.LevelUpCrate, VictoryCrate, MedalBag | Scrapyard (10 Medals if owned); Popcorn Party (250 weapon XP if owned); 150 Medals | reward | The lobby guide's crates ([First match](#first-match-firstmatchconfig)) |
| SkinTicketChance, SkinTicketConsolationCrate | 0.2, FreeSkin | chance, crate | A Skin Ticket is a 1 in 5 shot at a missing premium skin, else one free Skin Crate, so free tickets don't hand out every premium skin in a few weeks |
| SkinTicketFallbackMedals | 100 | Medals | A Skin Ticket is never wasted once every paid skin is owned |
| MaxOpenPerRequest | 10 | items | Bounds the work one `OpenCrate` request can cause |
| SkinTiers | Low 1,159, Mid 3,899, High 5,999 R$; DuplicateMedals 600, 2,000, 3,500 | R$, Medals | Pirate and Balloon Low, Pixel and Arcade Mid, Dragon High. Priced so buying outright never undercuts players who win them from crates; sold only to accounts that can't open crates |
| WeaponProducts, ExplosionProducts | Weapons: Epic 3,999, Legendary 5,999, Mythic 7,999 R$. Explosions: Galaxy Gulp 799, Dragon Hiccup 1,199, Jackpot Jamboree 1,999, Royal Catastrophe 3,199 R$ | R$ | Same rule; sold only to accounts that can't open crates (`MonetizationService` refuses the prompt otherwise). A duplicate receipt refunds the Robux price as Medals |
| MedalBundles | 59 = 125, 199 = 450, 385 = 1,000, 1,649 = 4,500, 3,749 = 11,000 | R$ = Medals | Medals per Robux 2.12, 2.26, 2.60, 2.73, 2.93: every step up is better value |
| GamePasses.VIP | 499 | R$ | The only gamepass: 2x match Medals, the Pirate skin, a chat tag and the VIP road ([MONETIZATION.md](MONETIZATION.md#vip)) |
| StarterPack | 49 R$: 300 Medals, a Skin Ticket and Variety (150 Medals if owned) | R$ | A one-off limited offer. A struck-out "was" price (`OldRobux`) may be set only when the product really sold at it; the pack has none |
| MedalPriceConfig.Weapon | Common 300, Uncommon 600, Rare 1,200, Epic 2,500, Legendary 5,000, Mythic 9,000 | Medals | Accounts that can't open crates (PolicyService) buy a crate drop outright, priced by rarity. Items with a Robux product get no Medal price |
| MedalPriceConfig.Explosion, Skin | Common 300, Rare 1,200, Epic 2,500, Legendary 5,000 | Medals | Same rule, by tier. Tiers follow crate odds, so the rarer drops of the free crates cost more too |
| HudOfferConfig.Crates | Weapon, War, Skin, FreeSkin, Weapon, Explosion, FreeExplosion | rotation | The order the HUD card features crates in; the Weapons Crate comes round twice |

### Free rewards (`RewardsConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Daily.ClaimCooldownSeconds | 86,400 | s | One claim a day |
| Daily.StreakResetSeconds | 172,800 | s | A full missed day restarts the streak at day 1 |
| Daily.Days | 25 Medals, Cardboard Crate, Universal Crate, Wheel Spin, Rare Crate, 100 Medals, Skin Ticket | rewards | Designer spec; loops after day 7 |
| SupplyDropConfig.Costs | 20, 30, 50 | Medals | About 2, 3 and 5 matches at about 10 Medals a match: the first prize comes fast to hook, the set takes about 10 matches (one session) |
| SupplyDropConfig.HeadStart | 0.1 | share of prize 1 | A pre-filled bar raises completion (endowed progress); small, so the prize still feels earned |
| SupplyDropConfig.Source | Round | source | Only match payouts fill the bar, never quests, gifts or purchases |
| SupplyDropConfig.BoostShare | 0.2 | share | A 2x boost fills the bar about 17% faster, not twice as fast, so boosts and VIP don't skip the grind. Where paid random items are restricted the boosted extra counts not at all, since boosts are bought with Robux |
| SupplyDropConfig.RechargeSeconds | 10,800 | s | 3 h after the set's last prize: a return reason, and the window the skip sells into |
| SupplyDropConfig.SkipRobux, SkipProduct | 9, SupplySkip | R$ | An impulse price; it only unlocks prizes already filled by playing |
| SupplyDropConfig.Prizes | 1st WheelSpin 30, Universal 25, PickCard 25, CoinGacha 20; 2nd Universal 40, Rare 30, WheelSpin 15, PickCard 15; 3rd Rare 50, Epic 35, SkinTicket 10, Legendary 5 | weight | Each prize better than the last, so the shown 3rd prize is the one to chase |
| Playtime | 1 min 3 Medals; 5 Lucky Wheel; 10 Pick Any Card (mini); 15 2x Medals 15 min; 20 Universal Crate; 30 Wheel Spin; 40 Rare Crate; 60 Effect Crate; 75 Medal Ball Gacha; 90 100 Medals; 105 2x Medals 30 min; 180 Epic Crate | min | The list runs per UTC day and survives matches and rejoins (since 2026-10-14), so rejoining can't farm the early gifts. Before that, a rejoin after 300 s restarted the list, so the early gifts were spaced out: idling 6 minutes a server used to pay about 16 Medals (with the 10-minute Universal Crate, 27), about as much an hour as playing. Now a 20-minute idle-and-rejoin loop pays about 27 Medals and a Universal Crate, near half of what playing pays, and the boost comes before the crate so it lands on real play. 90 minutes gives 103 Medals, three crates (one Rare), a spin, a card, a gacha and a boost. The two last gifts fill the panel's twelve cards and reward long sessions only: the 30-minute boost pays only while playing, and the Epic Crate takes three hours |
| CoinBoost.Multiplier, MaxSeconds | 2, 3,600 | x, s | A gift boost doubles match Medals; stacked boosts cap at an hour left |
| XpBoost.Multiplier, MaxSeconds | 2, 3,600 | x, s | Doubles match account XP while it runs (won from crate duplicates); stacked boosts cap at an hour left |
| PickCard | 3 cards; 5 / 10 / 15 / 25 / 50 at 40 / 30 / 18 / 9 / 3 | Medals, weight | About 11 Medals expected |
| PickCard.BigCards, PickCardMini.BigCards | 1, 1 | cards | Every hand holds at least one card rolled from the upper half of its table (by amount), then is shuffled, so a big prize is often on the table and the picked card is any of the three with equal chance. Raises the expected pick slightly |
| PickCardMini | 3 cards; 3 / 5 / 8 / 12 / 25 at 40 / 30 / 18 / 9 / 3 | Medals, weight | The playtime gift's card: about 6 Medals, half a match, so restarting the gift list by rejoining doesn't pay |
| CrateConfig.Items.LuckyWheel drops | 5 / 8 / 6 / 10 Medals at 32 / 22 / 25 / 7; 250 weapon XP at 10; Dragon Sneeze 3, Bubble Trouble 1, Unicorn Dart 0.01 | Medals, weight | The 3-minute gift: almost always a few Medals, a weapon about 1 in 25, and a Legendary 1 in 10,000 (0.01%) to chase |
| CoinGacha | 25 / 40 / 60 / 100 / 200 at 50 / 30 / 14 / 5 / 1 | Medals, weight | About 40 Medals expected, never under 25: it is the 1 h 15 playtime gift, and 5 or 10 Medals after that long felt like nothing |

### Level road (`LevelConfig`, `RewardsConfig.LevelRewards`, `VipTrackConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| LevelConfig.TotalXp | 0, 50, 100, 200 ... 43,500 at 71 ... 192,850 at 100 | total XP | Designer's curve to level 71; past it each level costs 200 XP more than the last (2,350 to 7,950) |
| LevelRewards (free row) | One per level, 1 to 100 | rewards | Weapons and the fuel bonuses (30, 65, 100) unlock from the level. No plain Medal rows: every level that doesn't unlock something pays a crate. Cosmetics: Scrapyard through the level 2 crate, Bubble Burst 4, Brick 10, Frosty Fizzle 14, Effect Crate 27, Slime Splash 34. 50 Universal Crates; a varied start with Pick Any Card 5, Wheel Spin 7 and a Rare Crate 8; Rare Crates at 8, 25, 31, 38, 46, 62, 74, 77 and 91; Epic Crates at 50, 55, 75 and 97; a Legendary Crate at 99. The crates' expected Medals come to about 1,000, with plenty of weapon XP, items and stickers. The free row keeps the gameplay; most cosmetics sit on the VIP row, and Dragon Hiccup and Royal Catastrophe are on neither (Premium Blast Crate or Robux only) |
| VipTrackConfig.Medals | 20 + 10 per 5 levels | Medals | The VIP row's ordinary level: 20 at level 1 up to 210 at levels 96-99, several matches' pay each. VIP includes Tank Club members |
| VipTrackConfig.ItemEvery, ItemCycle | 3; Rare Crate, Pick Any Card, Epic Crate, Wheel Spin, Skin Ticket | levels, items | Every third VIP level is an item instead, picked by its place in the cycle; milestones take their own slots |
| VipTrackConfig.Milestones (crates) | Epic Crate at 5, 18 and 22; Legendary Crate at 10, 40, 65 and 80; 2 Legendary Crates at 99 | items | The VIP row's big crate chases, next to its skins, blasts and War weapons |
| VipTrackConfig.Milestones | Skins Wooden 1, Pencil 8, Garden 26, Snow 38, Balloon 45, Burger 52, Roadwork 70, Bumper 90, Pixel 95; effects Petal Pop 4, Party Poof 46, Galaxy Gulp 58, Jackpot Jamboree 88; War weapons Warthog Run 60, Steel Stampede 85; Skin Tickets 33 (1), 50 (3), 77 (1); 2: 100 Medals; 7: 200 Medals; 25: 500 Medals; 75: 1,500 Medals; 100: 5,000 Medals | rewards | The big VIP levels; the first ten are packed (a skin at once, an effect, Epic and Legendary Crates) so VIP pays off from the start. The Common skins are also in the Skin Crate; Balloon and Pixel in the Premium Skin Crate |
| VipTrackConfig.DuplicateMedals | Skin 150, PaidSkin 600, Weapon 600, Explosion 150, PaidExplosion 600 | Medals | Paid instead of a VIP skin, weapon or effect the player already owns; the Paid rates for items with a Robux product (Balloon, Pixel, Galaxy Gulp, Jackpot Jamboree) |
| VipTrackConfig.NoRandomMedals | Pick Any Card 25, Wheel Spin 40, Gacha 40, Skin Ticket 600, Universal 25, Rare 60, Epic 120, Legendary 250 Crate | Medals | Paid instead of each item for accounts that may not buy paid random items (VIP is bought with Robux) |

### Tank Club (`SubscriptionConfig`)

Nothing advertises the Club until `SubscriptionConfig.IsLive()`, which needs its subscription `Id`; the `Id` is set
(`EXP-8006737411222667741`), so the Club is live.

| Key | Value | Unit | Why |
|---|---|---|---|
| DailyMedals | 60 | Medals | Added to every daily reward: about five won rounds' pay |
| LevelRewardTimes | 2 | x | Free level-road rewards are paid twice |
| DailyRerolls | 5 | rerolls a day | Free weapon-hand rerolls, used before Medals |
| RoadEvery, RoadCrates | 10; Premium Skin, Premium Blast, War | levels, crates | Ten Club crates over the road, about one per month of steady play; where paid random items are not allowed each pays its fixed prize instead |
| ShowcaseLevels, ShowcaseEvery | 2, 5, 8; 5 | levels | Free cards that show the member's second copy of the prize on a wide card: three early so a new player sees the Club's x2 soon, then every fifth level |

### Collection level (`CollectionConfig`)

Points for everything a player has: 1 per weapon, 1 per weapon level past 1, 3 per mastery star, 2 per skin, 2 per
explosion. Every `PointsPerLevel` (15) points is a level, each with a reward claimed in order (`CollectionClaimed`).
Today's content tops out at 505 points (level 34).

| Key | Value | Why |
|---|---|---|
| Rewards[2..10] | 50 Medals, Wheel Spin, Universal Crate, 2x Medals 15 min, Pick Any Card, 100 Medals + Key, 2 Universal Crates, Rare Crate, Skin Ticket | A mix of items rather than only Medals; level 10's Skin Ticket is the first big chase |
| Repeat (from level 11) | Wheel Spin; 150 Medals; 2x Medals 30 min; 2 Universal Crates + Pick Any Card; Epic Crate + 2 Keys | Cycles every five levels, the fifth the biggest |

### Quests (`QuestConfig`)

Rules: [PROGRESSION.md](PROGRESSION.md#quests).

| Key | Value | Unit | Why |
|---|---|---|---|
| Beginner.quests | 8 quests | quests | One-time chain that walks a new player through playing, shooting, winning and every weapon idea |
| Beginner rewards | 150, 25, 40, 35, 35 Medals; Universal Crate (Destroy 5 tanks), Rare Crate (Win 3), Epic Crate (Play 10) | Medals, items | The chain counts only its current quest, so Play 1 is the one the first match finishes: its 150 is what the lobby guide has claimed and spent on the Skin Crate. The chain ends on crates, so a new player opens a few early |
| Daily.quests | 11-quest pool | quests | Rotated so the board feels different each day |
| Daily rewards | Play 3: 25, Play 5: 40, Win 1: 25, Deal 300 damage: 20, Destroy 3: 30, Fire 25 shots: 20, Use 4 weapons: 25, Earn 40: 30 Medals; Universal Crate (Deal 800 damage), Rare Crate (Win 3, Destroy 6 tanks) | Medals, items | About two matches' pay for each quest's share of play, harder targets paying more, so a day's board buys most of a 150-Medal crate (testers got 10 to 15 a quest and found it too slow). The Earn quest asks for 40 Medals from matches |
| QuestConfig.NoRandomMedals | Universal 12, Rare 27, Epic 60 | Medals | Paid instead of a quest's crate to an account that may not get random items (a quest can be skipped with Medals, which are sold for Robux) |
| DailyCount | 5 | quests | Shown per UTC day; the same picks for every player |
| DailyResetCost | 175 | Medals | A fresh set of daily quests once every one of today's is claimed; a board pays about 128 on average (154 at most, crates at their `NoRandomMedals` value), so a reset stays a sink rather than a profit |
| DaySeconds | 86,400 | s | The daily board resets at 00:00 UTC |
| Daily.skipCost | 30 | Medals | Swap one unfinished daily quest for one not on today's board; no board sells a quest finished |

### Win streaks (`WinStreakConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Milestones | 3 = 25, 5 = 60, 10 = 150 | streak = Medals | Placeholder; paid each time a streak reaches the mark, so a rebuilt streak pays again |
| Save.MinStreak, Seconds | 2, 600 | wins, s | A lost streak of 2 or more can be restored for ten minutes |
| Save.Steps | Medals 6, 24, 36, 60, 120; R$ 29, 49, 79, 99, 149 | Medals, R$ | Streak Save price by restores bought today (resets at midnight UTC; the last step repeats). Medals run half a won round's pay, then 2, 3, 5 and 10 rounds (a win pays about 12) |
| BoardSize | 25 | rows | Rows on the Streak tab |
| PodiumSize | 3 | rows | Rows that show the rank icon |
| RefreshSeconds | 120 | s | One ordered-store read every two minutes per server; live players are merged in between |
| SaveSeconds | 60 | s | A new best is written at most once a minute per player, and again when they leave |

### Leaderboards (`GameConfig.Leaderboards`)

| Key | Value | Unit | Why |
|---|---|---|---|
| TopCount | 50 | rows | Rows on each Wins, Kills and Medals tab of the lobby panel |
| RefreshSeconds | 120 | s | Each tab's standings are rebuilt (one ordered-store read) at most every two minutes per server; live players are merged in |
| Categories | Wins, Kills, MatchesPlayed, MedalsEarned | list | Not read: `LeaderboardService` names its own boards |

### Lobby offer card (`HudOfferConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| StarterPack.Remaining (`ProfileTemplate`) | 900 | s | The limited Starter Pack runs 15 minutes of wall-clock time from when it is first offered, then is gone for good |
| RotateSeconds | 120 | s | After the starter offer, the card features another offer this often (crate order in [Crates and shop](#crates-and-shop-crateconfig-premiumshopconfig-medalpriceconfig)) |
| HurrySeconds | 120 | s | The starter countdown flashes red and the card wiggles in its last two minutes |
| ShineSeconds | 5 | s | A shine sweeps the card this often |

### Match tips (`MatchTipsConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Tips | 1 Wind, 2 Weapons, 3 Fuel | matches played | One new idea per match after the first, shown on the player's first turn: wind in match 2, switching weapons in match 3, driving and fuel in match 4 |
| FirstTimeUntilMatches | 6 | matches | One-off tips (low fuel, limited ammo) only for players this new, and only in a match with no other tip |
| LowFuelShare | 0.2 | share | OUT OF FUEL? shows once fuel on the player's turn drops to a fifth |
| TurnSettleSeconds, ShowSeconds | 1, 4.5 | s | A tip waits a beat into the turn, then shows long enough to read; a tap hides it sooner |

### Lobby pace (`LobbyPaceConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| ArriveQuietSeconds | 3 | s | Nothing opens by itself this long after arriving in the lobby (a join, or back from a match), so the lobby is seen first |
| GapSeconds | 2.5 | s | Nothing opens by itself this long after the last popup or panel closed, so closing one never chains straight into the next |
| WishSeconds | 1.5 | s | A moment that stopped asking to open is forgotten after this, so it never holds the queue |
| Moments (priority) | CampaignResult 1, LevelUp 2, Reveal 3, Unlock 4, StreakSave 5, Event 6 | order | Rewards for what the player just did come first and always get their turn; offers (Streak Save, Event) come last |
| OfferAfterMatches | 5 | matches | No offer opens by itself for a player newer than this: the first visits are about playing |
| MaxOffersPerVisit | 1 | offers | At most one offer opens by itself per lobby visit |
| Unlocks | Offers, Party, Profile, Gifts 1; Supply, Weapons 2; Quests, Crates 3; Leaderboards 4; Event 5 | matches | A new player's lobby starts with PLAY, SHOP, TANKS, the level plate, PROFILE, REWARDS (the timed gifts), the party card and the Starter Pack offer (SHOP and TANKS share PLAY's row, so they always show), so it is never bare, and grows a few buttons per match; each lines up with the lobby guide step that teaches it. The tutorial match counts, so the first lobby visit is at 1. The Starter Pack's clock waits for Offers |
| UnlockPop | 1.35 | scale | How far a newly unlocked button pops on its NEW! moment |

### Parties (`PartyConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| MaxSize | 4 | players | Leader included. Four keeps the lobby lineup readable: you plus three on `Lobby/PartySlots` |
| InviteSeconds | 30 | s | Long enough to notice and answer; the prompt hides when it runs out |
| InviteCooldownSeconds | 2 | s | Per inviter; stops invite spam at one player |
| DeclineCooldownSeconds | 60 | s | After a decline or an unanswered invite the same leader waits this long to ask that player again, so a no is respected |
| RejoinGraceSeconds | 60 | s | Long enough to restart Roblox after a crash and land back in the party; short enough that a player who quit on purpose isn't pulled back in later |
| SyncGapSeconds | 2 | s | Minimum gap between `RequestPartyState` re-sends |
| VisibleSlots | 4 | tiles | Lobby party tiles (members plus `+` buttons); a bigger party shows members only |
| FriendBoostPerFriend | 0.05 | x | Extra match Medals per friend in the same server (`FriendBoostService`) |

## Presentation

### Cosmetics (`SkinConfig`, `ExplosionConfig`, `SkinFlairConfig`)

Cosmetic only; nothing here changes a shot. Prices and drop rates are under
[Crates and shop](#crates-and-shop-crateconfig-premiumshopconfig-medalpriceconfig). See [COSMETICS.md](COSMETICS.md).

| Key | Value | Unit | Why |
|---|---|---|---|
| SkinConfig.Default, ExplosionConfig.Default | Cardboard, ClassicKaboom | id | Match the `ProfileTemplate` defaults; the fallback for an unknown or unowned equip |
| ExplosionConfig.WeaponBlend | 0.25 | fraction | Share of the weapon's own blast colour kept inside a styled fireball, so every weapon stays recognisable |
| ExplosionConfig.DeathRadius | 28 | studs | Size of a death explosion (the killer's style on a destroyed tank) |
| SceneryConfig Fx.Kill.BoomDelay | 0.75 | s | Gap between the killing shell's blast and the death explosion, so they read as two beats (the tank shudders meanwhile) |
| ExplosionConfig.DeathBoom | Blast_Big | sound | Boom under every death explosion; each style's `sound` plays on top (Bubble Burst Bubble_Pop, Slime Splash Splat, Frosty Fizzle Zap, Petal Pop Reveal_Chime, Party Poof Reveal_Burst, Galaxy Gulp Doom_Boom, Dragon Hiccup Flame_Whoosh, Jackpot Jamboree Chaching, Royal Catastrophe Reveal_Jackpot) |
| ExplosionConfig.CameraTilt | 55 | degrees | Lean of an authored explosion toward the side-on camera, so ground rings and splashes read as shapes |
| ExplosionConfig.GlyphCount | 6 | glyphs | Stars, snowflakes, crowns and so on thrown out per blast; scaled down on phones and low graphics |
| ExplosionConfig.GlyphSeconds | 0.9 | s | Flight and fade time of a glyph; shorter than the damage numbers so they never cover them |
| ExplosionConfig.GlyphTextSize | 24 | px | Readable on a phone without hiding the crater (was 30; on phones it covered too much of the screen) |
| ExplosionConfig.GlyphReach | 1.4 | x radius | Glyphs land just outside the blast ring |
| Tiers | Common, Rare, Epic, Legendary | label | Follow crate odds, rarer as the drop gets rarer (skins 4/4/4/3, explosions 2/3/3/2 across the four tiers): the card colour, and the Medal price for accounts that can't open crates (`MedalPriceConfig`) |
| SkinFlairConfig.Skins (moves) | Pirate flag 16 deg at 2.6; Balloon wobble 2 to 4 deg at 2.7 to 4.1; Dragon wings 9 deg at 1.7, tail 7 deg at 1.3, jaws MouthLower -32 deg and MouthUpper 14 deg | deg, rad/s | Lively enough to read at match zoom without hiding the aim |
| SkinFlairConfig.Skins (glows) | Pixel chase 6, Arcade chevrons 10, strips 2.4, screen 1.5 colours/s, Dragon embers 7 | rate | Chases run along the tank front to back; the screen cycles four arcade colours |
| JawOpenSeconds, JawHoldSeconds, JawCloseSeconds | 0.08, 0.25, 0.4 | s | The bite lands with the muzzle flash and closes before the shell is far |
| InhaleOpen, SneezeOpen | 0.35, 1.3 | x jaw swing | Dragon Sneeze from a jawed skin: the mouth gapes to a third while it inhales, then snaps a bit past its normal bite |
| SkinFlairConfig.Muzzle | CannonSmoke 14 puffs; Confetti 22 pieces; SquareSmoke 12 cubes; Embers 14 sparks | count | On top of the weapon's own muzzle flash, scaled down on low graphics like every effect |

### Other tanks on screen (`TankViewConfig`)

Display only; the server still decides every move, aim and shot.

| Key | Value | Unit | Why |
|---|---|---|---|
| Aim.ShowArcToTeammates, ShowArcToEnemies, ShowPowerToEnemies | true, true, true | flag | Everyone sees whoever is aiming: the barrel turn, the power · angle readout and the dotted arc, in the ally or enemy colour. Enemies are everyone in a free-for-all and a watcher on neither side, so spectators see every arc. Like your own guide the arc leaves out wind, so it shows the plan, not where the shot lands |
| Aim.ArcTransparency, ArcDotScale | 0.45, 0.75 | fraction, x | A teammate's arc is see-through and smaller than your own guide, in the ally colour, so it never reads as yours |
| Aim.GuideShare, GuideSharePerLevel, GuideMaxSeconds | 0.85, 0.05, 8 | share, share, s | Your own guide follows 85% of the shell's flight to the ground (wind left out), so the drag shows roughly where it lands while the last stretch is still the player's read; each upgrade level of the held weapon adds 5%, up to the whole flight (level 4). A flight is followed at most 8 s. Was a fixed 0.8 s of flight, which new players found too little to aim by |
| Aim.ArcDots | 36 | dots | Room for a guide (up to 40 dots a shell, spaced to fit) for each of Triple Scoop's three shells; another player's weapon level is not known, so theirs is always level 1's |
| Aim.SmoothSeconds | 0.12 | s | Relayed aims (10 a second) are drawn this late so the barrel glides between them; just over the 0.1 s relay gap |
| Motion.Delay, OwnDelay | 0.15, 0.1 | s | Other tanks are drawn this far behind the server's moves (sent every 0.1 s) so they slide steadily; your own only one send behind, about the lag the old ease had |
| Motion.Step, Restart | 0.1, 0.3 | s | A move after a pause longer than Restart slides from where the tank stood over one Step |
| Motion.Extrapolate | 0.05 | s | A late move keeps the tank rolling this long on its last speed instead of stalling |
| Motion.FallStuds, FallSeconds | 1, 0.3 | studs, s | Ground blown out under a tank: it drops over FallSeconds instead of snapping down |
| Motion.SnapStuds | 40 | studs | A jump this wide (respawn, resync) is not slid across |
| Motion.TiltResponse | 14 | /s | The hull eases into a slope rather than snapping to each step of the ground |

### Scenery and effects (`SceneryConfig`)

Cosmetic only; none of these touch gameplay. Six maps ([MAPS.md](MAPS.md)) are picked from the arena seed by
`SceneryConfig.MapForSeed`, each with the same chance (a campaign stage fixes its own). Nothing below the playfield is
ever water: it is the map's soil and rock.

| Key | Value | Why |
|---|---|---|
| Quality.TouchCountScale, LowCountScale | 0.6, 0.5 | Decorative counts (clouds, birds, grass tufts, debris, embers, puffs, particles, wind streaks) shrink on touch screens (phones usually run on Automatic graphics, where Roblox shortens the draw distance as the part count grows) and further when High Graphics is off or the Roblox graphics level is at or below `Quality.LowQualityLevel` (4) |
| Quality.CullMargin | 1.25 | Moving backdrop pieces and wind streaks skip updates while outside the camera view widened by this factor |
| Scenery.Overhang | 260 studs | Backdrop pieces, birds and the balloon reach past both arena edges, so full zoom-out shows no void |
| LayerSets.<map>.Clouds | 8 drifting clouds, 1.5 to 4 studs/s (Frosty Fizz, Dino Dig, Sunny Meadow) | Cloud images that drift and wrap around; the wind nudges them (`Clouds.WindInfluence` 0.5) |
| Scenery.Decor.FrontCount, FrontMaxHeight | 40, 1.7 | Grass tufts in front of the tanks on maps without painted grass; small enough never to hide a tank |
| Scenery.Animals.Count, CowShare | 6, 0.7 | Animals (`Assets/Animals`) behind the tanks on every map; most are cows |
| Scenery.Animals.Scale, KindScale, MinGap, TankClearance | 2.2, Cow x1.8, 36, 20 studs | Animal size and spacing; cows are drawn 1.8x bigger (about a tank long) so they read from the battle camera; none spawn near a tank |
| Scenery.Animals.FlingReachScale, FlingReachPad | 1.4, 4 studs | A blast flings every animal within radius x 1.4 + 4 |
| Scenery.Animals.FlingSpeed / FlingLift | 25 to 55, 45 to 85 studs/s | Sideways and upward launch, stronger the closer the blast |
| Scenery.Animals.Bounces, FlightLife | 1, 4 s | A flung animal bounces once, then vanishes; no blood or remains |
| Scenery.Animals.MaxVoices | 2 | At most two animal cries per blast |
| Scenery.Animals.BumpStrength | 0.35 | A moving tank that drives into an animal tosses it, this hard |
| Scenery.AnimateRate | 20 | Moving scenery updates this many times a second, in one bulk move |
| Scenery.Sky.Depth, Size | 1200, 2048 x 1500 | Behind the deepest layered art; the sky follows the camera, so this covers the widest zoom even on a 4:3 or portrait screen (2048 is the largest part size) |
| Scenery.Birds.Count, Balloons.Count | 5, 1 | Small moving life in the background on the maps with `critters` |
| Scenery.Ground.Mesh.Enabled, Spill, DigDepth | true, 2.5, 0.4 studs | The mesh ground every map draws: grass thins out and the crater crust thins in over `Spill` past dug ground; ground must drop at least `DigDepth` in one blast to lose its grass, so a softened crater rim keeps it |
| Scenery.Underground.Count, MinGap | 36, 11 studs | Buried decoration (stones, fossils, crystals, shells, ...) scattered below y = 0, where no crater reaches; about 70 to 145 parts per map |
| Scenery.Underground.TopGap, Bottom, RootDepth | 4, 132, 24 studs | Buried pieces stay this far under y = 0 and above the deepest camera view; roots stay near the top |
| Scenery.Underground.GlowSpeed | 1.8 | Pulse speed of glowing crystals, star-flecks, amber and seed pods |
| Scenery.Sprites.CutoutZ, CutoutSink | -4.5, 1 studs | Image cutouts (palms, candy, cacti, trees) stand just behind the tanks, base sunk into the ground |
| Scenery.Lighting.Art Ambient, Brightness, Saturation, Contrast, GradeBrightness | 220 grey, 0.9, -0.1, 0.04, -0.03 | Every map is an image-backdrop map: even, nearly unshaded light (the place's own colour correction, bloom, sun rays and depth of field are switched off, its exposure set to 0, and the skybox no longer lights 3D parts, since a cyan sky tinted the ground; the brighter ambient makes up for it). The grade pulls the big areas back so tanks, shots and UI stand out and bright skies stop glaring; it stays on at low graphics |
| Scenery.Lighting.Art.Grades | Saturation / Brightness / Tint per map: Moon Pop -0.05 / -0.02 / violet, Tropical Tumble -0.14 / -0.03 / warm, Candy Canyon -0.12 / -0.02 / pink, Frosty Fizz -0.2 / -0.05 / cool, Dino Dig -0.16 / -0.02 / warm, Sunny Meadow -0.1 / -0.02 / warm | How far each map's painted art is calmed, plus a faint mood tint shared by the art and the 3D pieces; painted art cannot be desaturated by tinting, so this is the lever. Ground colours (`VectorGrounds`, theme `grass`/`soil`/`dug`) were lowered to match |
| Scenery.Layered.FrameWidth, FrameBottom, PivotY, EyeDistance | 700, -75, 75, 958 studs | Where layered art sits: at the widest zoom of the 600-stud map (camera about 958 studs back; every LayerSet Offset and cloud height and width scaled with it) every layer lines up as the source picture |
| Scenery.Layered.Soften.Pixels, Taps | 10 px, 4 | Blur of the layered art: copies drawn in a ring this far out on the 1024-wide card (deepest layer; nearer ones less). More taps overflow the SurfaceGui budget |
| Scenery.Layered.Haze.Depth, Transparency | 400 studs, 0.7 | Sky-coloured veil in front of the layered art and its clouds, so the backdrop recedes behind the playfield |
| Theme `haze` (veil transparency) | Moon Pop 0.78, Tropical Tumble 0.62, Candy Canyon 0.64, Frosty Fizz 0.58, Dino Dig 0.64, Sunny Meadow 0.66 | Per map; the veil's colour is the theme's `skyBottom`, a pale version of the sky, so bright art recedes like distant air instead of glaring |
| LayerSets depths | 700, 950 and 1100 studs (cloud images 450 to 680) | Deep layers barely magnify when the camera zooms in, so the art stays sharp |
| Scenery.Title.HoldSeconds, FadeSeconds | 2.6 s, 0.5 s | The map name at match start slams in (0.3 s, with a shockwave and sparks), stays up this long, then lifts and fades. Its place is authored in `MatchMapTitle`, so `Y` and `TextSize` are not read |
| Fx.Weapons | One colour, size, trail width and smoke per weapon (all 35, `DefaultWeapon` PopShot for anything new) | Tracer look per weapon; sub-projectiles share their weapon's look, scaled by kind in `FxShells` |
| Fx.Special.GooSplat, GooDrops | 3.4, 10 | Goo Boo's splash size and droplets on the burst; the leftover slime puddle is sized from GooSplat |
| Fx.Special.PierceFlash, PierceSparkles | 6, 10 | Unicorn Dart's prismatic flash and sparkles at each pierced tank |
| Fx.Special.PullStreaks, PullStreakLength, PullStreakWidth | 10, 6, 0.4 | Bubblegum Boom's gum ribbons curling into the centre |
| Fx.Special.GrowPuff, GrowLeaves | 10, 8 | Sprout Scout's mound plays a green puff and leaves instead of a fireball |
| Fx.Special.SpookSize, SpookSeconds | 3.5, 0.6 s | Spooky Surprise's ghost faces riding the ring's edge, and how long they take to dissolve into sparkles at its end |
| Fx.Blast.RingPop | 0.2 | Spooky Surprise's centre is its safe spot, so it only puffs a fifth of the ring radius there instead of a full fireball |
| Fx.Blast.VisualScale | 1.25 | Explosions and impact effects are drawn 25% past the blast's real radius so they land big; damage, craters and the camera shake use the real radius |
| Fx.Blast.OwnFxAccent | 0.4 | A weapon with its own impact art or look module shrinks the generic explosion to this share so its own effect leads, and so does a blast that kills (the killer's death explosion follows on the same spot); Pop Shot otherwise keeps the full explosion |
| Fx.Flame.Seconds, GushSeconds | 0.75 s, 0.14 s | Dragon Sneeze's vapour gushes for 0.75 s and reaches full length in 0.14 s |
| Fx.Flame.Licks, LickSeconds, LickStart, LickGrow | 36, 0.4 s, 1.2, 0.32 | Vapour puffs shot along random rays of the cone, widening 0.32 studs per stud travelled |
| Fx.Flame.JetWidth, CoreWidth, LightRange, LightBrightness | 2.6, 1.2, 28, 5 | The green jet and pale core along the cone's axis, and their glow |
| Fx.Flame.Embers, Smoke, InhaleSize, InhaleWisps | 16, 8, 3, 6 | Orange embers (`Hot`) and the green cloud (`Mid`, `Cool`, `SmokeDark`, `SmokeLight`) of the sneeze; the glow and sucked-in wisps of the wind-up |
| Fx.Flame.AuthoredFacing, AuthoredMinReach | 180 degrees, 8 studs | The authored `ImpactFx/DragonSneeze` effect shoots toward -X and is turned to the aim; it is skipped when the fire is blocked within 8 studs |
| Fx.Limits.BitBudget, BurstEmitters, PooledParts | 110, 24, 80 | Live chunk cap, smoke and dust emitter cap, and spare parts kept per pool for reuse (phone budget) |
| Fx.Ghost.MaxDashes, Seconds, MarkSize | 36, 18, 8 | Dashed trail of each player's last shot, with an X (MarkSize studs across) where it came down. Other players' fade over Seconds; your own stays until you fire again, since it is what you aim the next shot from |
| Fx.Ghost.MarkThickness, MarkLift, MarkTransparency, MarkOutline | 1.3, 2.5, 0, 0.6 | studs, studs, share, studs | The X stands just in front of the ground (`ArenaConfig.Depth / 2` + 0.5), lifted to sit on the spot, bold and solid, with an ink (`MarkOutlineColor`) X 0.6 studs fatter just behind it so it reads on any ground: the thin X at the trail's depth was half hidden by the ground and nobody saw it |
| Fx.Camera.ShakePerRadius, ShakeMax, ShakeSeconds | 0.5, 10, 0.6 | Camera shake in studs scales with blast radius, so every explosion lands hard (the muzzle kick and kill punch add their own); off with the VFX setting |
| Fx.Camera.Fov, MaxViewHeight | 20 degrees, 400 studs | The match camera's lens, which every backdrop depth is authored for, and how tall its widest view is (more on a wider map). A 60-degree lens was tried for low graphics levels but showed the playfield's layer offsets as seams; the arena is drawn shrunk instead (`ArenaConfig.ViewScale`) |
| Fx.Camera.ShakeDistance, ShakeRoll, ShakePunch | 240, 0.45, 1 | The shake amplitudes apply as written with the camera this far from the battlefield under the art lens (the usual opening zoom) and scale with the distance and the lens, so a zoomed-out view shakes as much on screen; each stud of shake also rolls the view this many degrees and lunges the camera this many studs toward the battlefield |
| Fx.Debris.PerRadius, Max | 1.2, 30 | Chunk count per blast |
| Fx.Damage.Small, Big | 15, 40 | Damage numbers turn orange then red at these amounts |
| Fx.Damage.RiseStuds, Seconds | 9, 1.4 s | Damage numbers rise this far over this long |
| Fx.Damage.MinTextSize, MaxTextSize; Fx.Words.TextSize, BigTextSize | 14-24 px; 18, 24 px | Kept small so the numbers and words never cover the explosion on a phone (were 18-30 and 22, 30; testers found them too big on mobile). ScreenFit shrinks them further on small screens |
| Fx.Wind.StreakCount, Speed | 22, 7 | Streaks per 600 studs of map, drifting at wind x 7 studs/s; how many show scales with wind strength |
| Fx.Wind.MinY, MaxY, Clearance | 80, 200, 30 studs | Streaks fly up in the sky, never closer than 30 studs over the ground below them, so the wind reads in the air the shells fly through, not along the grass |
| Fx.Wind.TailWidth, HeadWidth, Curl, LifeMin, LifeMax, Transparency | 0.08, 0.55 studs, 0.14, 1.6-3.2 s, 0.45 | Each streak is a soft comet-shaped gust (a beam, thin at the back) that fades in, swooshes along the wind bending up to 14% of its length, and fades out after 1.6-3.2 s, then blows in again elsewhere; 0.45 is its brightest |
| Fx.Shell.SizeScale | 1.7 | Every shell, weapon model and flight kit is drawn 1.7x its style size so shots read on the whole-map camera |
| Fx.Shell.Stretch, PulseAmount | 1.9, 0.18 | Shells are stretched along their flight and pulse so they read at a glance |
| Fx.Shell.GlowBrightness, GlowRange | 1.2, 10 | The light every shell carries; kept low so shots don't look washed out (was 2.5, 12) |
| Fx.Shell.MuzzleBlendSeconds | 0.2 s of shot time | A shell leaves the drawn barrel's tip (the skin's `Muzzle` attachment) and eases onto its planned path, since skins' barrels differ from the shared muzzle |
| Fx.Whistle.Chance, Seconds | 0.6, 1.1 | Chance a shell shouts a whistle word, shown in the last 1.1 s of its fall |
| Fx.Whistle.TextMin, TextMax | 9, 15 px | The whistle word's text size, growing from TextMin to TextMax as the shell falls, then shrunk further by ScreenFit on small screens (was 14 to 26, which covered too much of the screen) |
| Fx.Muzzle.Kick, RecoilDust | 0.9, 8 | Small camera kick and dust behind the tank on every shot |
| Fx.Blast.FireballPuffs, EmberCount, DustSkirt | 4, 9, 10 | Extra explosion layers per blast; scaled down on phones and low graphics, particles off with the VFX setting |
| Fx.Scorch.HoldSeconds, FadeSeconds | 25, 5 | Soot on the crater surface stays, then fades; cleared when the ground is dug again |
| Fx.Tunnel.Z, BodyGap | 5.3, 0.15 studs | Drawn tunnels sit just in front of the ground's face (arena ground ends near 4.8, the range strip near 5.15); a projectile inside one is drawn this far in front of it |
| Fx.Tunnel.OutlineColor, OutlineWidth, RimColor, RimWidth, Color, ShadowColor, FloorColor | dark brown, 0.18, packed dirt, 0.45, dark dirt, darker, lighter | Tunnel look: a cartoon outline, a packed-dirt rim, the hole, a shadow under its roof and a lit floor, drawn as opaque bands (no see-through overlaps) |
| Fx.Tunnel.ShadowScale, ShadowShift, FloorScale, FloorShift | 0.5, 0.45, 0.4, 0.55 | Roof shadow and floor band, as shares of the tunnel's half-height and their offset toward the roof or floor |
| Fx.Tunnel.PebbleColors, PebblesPerSegment, PebbleMin, PebbleMax | 2 dirt tones, 2, 0.35..0.65 studs | Pebbles in the rim so it reads as dug dirt; none on low quality |
| Fx.Tunnel.LayerGap | 0.02 studs | Spacing between the bands toward the camera so they never z-fight |
| Fx.Tunnel.TopMargin, MinThickness | 0.8, 0.6 studs | Dirt always kept between a tunnel and the surface (a later crater trims the tunnel); thinner slivers are hidden |
| Fx.Tunnel.SegmentLength, MaxSegments | 2 studs, 80 | Tunnel pieces (about 12 parts each with pebbles, 6 on low quality); short pieces keep the mouth's taper smooth; the oldest go past the cap |
| Fx.Hits.DirectStuds, CloseStuds | 3.5, 10 | A blast within 3.5 studs of a hull is a direct hit; an undamaged tank within radius + 10 gets a "CLOSE!" |
| Fx.Hits.PerfectStuds, PerfectCooldown | 2 studs, 12 s | A perfect shot (crosshair + PERFECT SHOT!) needs a blast within 2 studs of an enemy hull, shows at most once per shot (even for multi-blast weapons) and not again for 12 s, so it stays special |
| Fx.Camera.HitstopSeconds, KillHitstopSeconds | 0.08, 0.16 | Explosion freezes on its flash this long for big hits and kills before numbers pop |
| Fx.Camera.SlowMoScale, SlowMoSeconds | 0.3, 0.4 | Debris runs at 30% speed briefly after a big hit |
| Fx.Camera.FollowSeconds, FollowMaxSpeed, ZoomSeconds, ZoomMaxRate | 0.18 s, 3 view widths/s, 0.1 s, 6x/s | The match camera eases in and out like a spring: it settles on a shell or tank in about 0.18 s (as close behind a flying shell as before) and pans and zooms no faster than these, so normal shots stay snappy |
| Fx.Camera.CinematicFollowSeconds, CinematicMaxSpeed, CinematicZoomSeconds, CinematicZoomMaxRate | 0.5 s, 0.9 view widths/s, 0.6 s, 2x/s | Slower glide for a weapon's own camera move (`FxCamera.Frame`: Warthog Run's jet, Skybreaker, Bunker Buster, Doomsday, Steel Stampede) and whenever the camera's goal jumps (the next bomb of a volley, the hand-off to the next tank), so special attacks can be followed |
| Fx.Camera.CinematicSettleSeconds, JumpShare | 1.2 s, 0.25 | The slow glide eases back to the normal one over 1.2 s after the weapon's camera move ends or the goal jumps; a jump is a goal move of over a quarter of the view width in one frame |
| Fx.Hits.MissWordChance | 0.35 | Chance a harmless blast gets a "PLOP"-style word |
| Fx.Combo.MinHits, Seconds, PerfectSeconds | 2, 1.8, 1.6 | The combo counter (X2, X3, ...) counts a player's enemy hits across their shots until a shot hits no enemy, shows from the second hit and stays 1.8 s after its last hit; PERFECT SHOT! (a perfect shot, see `PerfectStuds`) stays 1.6 s, `PerfectGap` (6 px) under the crosshair |
| Fx.Combo.PopScale, PopSeconds, HideSeconds | 1.6, 0.3, 0.2 | Each hit punches the counter in from 1.6x |
| Fx.Combo.Sound, PitchStep, PerfectSound | UI_Pop, 0.12, Reveal_Chime | The combo pop rises 12% in pitch per extra hit |
| Fx.Camera.PunchStuds, PunchSeconds, ScreenFlashTransparency, ScreenFlashSeconds | 12, 0.35 s, 0.55, 0.3 s | Camera lunge and white screen flash on a kill |
| Fx.Comic.Font, StrokePerSize, BlastLift | HUD font, 1/8, 0.8 | Floating hit words and damage numbers use the HUD's font with an outline 1/8 of their size, and float 0.8 of the drawn blast radius higher so they sit above the explosion |
| Fx.Words.Lists, Colors | lists | Comic words per case: Small, Big, Kill, Direct, Close, Self, Miss. Kill is unused: a kill shows the K.O. splash |

#### Part ground (fallback)

Drawn only when editable meshes are refused; every map has a `vector` mesh ground.

| Key | Value | Why |
|---|---|---|
| Scenery.Ground.EdgeBand, GrassBand | 0.8, 2.2 studs | Light grass edge and grass under the surface line; a crater recolours both to the map's top soil |
| Scenery.Ground.SurfaceStride, SoilStride | 3; 3 columns | Every band is drawn in 1.5-stud spans while the simulation keeps 0.5-stud detail; about 2,600 ground parts |
| GrassCaps.MeadowGrassCap.Height | about 4.8 studs | Painted grass strip on Sunny Meadow; one texture repeat is 60 studs |
| Scenery.Ground.DugEdgeLighten, DugGrassLighten | 0.15; 0.06 | Dug ground shows the theme's `dug` colour, lightened a little at the surface |
| Scenery.Ground.Smoothing | 1 per span | Extra drawn points along a monotone curve; with 0.5-stud columns drawn every 1.5 studs the ground already reads smooth |

#### Builders no current map uses

Every map is a `"layers"` backdrop with no orb, stars, 3D clouds, ridges or back decor, so these keys are read only
by builders kept for reuse ([MAPS.md](MAPS.md#theme-fields-sceneryconfigtheme)).

| Key | Value | Why |
|---|---|---|
| Scenery.Ridges.Depths / PeakHeights | 130, 95, 60 / 150, 105, 62 | Three mountain layers behind the terrain, tallest furthest |
| Scenery.Ridges.MergeTolerance, LowMergeScale | 2.5, 2, 1.5 studs; x2 | Neighbouring ridge columns within this of one straight slope become one part pair |
| Scenery.Ridges.Bottom | -44 | Ridge fill reaches below the ground line so no gap shows under the peaks |
| Scenery.Clouds.Count, DriftMin/Max | 9, 1.5 to 4.5 studs/s | Part clouds; slow drift that wind direction and strength nudge |
| Scenery.Decor.BackCount, FlowerChance | 18, 0.3 | Map plants behind the tanks; the share of front tufts that get a flower |
| Scenery.Sun.RayCount, RaySpin, GlowScales, LowGlowCount | 10, 0.05 rad/s, 1.35 to 4, 2 | Slowly turning cartoon sun rays and the glow shells around the sun |
| Scenery.Ground.FringeSpacing, FringeSize | 1.1; 2.1 studs | Scalloped discs under the grass for themes with a `fringe` colour |
| Scenery.Planet.Diameter, Height, Depth | 170, 175, 148 studs | A ringed planet, a flat disc just in front of the sky (`"space"` backdrop) |
| Scenery.Ocean.Horizon, Depth; Glints, Islands, BoatSpeed | 62, 118 studs; 8, 2, 2 studs/s | Sea backdrop sheet with glints, distant islands and a drifting sailboat (`"ocean"`) |
| Scenery.Sprites.Sea.Depth, Width, Horizon | 118, 775, 62 studs | A flat sea-and-islands image card (`"sprites"`) |
| Scenery.Islands.Count, Bob, BobSpeed | 5, 2.5 studs, 0.5 | Floating islands, gently bobbing (`"islands"`) |
| Scenery.Lighting.Saturation, Contrast, BloomIntensity, BloomThreshold | 0.15, 0.08, 0.12, 1.6 | Colour grade and a faint glow for part-built backdrops; stronger bloom made Neon effects (bubbles, aim dots, shots) look washed out |

### Quips (`QuipConfig`)

Cosmetic only: client-side speech bubbles, the kill feed and results awards.

| Key | Value | Why |
|---|---|---|
| Bubble.TankCooldownSeconds, GlobalCooldownSeconds | 4, 1.2 | One tank never chatters, and two bubbles rarely start together |
| Bubble.HoldSeconds | 2.6 | Long enough to read a short line mid-turn |
| Bubble.PopSeconds, FadeSeconds | 0.25, 0.2 | Quick pop in and out |
| Bubble.TagGap, StudsOffsetY | 12 px, 10 studs | The bubble stacks TagGap above the tank tag at every zoom so it never covers the name; StudsOffsetY is only the fallback before the tag is laid out |
| Feed.MaxVisible, HoldSeconds, FadeSeconds | 3 (unused since the K.O. splash), 1.8, 0.35 | A kill's K.O.! splash holds this long, then fades; the next kill replaces it. Where it sits is authored in `MatchKillFeed` |
| Thresholds.BigHitFraction, TinyHealthFraction | 0.4, 0.15 | Fractions of max health for the "big hit" and "barely alive" lines |
| Thresholds.LowFuelFraction, StrongWindFraction | 0.2, 0.7 | Fuel and wind (of `WindMax`) levels that start a complaint |
| Thresholds.FarMissStuds | 60 | A blast this far from every enemy counts as a wild miss |
| Chances | Hit 0.6, Gloat 0.3, TurnTaunt 0.25, FarMiss 0.5, OffMap 0.8, StrongWind 0.6, LowFuel 0.7, NoFuel 0.8; BigHit, Scratch, LastWords and SelfHit 1 | Common events speak only some of the time; self-hits and big hits always do. LastWords is unused (a kill shows only the K.O. splash), and Gloat waits out the splash |
| Awards.Max | 3 | Results awards shown at most |

### Transition doors (`TransitionConfig`)

| Key | Value | Why |
|---|---|---|
| Seconds | 0.85 s | Each slide, shut or open: slow enough to read as a deliberate transition |
| MinShutSeconds | 1.2 s | The doors hold shut at least this long so the logo registers, even when the next scene loads at once |
| MaxLoadSeconds | 4 s | The doors open as soon as the new ground has drawn (and, entering a match, the map's backdrop art has loaded); this caps the wait on a slow device |
| LobbyLead | 0.15 s | The doors start closing this long plus Seconds before Ending runs out, so they are shut as the lobby loads |

### Results (`ResultsConfig`)

| Key | Value | Why |
|---|---|---|
| Stage.Seconds | 6 | The pull-back plus a few seconds of fireworks; skipped if `RoundConfig.Phases.Ending + EndingChoice` could not hold it, its doors and the card's Ending |
| Stage.PushSeconds, CardsAt | 2 s, 0.7 | The shot opens on the winner and pulls back to the line-up; the cards appear as it settles |
| Stage.RocketSeconds | 0.6 s | How long each rocket takes to climb to its burst |
| Stage.CloseDelay | 0.6 s | The final blast is seen before the doors slide shut |
| Stage.FireworkGap, FireworkJitter, OpeningVolley, VolleyStagger | 0.4 s, 0.4, 3, 0.15 s | Three rockets launch as it opens, 0.15 s apart, then one every 0.4 s give or take 40% |
| Splash.Seconds, FillSeconds | 3, 1.2 | The Round Won splash and its XP bar fill |
| Revive.Enabled, Cost | false, 100 | Off |

### Stickers (`StickerConfig`)

Cosmetic only: in-match emotes popped above the sender's tank (or its wreck: a destroyed player spectating can still
send them). The server checks the cooldown, that the sender is in the round and that they own the sticker. Only the
three stickers marked `free` (Crying Laughing, Too Cool, Big Sob) are everyone's; the rest are saved in
`OwnedStickers` when won from a universal crate (`tier` sets their odds there). Bots send them too (`BotConfig.Emotes`).

| Key | Value | Unit | Why |
|---|---|---|---|
| Cooldown | 4 | s | One player cannot flood the arena with stickers; the panel dims for this long after a send |
| ShowSeconds | 2.5 | s | Long enough to notice mid-turn without covering the next shot |
| Pop.Size, StudsOffsetY, FloatStuds | 56, 20, 4 | px, studs, studs | Sits above the name tag and quip bubble, drifts up as it fades |
| Pop.PopSeconds, FadeSeconds | 0.3, 0.5 | s | Quick bounce in, soft fade out at the end of ShowSeconds |
| Pop.DimTransparency | 0.6 | transparency | Sticker icons while on cooldown |
| Pop.Sound | Notification | SoundEffects name | Fallback pop sound for a sticker without its own sound; turned down with Emoji Volume |
| Pop.Volume | 0.4 | volume | Designer: stickers must not be loud; scaled again by Emoji Volume |
| Pop.FloatSizes | 0.5 | emoji heights | How far the emoji effect rises over a sticker's show |
| Pop.Overshoot | 1.2 | x size | How far the emoji pops past full size as it appears |

### Settings (`SettingsConfig`)

| Key | Value | Unit | Why |
|---|---|---|---|
| Volumes (MasterVolume, MusicVolume, SfxVolume, EmojiVolume) defaults | 80, 50, 80, 80 | % | Music starts at half for a new player, so the game's sounds lead; the rest leave room above; music plays at MusicHeadroom x Master x Music, effects at SfxHeadroom x Master x Sfx, sticker sounds also x Emoji ([SoundMixConfig](#sound-mix-soundmixconfig)). The defaults are saved into every profile, so the headroom, not the default, quietens existing players |
| Settings.Stickers | on | toggle | Designer spec: stickers can be turned off |
| VolumeMin, VolumeMax | 0, 100 | % | Slider range; the server clamps and rounds every value into it |
| WriteGapSeconds | 0.1 | s | Per player and key; faster writes are coalesced to the latest value so a drag's end always saves |
| DragSendSeconds | 0.2 | s | How often a slider sends while dragging; the release always sends |

## Studio testing (`StudioConfig`)

Only read in Studio; live servers ignore it. A Workspace attribute `StudioAutoRound = false` turns the auto round off.

| Key | Value | Why |
|---|---|---|
| AutoRound | false | When on, playtests skip the lobby and start a round, and a new one after each ends |
| AutoRoundKind | "Solo" | One player gets a training round ("Bot" = practice duel); two or more get free-for-all |
| CheckSeconds | 1 | How often the server checks whether it can start the next test round |
| NeverDropIdle | true | Idle turns never drop a player during a Studio test |
| FakeMatchServer, FakeMatchMode | false, "Duel" | Plays the server as a match server: the waiting room, then the round with you and bots in every other seat (Studio cannot teleport, so this is the only way to see it there). The Workspace attributes `StudioFakeMatchServer` / `StudioFakeMatchMode` switch it without editing code |
| FakeNoShowIds, FakeArriveSeconds | {156, 261}, 8 | Real accounts seated in the fake match that never come: the waiting room shows them on their way, then a bot takes each seat after 8 s, as on a live server |
| QueueSeconds | 5 | Caps the bot-fill wait, so a queued playtest is in a match within 5 s |
| QueueOnJoin | false | Each player is queued once on joining, so Play reaches a match without walking into the queue zone |

## Analytics (`FunnelConfig`)

| Key | Value | Why |
|---|---|---|
| ClientGapSeconds | 0.5 s | The least time between two client reports of the same funnel step, so a client cannot flood the funnels |

## Balance log

| Date | Change | Why |
|---|---|---|
| 2026-09-30 | Economy: crates, medal bundles, daily streak, playtime gifts, account XP | Designer spec; placeholders are listed in [ECONOMY.md](ECONOMY.md) |
| 2026-10-01 | First tank-game values | New game ported from another project; every number is a starting guess for playtesting |
| 2026-10-05 | Level curve and rewards, per-level weapon stats, starting fuel 70, medal bundle amounts | Designer's value list |
| 2026-10-05 | Weapon upgrades need weapon XP from damage instead of Medals | Designer's weapon leveling system |
| 2026-10-05 | Medals only; 25 s turns, 20 s first turn, 6 s pre-game; fuel distance; hands of 3; special objects; War Crate weapons; medal crates; Streak Save | Designer's task list |
| Undated | Starting fuel 90 | So a turn can reach a better spot |
| Undated | Free Skin Crate: Bumper weight 1 (designer 0.5) | So the top skin is a chase, not a lottery |
| Undated | Direct skin, weapon and explosion prices x4 (skins from 289 / 975 / 1,499 R$) | So buying outright never undercuts players who win them from crates |
| Undated | Level road split into a free row and a VIP row | Most cosmetics moved to the VIP row; the free row keeps the gameplay |
| 2026-10-12 | Tank `MaxHealth` 150; `RoundConfig.WeaponLevelCapBelowLevel` 10; easier mastery tasks | LV 4 weapons and 80-90 damage specials ended fights in two or three hits; new players never face upgraded damage; stars came too slowly |
| 2026-10-12 | `ArmorRefreshRounds` 3, `HeroArmorPerExtra` 25, `KillArmor` 25; Repair Orb back on (weight 7, drops in); bigger field object hitboxes; daily stage kinds | Armor comes back during long fights, and the smaller side of uneven teams gets a fair fight |
| 2026-10-12 | Crate order (Weapons and War first); every 2% drop now 0.5%; free-weapon rarity weights 15 / 6 / 0.5 / 0.25 / 0.1 / 0.03 | The rarest drops stay a chase |
| 2026-10-14 | Kitty Litter a level-78 Legendary (7 pellets, 2 ammo, 72 / 84); Yo-Yo a level-0 starter and in the Starter rolls; level 20 pays a Universal Crate; Medal crate jackpots; airdrops last 3 rounds and heal 25% / armor 50% (refuels); Sudden Death from round 6; Bot Takeover for 39 Medals | Apex drops are hard for a new player to control; Medal-only players can still land premium items; long matches end sooner |
| 2026-10-14 | Weapon audit: Puppy Patrol B 50 -> 67, Bubble Trouble B 42 -> 54, Bloom Boom petal share 0.25 -> 0.35, Porcu-Pop landing share 0.6 -> 0.75, Crayon Rain `showerShare` 0.1 -> 0.05 | B below A made a direct hit weaker than a blast beside the tank; Bloom Boom and Porcu-Pop hit one tank for less than a Pop Shot; Crayon Rain's shower doubled its bonus into a 122-damage direct hit |
| 2026-10-14 | Warp Gates weight 6 (was 14), one pair at a time (`MaxWarpGates`), shells leave turned round sideways | They turned up too often, two pairs at once, and a warp that kept the shot's direction was rarely worth aiming for |
| 2026-10-14 | Tester feedback: quest Medals about doubled (daily 20-40, Beginner 25-40), `DailyResetCost` 175; daily challenges 20, the boss 40 (were 12); Medal Ball 25-200 (was 5-125); Weapons Crate 100 Medals (was 60); Doomsday 92 / 100, damage radius 18, upgrades 92-105 (was 100 / 100, 24, 100-115); Space Snacks share 0.45 (was 0.4) | Quests and challenges were too slow toward a crate; the paid Doomsday out-hit every Mythic, free or paid (pay to win), so it comes down to their level rather than the Mythics going up |
| 2026-10-14 | Daily quest Medals 10-20 (were 6-9), Beginner 10-15, `DailyResetCost` 100; playtime gifts spaced (Universal Crate 20 min); commonest free cosmetic duplicates 15 | Quests paid less than one match; idling and rejoining for gifts paid about as much as playing; with the Dupe Meter off the commonest duplicates returned 7% |
| 2026-10-14 | Playtime gifts 11 and 12: 2x Medals 30 min at 1 h 45, Epic Crate at 3 h | The Time Rewards panel has twelve cards and showed two empty; both reward long play, not idling |
| 2026-10-14 | Playtime gifts run per UTC day, kept across match-server trips and rejoins (were per session, restarted after 300 s away) | Going to a global-queue match or rejoining lost gift progress; per day also ends the rejoin farm |
| 2026-10-14 | Variety unlocks at level 15 and joins the free weapons in crates (Epic odds); was Starter Pack only | Locking an Epic behind one purchase was unfair; the pack still gives it early, or 150 Medals if owned |
| 2026-10-15 | Low-aim audit: Variety 50 / 60 (was 54 / 66; upgrades 50-61), `redBite` 1, `redHopReach` 12, `yellowBounces` 3, `yellowSteer` 0.5, `blueFuse` 1, `partyShare` 0.4; Donut Dash 40 / 46 (was 48 / 55; upgrades 40-48); Tick-Tock B 52 (was 58); Dirt Shark `distance` 30 (was 45); Wheelie Trio `seconds` 1.2 (was 1.8); Crayon Rain five crayons over 20 studs, each scattered up to 6 studs and 0.3 s (was six in a row over 16) | Players: "Variety is too OP", "Donut too OP", "weapons that do a lot of damage for little aim". A flat-ground model of damage against landing error put the homing and rolling weapons far ahead: Variety averaged about 60 within 40 studs of the tank (party pack about 160), Wheelie Trio 51, Dirt Shark 47, Tick-Tock 41, Donut Dash 39, against Pop Shot's 20 and a Legendary Puppy Patrol's 43. Each keeps its trick, with a shorter reach or a smaller payout |
| 2026-10-15 | Airdrops: arrival `Approach` 180, `PlaneAbove` 55, `PlaneSpeed` 200, `Freefall` 0.6, `FallSpeed` 60, `Settle` 0.4, `PausePad` 0.3 (about 3-4 s, was 6-7.5); `Chance` 0.5, `MaxActive` 3 (were 0.35, 2); spectators call one in (`MatchOffersConfig.SpectatorAirdrop`, 5 R$ or 25 Medals, one at a time); field objects placed in the shot lane, spread out and never over a tank (`Placement.LaneOverhang` 40, `MinLane` 160, `Candidates` 6) | Players: "make airdrop faster", "maybe more airdrops", "add so you can drop drops when spectating", "make the orbs position better" (most orbs spawned behind the tanks, out of play) |
