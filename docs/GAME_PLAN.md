# Game Plan

The design authority for Tank Game: what a match is, how players reach one, and what they keep between matches. The
numbers live in [BALANCE.md](BALANCE.md) and may change after playtesting; the other docs serve this one.

## Overview

- Tank Game is a 2D turn-based artillery game. Each player commands a tank on a side-on battlefield of destructible
  ground.
- Players take turns: drive a little, set the cannon's angle and power, choose a weapon, fire. Wind pushes every
  shell, every blast digs a crater, and the last tank (or team) standing wins.
- Modes run from a 1v1 duel and a 2-4 player free for all up to 5v5 teams.
- The game belongs to the artillery genre and is an original design. Names, art, audio, maps, weapons and UI are our
  own; nothing is copied from another game.

## A match

1. Players pick a mode in the Play menu (or walk into a queue zone in the Lobby). A full match starts at once after a
   short countdown. When the game is quiet, the longest-waiting player waits at most 30 seconds; then whoever is
   queued starts and bots fill the empty seats.
2. The server generates a fresh battlefield and places one tank per player, spread across the width. A Versus intro
   plays, then every tank may drive for 6 seconds before anyone can aim or fire.
3. Turns rotate in seat order; when the match has bots, a real player (or their side) always takes the first turn. The active player has 30 seconds, or 25 on their first turn (2:30 in a match against bots only).
4. On your turn you can drive left or right while fuel lasts (a tank starts every turn with 130 fuel; 100 fuel is 5
   tank lengths), set the angle (0-180 degrees) and power, pick a weapon from your hand, and fire once.
5. The shell flies under gravity and wind. It explodes on the ground, on a tank, or leaves the map. The blast carves a
   crater and damages every tank inside its radius, less towards the edge.
6. Damage takes armor first, then health. Tanks settle onto the new ground. A tank at zero health is destroyed.
7. The next living player takes their turn after a short pause. Wind changes every turn. Long matches get boring, so
   from round 9 Sudden Death begins (`RoundConfig.SuddenDeath`; from round 25 its damage rises every round, DAMAGE UP!): the DEATHMATCH banner returns as SUDDEN DEATH, every
   tank's armor is gone for good and every hit deals 1.5x damage. No single hit ever deals more than
   `WeaponConfig.MaxHitDamage` (140), so no stack of level, power bubble and Sudden Death one-shots a full tank.
8. The match ends when one tank or team is left, everyone is destroyed (draw), everyone leaves (cancelled), or the
   turn limit is reached and the most health wins.

- At the start of every third full round, every living tank's armor refills to full (ARMOR REFRESHED!).
- From the second round, special objects may appear in the air and bend, bounce or boost shots: gravity orbs, rebound
  barriers, warp gates, power, blast and frost bubbles, and repair orbs ([WEAPONS.md](WEAPONS.md#special-objects)).
- A player who lets three turns in a row run out is dropped from the match.
- Leaving mid-match (GIVE UP, or being dropped) takes the player straight back to the lobby, paid the leaver's quarter
  (nothing if nobody else was left playing). Everyone still playing is told ("X left the match"). In a team match a
  bot drives their tank on for the team under their name with " (BOT)" (`RoundConfig.Leavers`); it counts for the
  team but its kills earn nothing. In a free-for-all or a duel their tank fades off the field under a "LEFT" puff
  (not a kill), their turns are skipped and the round goes on to its verdict without them. A tank taken over with Bot
  Takeover goes back to its bot. A disconnect counts the same, without the pay. Once no player is left in a match,
  destroyed ones included, it ends abandoned.
- Players return to the Lobby after the results screen, or play again from it.

## Modes and teams

There are seven queues ([BALANCE.md](BALANCE.md#rounds-and-modes-roundconfig)): Free for all (2-4 players), 1v1, a
Beginner 2v2 for players at level 10 and under, and 2v2, 3v3 and 4v4 teams; 5v5 is on the menu as coming soon. A player is in one queue at a time.

- Teams are drawn at random, except that a party always plays on the same team. Most matches each side stands
  together (team 2 on the left); otherwise tanks stand left to right alternating teams.
- Real team matches (and custom team games) take team turns: the whole side aims and drives at once for up to 45 s,
  each tank locking in its shot (LOCKED IN shows on its nameplate). Once every tank on the side is in, or the clock
  runs out (anyone not in skips), the shots fire one at a time in lock-in order, each after the one before has landed,
  with the camera on each shell and every shot landing on the ground the earlier ones left. Then the other side goes. Bot practice, the Campaign and Daily
  Challenges keep one tank at a time. Each side usually spawns together, team 2 on the left.
- Uneven teams (bots filling a match, or an Outnumbered daily challenge) alternate turns side by side (A, B, A, B),
  each side cycling through its own living tanks. A tank on the smaller side starts with extra armor and a higher max
  for each tank its side is short, and each enemy it destroys gives some armor back.
- Blasts hurt everyone inside them, teammates and the shooter included, but a teammate takes only half damage.
  Hitting a teammate earns no damage or kill credit. A player who keeps hitting their team is warned, then for the
  rest of the match their shots no longer hurt teammates and the damage hits their own tank instead.
- A team wins when no enemy tank is left. At the turn limit the team with more total health wins; equal health is a
  draw.
- Every member of the winning team is paid as a winner, even one whose tank was destroyed. A player who quit is not.
- If a whole team leaves during the countdown, the match is cancelled.
- In a Beginner match, or any match with a player below account level 10, every tank fights at weapon level 1, so new
  players never face upgraded damage.

## Bots

- Queue-fill bots play and present like players: believable usernames, levels near the players', their own outfits,
  skins and explosions, and a place on the scoreboard.
- A match with bots counts in full: wins, rewards, quests and streaks; damage and kills on bots pay like on players.
- On its turn a bot thinks for a moment, tests candidate shots with the same simulation the server fires with, sweeps
  its barrel to the aim, then adds a deliberate aiming error so it can be beaten. Bots never aim at a teammate and
  avoid shots that would hit one.

## Servers and the queue

- Lobbies are public servers; matches are played in the lobby or on private match servers. A lobby never pauses for a
  match.
- **Local** matches only the players in this lobby and plays the match right here, with no teleport. A server runs up
  to `MatchmakingConfig.MaxLocalMatches` matches side by side, each with its own arena, turns, field objects, hands
  and scoreboard; every match packet goes only to that match's players. When every slot is taken, a ready local match
  goes to a match server of its own (live lobbies only; Studio waits for a slot).
- **Global** is one shared queue across every lobby, so players from different lobbies meet, with a teleport to a
  match server. The mode grid and the queue zones use `MatchmakingConfig.DefaultScope` (Global). Studio has only the
  local queue.
- A player on their last match's results screen is matched once that match closes, and players in a match cannot
  queue until it is over. The `InMatch` player attribute tells every client who is in a match, and each match's bots
  get server-unique negative ids.
- When a match is formed, a match server is reserved and its players are sent there together. The match server shows
  a waiting room (every seat's card, players and bots, joining one by one, and a countdown). The round starts once
  everyone has arrived, or after 25 seconds with a bot in the seat of anyone who never came.
- When the round ends, each player chooses PLAY AGAIN or LOBBY on the result screen, each with the same time from when
  their buttons appear (`RematchService`, alike on lobby and match servers). The players staying vote on the ground
  (a VIP's pick wins a tie; custom games keep the host's map) and the rematch starts where they are, in the same
  seats, with bots in the seats of whoever left. A real match needs two staying; a lone stayer goes back through the
  queue. Everyone else goes back to a lobby. Leaving mid-match sends that player back at once.
- A party is matched together and comes back together: it is sent home in one teleport (so it lands in one lobby)
  carrying its member list, and the lobby puts the party back together (`PartyService`). The lobby forms it as soon as
  everyone has arrived, or after 15 s with whoever did. On the result screen the leader's Play Again readies the
  whole party and the leader's Lobby takes undecided members along; a member who picks Lobby leaves alone and the
  party splits.
- While players travel, the screen shows the loading screen's doors and logo with JOINING YOUR MATCH... or BACK TO THE
  LOBBY... (`Assets/TeleportScreen`) instead of Roblox's default teleport screen, and the arriving server's loading
  screen opens on the same doors.
- Practice matches (Training Camp, the first match, campaign and daily stages) get a match server of their own on a
  live game. In Studio (no teleports) the queue and the round stay in the one server; `StudioConfig.FakeMatchServer`
  acts out a match server's waiting room instead.

## First match

A player with no matches played never sees the lobby first: as soon as their profile loads they are sent to a match
server of their own for a 1v1 against the Rookie Bot (`FirstMatchService`, `FirstMatchConfig`). How the hints look is in
[UI.md](UI.md#first-match-hints).

1. The Versus intro plays, then the five starter rolls open on the battlefield (the starting weapons, see
   [Tanks and weapons](#tanks-and-weapons)), and the first turn waits until they are claimed (at most 45 s). If the
   teleport fails, the rolls play in the lobby after 25 s.
2. The match is played on a fixed, drawn ground: the player always spawns on the left behind a hill and shoots first.
   The new player's turns last 150 s (`FirstMatchConfig.TurnSeconds`).
3. The hand is dealt with no draft screen (the draft is taught in a later match) and the pre-game is 2 s
   (`FirstMatchConfig.PreGameSeconds`), so the lesson starts within seconds of the rolls being claimed.
4. The lesson (`FirstMatchController`) has three steps: MOVE (drive up the hill to a flag), AIM (at a ring that
   marks an aim that hits the bot this turn) and FIRE. It only suggests and never blocks input: the player can drive,
   aim and fire at any step, and an early shot ends the lesson. A step the player is stuck on is done for them after
   part of their turn (drive 30 s, aim 40 s): the lesson drives them to the flag or sets the aim on the ring, and
   moves on. Once the lesson is at FIRE or done, 45 s of doing nothing fires the shot for them (on the hitting aim, if
   any).
5. The whole match is calm: wind only comes in at level 15 or on the harder map styles (`ArenaConfig.WindMinLevel`),
   so the first match teaches aiming alone. From the third shot the ring goes and every shot says HIT! or SO CLOSE!
   (the X marks where it landed). The wind lesson (`LessonWind`, MIND THE WIND!) is kept for a windy first match but
   does not run.
6. The Rookie Bot always loses: it aims short of the player (the server also undoes any damage it does to them), has
   60 health and no armor, and only fires the default weapon. Idle turns never drop the player.
7. The win reaches level 2-3; finishing the first match always tops the player up to level 2, even after a draw. The
   match counts in full (Medals, quests, stats).
8. Back in the lobby, the lobby guide ([UI.md](UI.md#lobby-guide)) walks `FirstMatchConfig.LobbyFlow`, spread over
   the first lobby visits (a step waits for its button to unlock, `LobbyPaceConfig`):
   - **Crate:** claim the level-2 Level Up Crate on the level road and open it (Scrapyard).
   - **Tanks:** equip the skin in TANKS.
   - **WeaponCrate:** VICTORY! fills their Supply Drop with the Victory Crate (Popcorn Party, its weapon XP filled to
     the first upgrade), which they claim there.
   - **Weapons:** upgrade Popcorn Party in WEAPONS.
   - **Complete:** TRAINING DONE!, then the first Beginner quest (Play 1 match, 150 Medals) is claimed in QUESTS.
   - **BuyCrate:** spend the Medals on their first Skin Crate (150).
   - **Play:** READY? points at PLAY. A player who left the guide on READY? and rejoins skips it and plays on their own.
   - **Invite:** once the party card unlocks (4 matches), PLAY WITH FRIENDS! points at it.
9. There is no second tutorial match. The guide runs only while the player has played at most
   `LobbyGuideMaxMatches` (4).

### The first five matches

One new idea per match, like Clash Royale's trainer battles or Brawl Stars' unlocks, taught by doing rather than by
text, and never more than one tip at a time:

| Match | New | How |
|---|---|---|
| 1 | Drive, aim, fire, then wind | The scripted lesson above |
| Lobby 1 | Level reward, equip a skin | Lobby guide |
| 2 | Aim from your last shot | CHECK THE X! tip on the second turn, once the first shot's dashed trail and X (`FxGhosts`) are on the ground (text only): too short means more power, too far less |
| Lobby 2 | Supply Drop, weapon upgrade | Lobby guide |
| 3 | Switching weapons | SWITCH WEAPONS! tip ringing the inventory button (it opens the weapon grid) |
| Lobby 3 | Quests, buying a crate | Lobby guide |
| 4 | Driving for a better shot, fuel | DRIVE CLOSER! tip ringing the fuel bar |
| Lobby 4 | Parties | Lobby guide |
| Up to 5 | First-time tips | OUT OF FUEL?, LIMITED SHOTS, once each, in a match with no other tip |

The tips are `MatchTipsController` and `MatchTipsConfig` ([UI.md](UI.md#match-tips)); the lobby side is
[UI.md](UI.md#lobby-pace).

- The first match ends in the lobby: PLAY AGAIN is hidden, and the server ignores the request.
- Quitting the first match (it ends Abandoned) finishes nothing: no lobby guide follows, and the next join sends them
  to it again.
- SKIP TUTORIAL (pressed twice) ends the whole tutorial for good.
- A request can never start a first match; admins replay it with `/firstmatch`.

## Practice

- **Training Camp** (the lobby's TRAINING CAMP button, `StartPractice { kind = "Bot" }`) starts a 1v1 at once against
  the server-run Training Bot, when the player is not queued or in a party.
- **VS BOTS** is a party's co-op match: in a party the same button reads VS BOTS 2V2/3V3/4V4 (also `bots_button` on
  the party panel) and the leader starts the whole party on one side of the team mode its size fills against as many
  bots (`StartPractice { kind = "PartyBots", difficulty }`, `MatchmakingService:StartPartyBots`). The leader picks
  the bots' skill (Easy, Normal or Hard, the `StageConfig.Skills` hands) with the Play menu's `bots_difficulty`
  button; Normal is the default. Every member must be in the lobby with their data loaded; a queued party leaves its
  queue. It plays in the lobby, or on a match server of its own when the lobby is full, takes single turns like other
  bot practice, and pays and counts exactly like the practice duel (it is a `"Bot"` practice round). PLAY AGAIN
  rematches it in place, or starts a new one from the lobby at the same skill.
- The bot has a normal tank (health, armor, fuel) and the arsenal of a low-level account, and plays like a queue-fill
  bot.
- Practice pays like a round with no winner: no win bonus, no Wins stat, no win streak change, and damage dealt to the
  bot earns nothing. The results screen still shows Won or Lost.
- Quests count practice duels, the Campaign and Daily Challenges in full: plays, wins, damage and kills on bots
  (`QuestService`, `RoundService:WinnerUserId`). A training round alone and custom games still don't, so friends can't
  trade quest wins.

## Campaign and Daily Challenges

- **Campaign** (`StageConfig.Chapters`, `StageService`): chapters of bot stages on a stage map. There is one
  chapter, Sunny Meadow: five stages, from Training Ground (1-1) to the boss Big Bertha (1-5). Each stage fixes its map, its bots (name,
  level, skill: Easy, Normal, Hard or Boss, and a boss's extra health) and a twist that only ever handicaps the player
  (stronger or no wind, less fuel, a start on part health, bots ganging up in a team match).
- The Campaign is closed (`StageConfig.CampaignOpen` false): its tab shows COMING SOON and its stages can't be played.
  When open, a stage opens once the one before it is cleared, and a chapter once earlier chapters hold its
  `starsToUnlock`.
- **Stars:** one for winning, one for finishing at or above the stage's health share, one for winning within its turn
  count (your own turns). The best stars per stage are saved in `CampaignStars`. A stage's first clear pays its
  `firstClear` Medals once, and clearing every stage of a chapter pays its chest.
- **Daily Challenges** (`StageConfig.Daily`) always run. Each UTC day the same three stages for everyone: one Duel, one
  Twist and one Outnumbered, drawn from the pool by the day number. A stage may add allies on the player's side, scale
  the wind, fuel or starting health, refresh armor more often, or make Repair Orbs more common.
- Each first win that day pays `DailyMedals` (`DailyBossMedals` for the boss), and all three pay that day's single prize (`DailyPrizes`: Medals one day,
  a Wheel Spin, Pick Any Card or a crate another). The board (`DailyChallenge`) resets with the day. A card can be
  skipped for Robux (SKIP, the `DailySkip` product), which counts it as cleared.
- A stage is practice: it pays like a round with no winner, damage on its bots earns nothing, and only its own Medals
  pay extra. It skips the queue, is solo only, and on a live game runs on a match server of its own (the roster carries
  the stage id). Play Again replays the same stage. Its stars popup shows once the player is back in the lobby.
- **Boss Challenges** (`ChallengeConfig`, the CHALLENGES tab): one player, or a whole party, against one giant boss bot
  (MEGA TANK) at Easy, Normal or Hard. The boss sits alone on team 2, is drawn and hit at twice a tank's size, has
  `healthPerPlayer` times a tank's health for every player it faces, and is dealt hands from its own strong weapons
  only. Solo or a party leader starts it (`StartPractice { kind = "Boss", challengeId }`, the same rules as VS BOTS:
  every member in the lobby and loaded, a queued party leaves its queue); members see LEADER STARTS. It plays and pays
  as practice (the "Bot" kind: no win bonus, Wins stat or streak), here or on a match server of its own, and Play
  Again repeats the same challenge.

## Play menu

The Play menu has five tabs ([UI.md](UI.md#play-menu)):

| Tab | What it is |
|---|---|
| PLAY HERE (opens first) | This lobby: the games players made here and everyone in the server |
| ONLINE | The mode grid; tapping a mode queues for it |
| CAMPAIGN | The campaign's stage map |
| DAILY | Today's three Daily Challenges; its badge counts the ones left |
| CHALLENGES | Boss Challenges, solo or with your party |

- **Games here** (`RoomService`): CREATE GAME makes a room for 1v1, 2v2, 3v3, 4v4 or Free for all, open to anyone or
  only the host's friends, with bots filling the empty seats or not. Others JOIN it from the list; the host can switch
  bots on or off, LEAVE hands the room to the next player, and START plays it here at once (players split across the
  two teams, bots near the players' average level in the rest). A room takes the place of any queue, and queueing or
  entering a match leaves it. A party stays together: the leader makes, joins and leaves for all of it (members see no
  JOIN, LEAVE, INVITE or 1V1), it keeps to one side in team modes, so it only fits where that side has room, and
  someone who joins the party later is brought into the leader's game if a seat is free.
- **Players here:** everyone else in the lobby with their level and what they are doing (LOBBY, IN A GAME or IN YOUR
  GAME, QUEUED <mode> with this server's queue count, IN MATCH, or LEARNING while on the lobby guide). A free player
  gets **1V1**, a challenge they answer from a popup (FIGHT! or NO THANKS, 20 s), and **INVITE** to a party; a player
  queued on this server gets JOIN. Players on the lobby guide are never challenged.
- **Watching** (`WatchService`, `SpectateConfig`): games in progress on this server are listed as LIVE rows, and a
  player IN MATCH gets WATCH. Watching shows the arena as a destroyed player sees it (the camera follows turns, or the
  tank picked with the arrows or Q/E), with STOP WATCHING; nothing in the match is the watcher's: no aim, emotes, offers
  or rewards, and no result screen (they go back to the lobby as the round ends). Only from the lobby, not while
  queued or in a game; the tutorial first match, solo training and test ranges can't be watched, and friends-only
  games only by a player's friends. Admins can watch any player's match from the admin panel or `/spectate name`.
- Once you are in a game, its own lobby takes the games list's place: each seat with its player (the host crowned) or
  OPEN SEAT, TEAM 1 on the left and TEAM 2 on the right in team modes, LEAVE, and for the host BOTS and START (others
  see WAITING FOR THE HOST). INVITE in the players list then invites into the game: they get the same popup as a
  challenge, reading INVITES YOU! with JOIN!, and an invite lets them into a friends-only game.
- Parties make, join and leave a game together, and in team modes stay on one side. Only the party leader can make,
  join, leave or invite; a member who tries gets "Only your party leader can do that" with a LEAVE PARTY button on the
  toast. A 1v1 challenge is solo, so a party member is told to leave the party first, with the same button.
- Rooms and challenges play as "Custom" matches. A win counts (win bonus, Wins stat, win quests) only for a player who
  played it out: `RoundConfig.CustomWins` turns of their own in a round that lasted long enough. Anyone else, and every
  quick join-kill-leave game, is paid as practice. Custom games never change win streaks, and damage on bots pays
  nothing, so friends can't farm wins.

## Battlefield

- A strip of terrain columns in the X/Y plane, generated from a seed as one of nine rounded landforms (rolling hills,
  a big hill, twin hills, a valley, a plateau, dunes, a slope, a bowl, mountains) with flat spawn pads, so every match
  has a different skyline. See [TERRAIN.md](TERRAIN.md).
- Craters are circles. A heightmap cannot hold an overhang, so a column whose surface is above the circle drops by the
  chord and a column the circle bites into is cut down to the circle's bottom.
- Tanks cannot climb a slope steeper than `TankConfig.MaxSlope` and cannot leave the map edges.
- Ground can never be dug below `ArenaConfig.MinHeight`; nothing falls out of the world.
- The map (sky, backdrop, colours) is chosen from the same seed and changes only looks ([MAPS.md](MAPS.md)).

## Tanks and weapons

- Tanks share the same base health, armor and move speed (the Standard class adds 1% health per class level). Fuel
  grows with account level (+10 at levels 30, 65 and 100).
- The arsenal has 35 weapons, from the unlimited **Pop Shot** to one-shot Mythics like **Spooky Surprise**. Each has its
  own action: splitting, rolling, burrowing, dropping from the sky, chaining, piercing. The full list is in
  [WEAPONS.md](WEAPONS.md).
- Every account starts with five weapons: Pop Shot, Triple Scoop, Tick-Tock, Yo-Yo and Donut Dash (the first
  match's starter rolls). The other 25 free weapons unlock with account level (Kitty Litter, a Legendary, at level 78),
  or earlier from the Weapons Crate (Medals). The other 5 are War weapons: from
  the War Crate (Robux), the VIP road (two of them), or bought outright by accounts that can't open crates.
- Every 3 turns you are dealt a hand of 3 random weapons you have, each with that weapon's ammo. Pop Shot is always
  there. You can reroll a hand for Medals, and after six turns buy All Weapons for Robux: one shot of every weapon you
  have, for the rest of that hand.
- Weapons level up to 4 with weapon XP from the damage they deal, upgraded on the lobby's Weapons panel. Each weapon also
  has three mastery stars that add a shell trail, never power.
- Damage is decided by the server from the impact point. Clients only animate the path the server sent.
- Skins and explosion styles each have a free crate (Medals) and a premium crate (Robux)
  ([COSMETICS.md](COSMETICS.md)).

## Progression

- Medals are the only currency. Players keep Medals, cosmetics, owned weapons, weapon levels and XP, account XP, stats,
  quests, streaks and settings between matches. Nothing about a battlefield is saved.
- A match pays 3, 5 or 8 Medals for lasting 1, 3 or 5 turns, plus 4 for a win. Account levels (1 to 100) unlock
  weapons and extra fuel, and the level road pays a reward on every level, with a second VIP row
  ([PROGRESSION.md](PROGRESSION.md)).
- Cosmetics change looks only.
- Tank classes are designed (Standard free; Heavy, Scout and Sapper for Medals; Marksman for Medals and 10 wins), each
  a trade-off that never makes a shot impossible for another tank. The server applies them, but no screen sells or
  equips one, so every player plays Standard ([PROGRESSION.md](PROGRESSION.md#tank-classes)).

This creates the loop: Play -> Win or Learn -> Earn Medals, XP and weapon XP -> Unlock a Weapon or Cosmetic -> Play
Again.

## Lobby

The Lobby shows your tank and avatar, PLAY, the shop, the garage (tanks, weapons, explosions and emotes), crates, quests,
time rewards, leaderboards, your profile and level road, the party card and an offer card. Every shop item shows its
name, price, owned status and what unlocks it. Layout and behaviour: [UI.md](UI.md#lobby).

### Live events

- The game's next event shows as an EVENT button on the lobby HUD and a popup with its art, text and a countdown
  (`Lobby/Menus/EventController`). NOTIFY ME opens Roblox's own RSVP prompt (`SocialService`).
- Events come from the `LiveEvents` experience config (JSON, edited on Creator Hub without a publish).
  `LiveEventService` reads it through `ConfigService`, checks and clips each entry and sends the list to clients. Each
  entry links a Roblox experience event by `eventId`; with no config, Roblox's own upcoming events list is used. Format:
  [UI.md](UI.md).
- The planned Campaign Update event (31 Oct 2026) needs new Campaign chapters first
  ([ROADMAP.md](ROADMAP.md#next-steps)).

## Design goals

- A turn is a small puzzle: read the wind, read the slope, pick the angle.
- Destruction matters: a good shot changes the next ten.
- Matches are short and readable on a phone.
- The server decides every outcome. Clients never decide damage, turn order or rewards.
- Paid content is mostly cosmetic or speeds up progression. At the designer's request some things sell power: War
  weapons, Robux weapon upgrades, All Weapons and rerolls in a match, and the Daily Challenge SKIP. Keep them in reach of
  free players (weapon XP, comparable free weapons) ([MONETIZATION.md](MONETIZATION.md#designer-exceptions)).

## Analytics and error reports

### Onboarding funnel

`Shared/Config/Core/OnboardingFunnel` numbers the steps 1-41 in the order a new player meets them. `FirstMatchService`
logs each once per player through `AnalyticsService`, persisted in `FunnelStep` as `STORED_BASE` (10000) + step;
renumbering the funnel bumps `STORED_BASE` so saved values migrate. Never rename a live step: the dashboard keys
history by name.

| Steps | When |
|---|---|
| Started | A new profile loads in a lobby |
| MatchStarted, RollsShown, RollsCollect, RollsClaimed, HintDrive, AimShown, HintAim, FirstShot, SecondTurn, SecondShot, ThirdShot, MatchFinished, ResultsShown | The first match (RollsShown when the client opens the rolls, after the loading screen and the match-start splash; RollsCollect when their TAP TO COLLECT shows, after the roll animation; AimShown when the AIM lesson first shows; HintDrive and HintAim when the client reports the drive and aim steps done, by the player or by the lesson; SecondTurn when their turn comes back after the bot's; SecondShot and ThirdShot split players who left mid-match from ones who played on; ResultsShown when the client shows the result card) |
| LobbyShown | Back in a lobby after it (on the next join after a match server, or as the match closes when it was played in the lobby) |
| GuideCrateOpen, GuideCrate, GuideTanksOpen, GuideTanks, GuideTanksClosed | The lobby guide's first visit, panel by panel: the level road opened, the crate claimed, the garage opened, the skin equipped, the garage closed (the client reports the open, equip, claim and close marks, `FirstMatchService` GUIDE_MARKS, each only between its `after` step and itself). The funnel showed players stuck in the open garage, so where a visit loses them is in the funnel itself |
| PlayMenuOpened | The Play menu opened from the guide's READY? on PLAY after the first visit |
| SecondMatchQueued | Joined a queue after the first visit (the guide, paused until the Supply Drop unlocks, points at PLAY once per visit instead of going quiet: the `PlayNow` guide step, which stays until they join a queue or start any match, Training Camp or a room included) |
| SecondMatchFinished | Their 2nd match played (tutorial included), which unlocks the Supply Drop and WEAPONS for the next visit; logged once GuideTanksClosed is done: as a match closes, on their next lobby join (a match played on a match server ends after they have gone home), or as they finish a guide step, so a player who played before finishing the first visit counts as they finish it (`OnboardingFunnel.MatchMilestones`; `FirstMatchService` warns at startup if their match counts stop matching `LobbyPaceConfig.Unlocks`). Drop-off here is a player who never came back for a 2nd match |
| GuideDropClaim, GuideWeaponCrate, GuideWeaponsOpen, GuideWeapons, GuideWeaponsClosed | The second visit (GuideDropClaim: the guide found the Supply Drop's CLAIM and rang it; GuideWeaponCrate: the Victory Crate opened from the Supply Drop, `GameEvents.CrateOpened`; then WEAPONS opened, the weapon upgraded, the panel closed) |
| ThirdMatchQueued | Joined a queue after the second visit (the same `PlayNow` nudge) |
| ThirdMatchFinished | Their 3rd match played, which unlocks QUESTS and CRATES; logged once GuideWeaponsClosed is done |
| GuideQuestsOpen, TrainingComplete | QUESTS opened (it closes by itself after the claims), then the first Beginner quest claimed and TRAINING DONE! shown |
| GuideShopOpen, GuideBuyCrate, GuideShopClosed | The shop opened; the guide's crate step passed: bought, or the shop closed (where crates are barred, or Medals short, it is skipped). A real purchase also logs `GuideCrateBought`; then the shop closed |
| GuideStarterPackShown, GuideStarterPack | The Starter Pack popup shown, then closed (both skipped when it can't be bought) |
| QueueEntered | Joined a real queue after finishing the training (queueing out of the guide early does not end it) |
| RealMatchFinished | Their first real match (any match after QueueEntered) ended without being abandoned: the drop-off right after the tutorial |
| InviteShown | The invite nudge, which waits for RealMatchFinished so it never takes over the guide while they queue from READY? |
| GuideDaily | The Daily Challenges shown in the Play menu, after the invite; the last step |

- Only the step reached is sent: Roblox completes any skipped earlier step itself and keeps only a player's first
  pass, so only steps every new player passes are in it.
- Values saved under the seven older numberings (9000 + step, without RollsCollect and AimShown; 8000 + step, without SecondTurn, ThirdShot, ResultsShown,
  PlayMenuOpened, GuideDropClaim, ThirdMatchQueued, the QUESTS and shop marks and GuideStarterPackShown; 7000 + step, without SecondShot, the panel open/close steps and
  SecondMatchQueued, where GuideTanks and GuideWeapons map to the panel closed; 6000 + step, without the Starter Pack
  and Daily steps, where a finished funnel stays finished; 5000 + step, without the match milestones; 4000 + step, with no
  HintDrive and an unreached GuideLevels; 3000 + step, which had the rematch's three steps) are mapped step for step
  on load (`AnalyticsService` OLDER_NUMBERINGS): a player past a guide step under 5000 had played the matches it waits
  for, a GuideLevels player resumes at GuideTanks and one inside the rematch steps at TrainingComplete; anything older is
  migrated as past onboarding if they have played, else back to the start. Players who had played before the funnel existed
  are marked past it without logging, so they never show up as new players.
- Custom events: `FirstMatchWon` (1 or 0), `GuideCrateBought` (1, the guide's crate really bought), `TutorialSkipped` (with the step
  they were on), `TutorialAssisted` (the funnel step the lesson did for them: HintDrive when it drove them to the flag,
  HintAim when it set the aim) and `JoinRevealSeconds`.
- Progression events (`AnalyticsService:LogProgressionComplete`): `AccountLevel` for each account level cleared (from
  `GameEvents.AccountLevelUp`) and `Rank` for each rank, so the dashboard shows how long players take per level.
- The join funnel (one session per server visit): Joined, DataLoaded, Spawned (first character), Revealed (the loading
  screen handed off).

### Recurring funnels

`FunnelConfig`, `FunnelService`: every attempt is its own funnel session. The first step opens one; later steps count
only inside an open attempt, only moving forward; the last step closes it. The client may report only the steps marked
`client` (panel opens and claims, through the `FunnelStep` packet, at most every 0.5 s per step); every other step
comes from a `GameEvents` signal.

| Funnel | Steps |
|---|---|
| Match | QueueJoined, MatchFound, Arrived, RoundStarted, FirstShot, RoundFinished, PlayAgain. The lobby carries the attempt to the match server in the teleport data, and the match server checks it before using it (Arrived as they join it; a match played in the lobby arrives as its round starts). A party leader's PLAY AGAIN counts for every member it takes along. A rematch in place opens no new attempt (no queue). Practice rounds and the first match never open one |
| Crate | CratesShown (inventory opened, or the shop's CRATES), CrateOpened, RewardClaimed |
| Daily | Offered (ready on join), Claimed |
| Upgrade | PanelOpened (Weapons panel), WeaponPicked (a weapon card), Upgraded (with XP or Robux) |
| Quest | QuestCompleted, PanelOpened, RewardClaimed |

Quest and Daily keep one attempt open, so a second finished quest does not restart it.

### Match health events

`MatchAnalyticsService`, as Roblox custom events (fields 1, 2, 3 are the dashboard's custom fields):

| Event | Value | Fields |
|---|---|---|
| `MatchStarted` (per player) | Bots in the round | mode; kind (`AllPlayers`, `BotFilled`, or `Practice:Bot`, `Practice:Solo`, `Practice:First`, `Practice:Stage`, `Practice:Custom`); `bots:n` |
| `MatchAbandoned` (a player leaves a round still alive) | The turn it happened on | mode, kind, why (`Quit`, `Idle`, `Disconnected`) |
| `MatchCompleted` (per player who saw it out) | Turns played | mode, kind, result (`Won`, `Lost`, `Draw`, `Abandoned`; team modes by winning side) |
| `QueueJoined` | | |
| `QueueLeft` | Seconds waited | why (`Matched`, `Cancelled`, `LeftZone`, `PartyChanged`, `Disconnected`, `SwitchedMode`: another mode or the other queue) and a wait bucket (`<10s` to `120s+`) |

- Abandonment rate = MatchAbandoned / MatchStarted.
- Queue drop-off = QueueLeft that is not Matched / QueueJoined; time to match = the average value of Matched.

### Joins and leaves (server log)

`AnalyticsService` writes plain server-log lines (no names or UserIds) to watch where players are lost:

- `[Leave] stage=<where> funnel=<step> band=<time>` (a warning, bounded so the log groups it) on every leave, with
  the exact seconds in a printed copy. The stage is where they were: `Loading:Profile` (save still loading),
  `Loading:Screen:<stage>` (never got past the loading screen; the stage is the one the client last reported: `Download`
  when nothing arrived, i.e. still downloading or starting its controllers, then `Controllers`, `FirstMatch`, `Arena`,
  `Art` or `Lobby`), `Match:<Real|First|Custom|...>:<Starting|Playing|Results>`,
  `MatchServer:Waiting`, `Queue:<mode>`, `Lobby:Room`, `Guide:<step>` or `Lobby`. `funnel` is their onboarding step,
  or `Done`.
- Leaving while still loading is also an error (`[Join] ERROR player left still loading`), so it shows in `/errors`.
- `[Join] still loading after 30s` (a warning) and `after 90s` (an error) while a join sits on the loading screen, and
  `[Join] slow loading screen: Ns` once one that took over 20 s hands off, naming its slowest stage. The printed
  `[JoinTiming]` line lists every stage's seconds (`Download=34 Server=0 Save=1 Controllers=2 ...`), sent by
  `JoinTelemetryController` from `LoadingHandler`'s `LoadingStage` and `LoadingStageTimes` attributes.
- `[LeaveStats]` tallies the stages every 10 leaves and as the server closes.

### Error reports

`ErrorReportService` collects every script error on the server and on its players' clients
(`Core/System/ErrorReporterController` sends each distinct client error once, at most 25 a session), de-duplicated
with a count. Admins read them with `/errors` ([UI.md](UI.md#admin-tools)); Roblox's own Error Report keeps the history
across servers.
