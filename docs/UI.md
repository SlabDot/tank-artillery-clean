# UI

What every screen does and how it moves. How screens look (colours, text, cards, buttons) is in
[UI_STYLE.md](UI_STYLE.md); the authored instance names that code binds are in [WORLD.md](WORLD.md); timings and
other tunables are in [BALANCE.md](BALANCE.md).

## Rules

- Every screen is a ScreenGui authored in Studio ([WORLD.md](WORLD.md#startergui)). Its controller finds the parts
  by name and fills them in.
- Still built from code: the queue zone billboards (`Shared/Util/Ui/WorldLabel`), the admin and debug overlays, and
  the Crates & Inventory window (`Shop/ShopPanelController`, hosted in `LobbyController`'s `LobbyUi` ScreenGui).
  Nothing opens that window, so it and the earned shop inside it (tank classes, paints) are unreachable.
- Controllers only draw and send intents. The server decides every outcome: whether a move or a shot is legal, what
  a crate drops, what a claim pays.
- `Shared/Util/Ui/UiTheme` holds colours, fonts, the corner radius and the code-built UI factories.
  `UiTheme.BindScale` adds a `UIScale` from the viewport size (reference 1000 x 600, clamped 0.6 to 1.35), so one
  layout fits a phone and a desktop window.
- Every weapon and skin card shows its render (`ImagesConfig.Weapons`, `ImagesConfig.Skins`); the 3D model is only
  the fallback.

## Screens

| Screen | ScreenGui | Controller |
|---|---|---|
| Loading screen | `ReplicatedFirst.Loading` | `LoadingHandler` |
| Lobby HUD | `LobbyHud` | `Lobby/Hud/LobbyHudController` |
| Play menu | `QueueGameModes` | `Lobby/Play/QueueController`, `PlayHereController`, `CampaignController` |
| Searching | `QueueSearching` | `Lobby/Play/QueueController` |
| Shop | `LobbyShop` | `Shop/LobbyShopController` |
| Weapons panel (garage) | `LobbyWeapons` | `Shop/Weapons/WeaponsPanelController` |
| Mastery, Collection, Dupe pick | `LobbyMastery`, `LobbyCollection`, `LobbyDupePick` | `Lobby/Progress/MasteryController`, `CollectionController`, `Shop/DupePickController` |
| Odds | `LobbyOdds` (opened by the ODDS buttons on shop crates, held items, the Starter Pack's Skin Ticket and the VIP and Tank Club cards) | `Shop/OddsPanelController` over `Shared/Util/Data/RandomOdds` |
| Level Rewards | `LobbyLevelRewards` | `Lobby/Progress/LevelRewardsController` |
| Profile | `LobbyStats` | `Lobby/Menus/PlayerStatsController` |
| Quests | `LobbyQuests` | `Lobby/Progress/QuestController` |
| Time Rewards | `LobbyTimeRewards` | `Lobby/Rewards/GiftsController` |
| Settings | `LobbySettings` | `Lobby/Menus/SettingsController` |
| Leaderboards | `LobbyWinStreaks` | `Lobby/Menus/LeaderboardController` |
| Inventory | `LobbyInventory` | `Lobby/Rewards/InventoryController` |
| Party | `LobbyParty` | `Lobby/Social/PartyController` |
| Reward reveal | `LobbyReveal` | `Arena/Results/RewardRevealController` |
| Starter Pack, VIP | `LobbyStarterPack`, `LobbyVip` | `Lobby/Offers/StarterPackPanelController`, `VipPanelController` |
| Streak Save | `StreakSave` | `Lobby/Offers/StreakSaveController` |
| Event popup | `LobbyEvent` | `Lobby/Menus/EventController` |
| Lobby guide | `LobbyGuide` | `Lobby/Guide/LobbyGuideController` |
| Waiting room | `MatchWaiting` | `Arena/Match/MatchWaitingController` |
| Transition doors | `MatchTransition` | `Arena/Match/TransitionController` |
| Versus intro | `MatchVersus`, `MatchDeathmatch` | `Arena/Results/VersusController` |
| Match HUD | `MatchHud`, `MatchWeaponGrid` | `Arena/Match/ArenaHudController` |
| Weapon hand | `MatchWeaponRoll` | `Arena/Moments/DraftController` |
| Airdrop weapon card | `MatchAirdropReward` | `Arena/Moments/AirdropRewardController` |
| First-match hints | `MatchTutorial` | `Arena/Tutorial/FirstMatchController` |
| Results | `MatchRoundWon`, `MatchResults` | `Arena/Results/ResultsController` |
| Toasts | `Notifications` | `Core/Ui/NotificationController` |

## Shared behaviour

### Panels and focus

`Lobby/LobbyPanels` keeps one lobby panel open at a time; `Core/Ui/UiMotion` animates it and `Core/Ui/UiFocus`
handles focus.

- A panel registered with a `root` pops in (from scale 0.86 with a small slide, 0.32 s) and shrinks out (0.2 s)
  before it hides. Reopening it during the close cancels the close.
- Opening a panel blurs the world and slides the lobby HUD off screen. A panel registered with `sharp = true`
  (Weapons) keeps the world sharp, so the weapon range shows through it.
- While a panel has focus, an invisible full-screen catcher (`FocusShade`, DisplayOrder 15) closes it when the
  player clicks outside it. A click inside the panel's own rectangle never counts (`UiFocus.Focus`'s `area`), even
  where its art lets the click fall through. Nothing is drawn over the HUD. Panels sit at DisplayOrder 20.
- Lobby HUD buttons ignore clicks while a panel is open and for the 0.35 s the HUD takes to slide back
  (`UiFocus.HudBusy`), so the click that closes a panel, or a quick one after, never opens whatever slides back under
  the cursor (TANKS under a closing reward reveal).
- The full-screen Weapons panel registers `slides` instead of a `root`, because scaling a whole screen would pull
  its edges in. Each part slides in from its own edge, one after another (`UiMotion.SlideIn`, 0.42 s, 0.05 s
  apart): the info column from the left, the dock from below, the big button from the right, the close X and Medal
  count from above. They slide out together (`UiMotion.SlideOut`, 0.22 s); a reopen cancels it.
- Match Stats and the sticker panel shrink out when closed. Clicking outside Match Stats closes it.
- A small popup over a panel (ODDS, Mastery, Collection, Dupe pick) sits on its gui's `popup_shade` button
  (`Core/Ui/PopupShade`): it fades in grey over the panel, swallows clicks meant for it and closes the popup when
  tapped. While it shows, every scrolling list outside the popup's gui is locked, so the mouse wheel never scrolls
  the shop behind it.

### Buttons

- Every button in a panel or the lobby HUD grows 5% on hover and squashes to 93% on press. A `HoverScale`
  attribute on the button overrides the hover size (`UiMotion.Button`).
- A button that already has a `UIScale` is animated by its own controller and left alone.
- On a gamepad, selecting a button acts as hovering it.

### Lists

Lists cascade in on open (`UiMotion.StaggerChildren`, at most 14 items): quest rows, win-streak rows, the weapon card
strip (on every tab switch), time-reward cards, shop sections, match-stats rows and the three cards of a weapon hand.

Every scrolling list (every `ScrollingFrame` in PlayerGui, including ones added later) can be dragged with the mouse
as well as scrolled with the wheel, the bar or a finger, and glides a little after the release
(`Core/Ui/DragScrollController`, `DragScroll`). A press only becomes a drag after a few pixels, so clicks still work,
and a drag never presses the button it is let go over. Lists with nothing to scroll ignore it; in nested lists the
inner one drags; a control that turns its list's scrolling off while it drags (the Settings volume sliders) wins.

### Toasts

`Core/Ui/NotificationController` clones toasts from the authored `Notifications` ScreenGui, for the server's `Notify`
packet and for local `Show` / `ShowBottom` calls.

- A toast pops in; an error also shakes. Each stack shows at most two, each held 2.2 s. A repeated message re-pops
  the toast already showing it.
- Errors and warnings show at once. Every other toast waits its turn: one at a time, at least 0.8 s apart, with only
  the newest three waiting (older ones are dropped, and a repeated text waits once).
- While the player's own round is Active, waiting toasts hold until it ends, so only errors pop up mid-turn.
- A toast with a button waits longer: from the moment the player is in a match (the results screen included) until
  they are back in the lobby, so its button is never covered or lost to the trip home. Plain toasts still show on
  the results screen.
- While the lobby guide's hint or a reward reveal is on screen, ordinary toasts wait; errors and warnings still show.
- While a menu has focus, the top stack slides up to the screen's top edge (registered with `UiFocus`), clear of the
  panel's header, and slides back when it closes.
- In a match (any phase) toasts use the `match` stack, just under the match header. In the tutorial match
  (`practice == "First"`) they use the bottom stack instead, because its hints sit at the top.
- What another screen already shows gets no toast: the round's Medals, XP and level-up are on the results screen,
  and a shop purchase gets only the server's "Unlocked ...!" or its reason.
- An action toast carries a button (the `toast_action` template) and stays 5 s: the server's `LeaveParty` action
  (LEAVE PARTY, which fires `PartyLeave`) on a refused party or room action, and `ShowAction` for client nudges.
- `Lobby/Progress/ProgressHintController` sends progress nudges as action toasts, each once and only in the lobby: a
  weapon ready to upgrade (UPGRADE), a mastery star ready to claim (CLAIM), or a star whose tasks are done but whose
  weapon level is missing (LEVEL UP). The button goes straight there.

### Badges and NEW items

`Core/Ui/Badge` drives a red authored `badge` frame with a `badge_text` count: `Badge.Set(badge, count, text?)` hides
it at 0 and reads 9+ above 9, or shows `text` in place of the number. It pops in, bumps when the count grows, and while up it breathes and wiggles every 4 s,
staggered so a row of badges never moves in step.

| Lobby HUD badge | Counts |
|---|---|
| PLAY | Today's Daily Challenges left, until the Play menu has been opened that day |
| REWARDS | Gifts ready to claim |
| SHOP | Today's daily reward |
| QUESTS | Finished quests not yet claimed, on every board |
| WEAPONS | Weapons ready to upgrade, new weapons and explosions, and claimable mastery stars |
| TANKS (`customize_button`) | New skins |
| Level plate | Level and VIP road rewards waiting |

- The counts are checked every second. A toast says so when a count grows in the lobby (not in the first 10 s after
  joining). REWARDS and QUESTS also wiggle the whole button now and then while their count is up (`UiMotion.Wiggle`).
- Badges also sit on the Quests tabs, the Play menu's DAILY tab (challenges left today, until cleared), the
  Profile's COLLECTION button, and the Weapons panel's mastery stars ("!" when a star is ready to claim).
- PLAY's copy of the daily count goes once the Play menu is opened (`SeenController:MarkDaily`, from
  `CampaignController`): `SeenItems` keeps `"Daily:<day>"` for today only, so it stays quiet across matches and
  rejoins until the next day's picks.
- NEW means owned but its card never opened. `SeenService` saves what has been seen (`SeenItems`, keyed
  `"<Kind>:<id>"`; a profile's first load marks its whole collection so far as seen, except emotes) and sends the
  unseen lists (`SeenState`) on lobby and match servers alike. `Core/System/SeenController` holds them, and `MarkSeen`
  clears an item when its card is selected (an emote when the match's emote panel opens; see Stickers).
- In the Weapons panel, the WEAPONS, TANKS and EXPLOSIONS tabs and every card carry a badge in their top-left corner
  that reads a word, never a count: NEW for anything unseen, else UP for a weapon ready to upgrade. Opening the panel from the HUD goes straight to the first weapon ready to upgrade,
  else the first new weapon; opening it on a tab goes to that tab's first new item.

### Performance

Idle animations run only on what can be seen. `Core/Ui/OnScreen` (`Check`, `Track`) says whether a gui is shown, on
screen and inside its scrolling list.

- `BackdropController` sweeps every `Backdrop` card four times a second and pauses the drift and glow of those out of
  view.
- `ShopMotion.Idle` turns only the visible glows and crates.
- The level road (`LevelTrack`) places its 100 columns at fixed positions and keeps only those near the view (and
  the one being scrolled to) visible.

## Loading screen

`LoadingHandler` (ReplicatedFirst) clones the authored `Loading` ScreenGui during the join.

- It is the match transition's doors, shut, with no seam showing, and it stays up at least 3 s.
- The logo, bar and tip wait up to 3 s for their own art, so nothing pops in half-drawn, then animate in: the
  sunburst fades in and turns, the logo drops in big with a bounce and sways, and the bar, status and tip slide up
  one after another.
- A tank drives along the bar as it fills and hops when the status changes: LOADING THE GAME, WAKING THE SERVER,
  LOADING YOUR SAVE, PREPARING THE LOBBY, then READY!.
- One of 20 tips fades to the next every 4.5 s, or explains a stalled stage. A stage stuck for 15 s says so instead
  (still downloading the game, waking the server, loading your save; BUILDING THE BATTLEFIELD after 8 s). At 30 s in
  all it warns "This is taking longer than usual. If it doesn't load soon, try rejoining.". At 45 s it opens anyway
  if only the arena or art is still loading; with no server framework, save or client controllers yet it stays shut
  and says "Something went wrong loading the game. Please leave and rejoin." (opening then would show screens nothing
  has bound). After the save it also waits for `ClientFrameworkReady` (set by `ClientLoader` once every controller has
  run Init), so neither the skip line nor the normal path opens onto unbound screens. A save
  whose setup fails after loading kicks with "Data could not be loaded. Please rejoin." (`DataManager`) instead of
  leaving the screen waiting. Arriving by teleport, a stall drops the teleport's cover so its message shows.
- Before the reveal only the art that shows as the doors open is preloaded (`LobbyHud` and `LobbyParty`, about 47
  images, at most 4 s). Other ScreenGuis load when first opened. On a lobby server the lobby world's meshes and
  textures (`Workspace.Lobby`) start loading as soon as the game has, alongside the server and save waits, and the
  reveal waits for them too (at most 8 s at the last stage), while the camera orbits slowly, high over the lobby tank.
- 8 s in, once only art is left to preload, a `skip` line fades in under the tip (TAP TO SKIP, CLICK TO SKIP or
  PRESS A TO SKIP by input). A tap, click, A, Space or Enter opens the doors at once without waiting out the art. It
  never shows while the server, save or client controllers are loading, while a new player waits to enter their
  first match, or while the arena is being drawn.
- When the join is ready, the logo, bar and tip pop away and the doors slide open (`Transition_Open`) as the blur
  clears. The camera starts gliding down to `CameraView` at once (1.8 s); 0.2 s in, `LoadingScreenDone` starts the
  HUD's slide-in and the lobby tank's drive-in, so everything arrives together. The HUD stays hidden until its parts
  have moved off screen, so it never shows in place first.
- The lobby tank drives onto its spot, rocks to a stop and raises its cannon. It stands three-quarter on, its cannon
  pointing to the screen's left and 35 degrees toward the camera (worked out from `CameraView`), so the barrel reads
  in profile.
- Returning from a match cuts straight to the lobby view with no intro.
- On a match server the loading screen stands in for the transition doors (see [Scene changes](#scene-changes)).
- In a match (on a match server, or a new player's first match on the lobby server: with no XP yet it waits up to
  3 s for `InMatch`) its last stage is BUILDING THE BATTLEFIELD instead of PREPARING THE LOBBY: it waits (at most
  20 s) for `ArenaController` to set the `ArenaDrawn` player attribute, once the ground is drawn and the scenery,
  ground and tanks have preloaded (the tanks asked for first and on their own, so the opponent's skin is never
  queued behind the map), then up to 4 s more for the art of `MatchHud`, `MatchVersus`, `MatchMapTitle` and
  `MatchWeaponRoll`, every weapon's icon (the match roll and the first match's starter rolls spin through them all)
  and all of `LobbyReveal` (the starter rolls and their YOU GOT 5 WEAPONS! cards), and the five starter weapons'
  models, effects and sounds (`Shared/Util/Match/WeaponArt`). So a player never lands on a bare sky with a
  half-drawn HUD, blank roll tiles, a reveal that waits on its own art or a first shot that waits on its shell.

## Lobby

### Layout

The lobby HUD is `LobbyHud/HUD_3`, bound by `LobbyHudController` and hidden in a match. It follows the Brawl Stars
layout and keeps off the top corners, where Roblox's chat (left) and player list (right) sit; `PlayerListController`
shows the player list only in the lobby, and `TutorialChatController` hides the chat during the tutorial (the first
match and the lobby guide's steps), where it sat over the hints and popped open on hover; consoles keep chat hidden
for good.

- Top centre: the Medal counter. It rolls to the `PlayerData.Medals` mirror and pops when it goes up.
- Medals earned in a match land while the HUD is hidden, so the counter holds the old number. Back in the lobby
  (on the same server, or on a new one: the match server sends what each player gained home with the teleport as
  `medalsGained`), the HUD slides in, coins burst from the middle of the screen into the counter, the counter rolls
  up over 1.2 s, and a gold "+N" (`LobbyCoinFly.gain_text`, ComicGold) pops under it, then rises into it and fades.
- Centre: your tank, with the level plate on the bottom row.
- Left: the menu column.
- Right: the party card, with the offer card under it.
- Bottom left: SHOP and TANKS (the garage). Bottom right: a big PLAY.
- Roblox's top bar: DAILY and SETTINGS ([Top bar](#top-bar)).

### HUD buttons

| Button | Opens |
|---|---|
| PLAY | The [Play menu](#play-menu) |
| SHOP, the Medal counter's `+` | The [Shop](#shop) |
| TANKS (`customize_button`) | The [Weapons panel](#weapons-panel) on its TANKS tab |
| WEAPONS | The Weapons panel |
| CRATES | The Shop, scrolled to its crates (`LobbyShopController:ShowCrates`) |
| PROFILE (`career_button`) | [Profile](#profile) |
| LEADERBOARDS | [Leaderboards](#leaderboards) |
| QUESTS (`tasks_button`) | [Quests](#quests) |
| REWARDS | [Time Rewards](#time-rewards) |
| EVENT (`event_button`) | The [event popup](#offers-and-popups); shown only while a Roblox experience event is coming or live |
| Level plate | [Level Rewards](#level-rewards) |
| Training Camp | A practice duel against the bot (`StartPractice { kind = "Bot" }`) |
| INVENTORY | Hidden: reward items open by themselves ([Inventory](#inventory)) |

### Unlocking as you play

A new player's lobby starts small and grows as they play (`Lobby/Hud/LobbyUnlockController`,
`LobbyPaceConfig.Unlocks`): a HUD button shows once the player has played its feature's number of matches (the
tutorial match counts, so the first lobby visit is at 1). The server publishes the count as the `MatchesPlayed`
player attribute (`PlayerStatsService`).

| Matches | Shows |
|---|---|
| Always | PLAY, SHOP, TANKS, the level plate, the Medal counter (SHOP and TANKS share PLAY's row, so hiding one would slide the other under PLAY) |
| 2 | WEAPONS, the Supply Drop |
| 3 | QUESTS, CRATES, REWARDS, the offer card |
| 4 | The party card, PROFILE, LEADERBOARDS |
| 5 | EVENT |

CRATES, EVENT and the offer card are shown by their own controllers (`LobbyHudController`, `EventController`,
`HudOfferController`), which also check the unlock. A feature that unlocks during a session shows at once (so the
lobby guide can point at it) and gets a NEW! moment in its turn: its buttons pop and a "NEW: WEAPONS!" toast names
it. What a join finds unlocked is just there.

### Lobby pace

Nothing in the lobby opens by itself unless `Lobby/LobbyPace` gives it a turn (`LobbyPaceConfig`), so a player never
closes one popup to find the next already opening:

- Nothing opens in the first 3 s after arriving (a join, or back from a match), nor within 2.5 s of the last popup or
  panel closing. The lobby must be clear: no lobby guide, no match, no panel, no `UiFocus` holder, no Streak Save.
- When several wait, one opens at a time, in order: the stage result, the level-up, item reveals, a NEW! unlock, then
  the offers (Streak Save, Event). Further item reveals follow the first at once, as one moment. A crate the player
  just claimed skips the wait and opens at once, over the panel it was claimed in.
- Offers never open by themselves for a player with fewer than 5 matches, and at most one opens per lobby visit.
- Each auto-opener asks `LobbyPace.Ready(kind)` while it waits and calls `LobbyPace.Shown(kind)` as it opens; a popup
  outside `LobbyPanels` and `UiFocus` marks itself with `LobbyPace.SetBusy`.

### HUD motion

- The HUD slides in from the screen edges after the loading screen and whenever the player returns from a match.
- As it slides in, the left menu (`Lobby/Hud/HudMenuMotion`) and the bottom row cascade in, top to bottom and left
  to right, each icon popping in with a little spin. PLAY keeps its swell, so only its text spins in.
- Hovering a menu button grows and tilts its icon. The bottom row only grows a little (SHOP's and TANKS' art,
  `HoverScale` 1.03, so they never push into PLAY), with no tilt. Pressing squashes the icon.
- Every 7 s a wiggle runs down the icons and along the bottom row.
- PLAY slowly swells. Hovering stops the swell and grows it to 1.1, pressing squashes it, and the swell resumes when
  the pointer leaves.
- Lobby HUD buttons have no hover or pressed image swaps.

### Level plate

`LevelRewardsController` repaints it on every `Xp` change.

- It sits on the bottom row, straight on the scene with no panel: a gold level star, your display name,
  "220 / 300 XP" and a striped green bar filled through the current level, ending at the next level's reward tagged
  "LV 22". Every level gives something, so it always shows what the next level pays.
- Once the loading screen hands off, the bar fills from empty and the star pops. XP gained later fills the bar
  smoothly; a level-up runs it to the end, pops and shakes the star, bumps the bar and the next reward, then fills
  the new level from empty.
- Every XP gain pops "+N XP" with the `XpUp` icon beside the bar, rising and fading (`Core/Ui/XpPop`).
- Tapping anywhere on it (the star, the bar, the next reward and its LV label) opens Level Rewards. Its button is an
  invisible cover that never scales: the level star and the next reward pop as the pointer reaches it and squash on a
  press. Scaling the plate or the cover on a press pulled the click area out from under a pointer on the reward.
- While a level reward waits to be claimed, the next-reward icon wiggles now and then and swells (`UiMotion.Excite`)
  and the `badge` counts them; with nothing to claim the plate rests.
- A running 2X XP or 2X Medals boost shows as an icon tile (`HUD_3/Container_Boosts/boosts`) with a "2X" tag and its
  countdown under it, both plain outlined text with no backing; the countdown turns red in its last minute. Tapping
  one explains it.

### Top bar

`TopbarController` adds TopbarPlus icons on the right of Roblox's top bar:

- DAILY (a bare gift icon, named by its hover caption like the gear; with a text label its notice was clipped to a
  green square) opens the Shop at today's daily reward (`LobbyShopController:ShowDaily`) and shows a notice dot
  while the reward is claimable (checked every second).
- SETTINGS (the gear) toggles the Settings panel.
- Both hide during a match, where the match HUD's own gear opens Settings (two gears read as a bug). A match server
  never shows DAILY. Both icons also step aside while a full-screen panel is open.

### Lobby tank and avatar

- `LobbyTankController` stands the equipped skin (or a skin being previewed) on `Lobby/PlayerTank`, idling with its
  cannon swaying; a newly equipped skin hops and spins in.
- `LobbyAvatarController` builds a local copy of your avatar from your outfit
  (`Players:CreateHumanoidModelFromDescription`, since the lobby spawns no character; each player sees only their
  own) and stands it on `Lobby/PlayerAvatar` beside your tank, facing the camera.
- The avatar idles with Roblox's stock R15 animations, waves once the loading screen opens, cheers when a new skin is
  equipped, and every 18 to 35 s waves, cheers, points, laughs or looks around. Lobby avatars share one gesture
  turn (`LobbyRig.ClaimGesture`): after any avatar gestures, nobody else starts one for 7 s, so they never move in sync.
- `LobbyPartyController` shows everyone else in your party on `Lobby/PartySlots`: their equipped tank drops onto the
  slot and raises its cannon (a slow, small sway), and their avatar (built the same way as yours) stands beside it,
  waves as it lands (members landing together wave 0.9 s apart), then mostly idles with a wave or a look around
  every 30 to 55 s, each on its own clock. Once the tank lands their
  nameplate pops open over their head: name, level star (real players only) and a crown on the leader. Members who leave are removed; nobody else's slot moves.

### Offer card

`Lobby/Hud/HudOfferController` drives the offer card under the party card (rules in
[MONETIZATION.md](MONETIZATION.md)):

- While the limited Starter Pack runs, the card shows it with its countdown, which flashes red and wiggles the card in
  the last two minutes (`HudOfferConfig.HurrySeconds`). Tapping it opens the Starter Pack panel.
- Afterwards it features another offer every `HudOfferConfig.RotateSeconds`: a crate (for an account that can't open
  crates, an unowned crate drop to buy outright), or Tank Club for non-members once the Club is live. A tap opens the
  shop on it, so a crate's odds always show before it can be bought.
- Tank Club is advertised only once `SubscriptionConfig.IsLive()` (its subscription id is set; it is empty today).
  Until then the offer card's Club offer, the shop's Club card, the level road's Club badges and banner, and the "+N
  WITH TANK CLUB" nudges stay hidden.
- A shine sweeps the card every `ShineSeconds`; its icon bobs and the card breathes.

### Queue zone signs

`Lobby/Play/QueueZoneController` builds billboards over the `TankZone` parts from `QueueState`.

## Play menu

PLAY opens the Play menu (`QueueController`, the authored `QueueGameModes`) on its BATTLE tab. A slider tab bar holds
BATTLE, SERVER, CAMPAIGN, DAILY and BOSSES (short labels, since every tab's text is cut to the size the longest one
fits, and the ink outline at 15% stays readable at that size); a green pill glides under the open tab, fitted to that
tab's position and width. What each mode is for is in [GAME_PLAN.md](GAME_PLAN.md#play-menu).

### BATTLE (the home page)

Opened the old way (PLAY HERE first, mode cards on a second tab with no play button), new players opened the menu and
never queued. BATTLE (`background/home_page`) holds everything needed to play, in two zones and one style: the mode
cards, then a footer with the action. (Tried and dropped along the way: one big featured card with arrows or a CHANGE
MODE tag, coloured link rows and tiles; mixing card art, flat tiles and a floating button read as clutter.)

- The mode grid (`home_page/mode_grid`) fills the top: the tall FREE FOR ALL on the left, then BEGINNER, 1V1, 2V2
  (`top_row`) over 3V3, 4V4, 5V5 (`bottom_row`). Tapping a card picks that mode (see [Mode cards](#mode-cards)); the
  picked one gets the 5 px ring, the check and its lighter art. Until the player picks one, BEGINNER is picked while
  they may still play it, else the default mode. The HUD's mode chip shows the picked mode.
- Each card's strip says who you play with, in as few words as possible (a longer explainer line was too much text):
  NEW PLAYERS, YOU VS 1, YOU + 1 VS 2 (+ 2 VS 3, + 3 VS 4), NO TEAMS, COMING SOON.
- The footer: the party bar on the left (`home_page/party_spot` marks where; it shows on no other page), WIN UP TO
  <Medal> n in the middle (the most one win pays before boosts, from `GameConfig.Payouts`: the longest match's payout,
  the win bonus and the performance cap), and the big green PLAY on the right, which queues the picked mode and
  breathes like the HUD's PLAY.
- The cards cascade in each time BATTLE opens.
- The lobby guide's READY? on PLAY becomes LET'S GO! on this PLAY once the menu opens (the right mode is already
  picked, so it is the second and last tap); `LobbyGuide` draws at 32, above the menu's 30, so its ring and hand show.

CHALLENGES (`ChallengesController`) shows a card per `ChallengeConfig` boss challenge, cloned from the authored
`challenge_card`: its name and difficulty on the banner, the matchup for your group (YOU VS MEGA TANK, YOUR PARTY (3)
VS MEGA TANK), its twist and reward chips, and FIGHT!. A party member's button reads LEADER STARTS and, tapped, shakes
and says only the leader can start a challenge.

### Mode cards

- Each card shows its matchup as tank renders: 1V1 two tanks facing off around a VS, 2V2 to 5V5 two staggered teams,
  Beginner a 2V2 with a NEW badge, Free For All four tanks around a BRAWL! burst. The right team's renders are
  mirrored with a negative `ImageRectSize`.
- Its dark strip says who plays, from `RoundConfig` (BEGINNER says LV 10 AND UNDER once the player is past it). A mode marked
  `comingSoon` (5V5 for now) says COMING SOON, shows its lock and shakes when tapped. A mode the party has too many
  players for (`fits` in `QueueState`) is locked and says PARTY TOO BIG.
- In a party only the leader picks: a member tapping a card sees it shake and hears that only the leader can pick.
- `party_bar` shows the party like the HUD card (`PartyController`): headshots with the leader's crown, then `+` slots
  that open the invite panel for a leader or solo player.
- Training Camp, the Campaign and Daily Challenges are solo: in a party their buttons say so ("... is solo - leave your
  party to play") and the server refuses them too.
- Party notices: members hear when their leader starts a search (BOB started a 2v2 search) or stops it, and everyone
  left hears when someone leaves the party or the game, who leads now, or that the party broke up; the leaver hears
  "You left the party".
- While anyone is queued for a mode, its card shows a `queue_badge` in the top-right corner: a pulsing green dot and
  the number searching (`QueueState.sizes`).
- Tapping a card picks that mode; PLAY queues it. While searching, the card being searched for keeps the ring and check.
- Hovering a card (and the card you are queued in) swaps in its lighter `HoverImage` and grows it to 1.06, with a
  hover sound; on mobile a tap is the hover. Pressing squashes it to 0.96 and it bounces back as you queue.
- A locked card (Beginner above its level) is faded with a lock and shakes with the error sound.

### Searching

- The searching bar (`QueueSearching`) pops in under the HUD's Medal counter when you queue and shrinks out when you
  leave. One dark pill: on the left the mode's full name (BEGINNER 2V2, FREE FOR ALL) over the status line (FINDING
  PLAYERS..., PLAYERS JOINING..., WAITING FOR AN ARENA..., MATCH FOUND, which pops); in the middle one round seat per
  player in the match, blue with a tank in it once taken (popping as it fills), dark while open; on the right the
  timer and X.
- Its WIN STREAK stat shows the `Streak` fire icon. B on a gamepad leaves the search.

### SERVER, CAMPAIGN and DAILY

- SERVER (`PlayHereController`'s PLAY HERE page) lists the games made in this lobby and everyone in it, with a game's own lobby
  (seats, LEAVE, BOTS, START) once you join one. A challenge or game invite arrives as the `LobbyChallenge` popup at
  the top of the screen: FIGHT! (JOIN! for a game) or NO THANKS, with a bar running down its 20 s. A game invite
  also opens the Play menu on PLAY HERE behind it (unless you are in a match), so the game it means is there to see.
- Row text (game names, player counts, player names, statuses) grows to 72% of its box on one line, so rows match; a
  line too long for its box shrinks just enough to fit instead of ending in "..." (`fitRowText`).
- A quiet lobby never shows an empty list: while fewer than two player-made games are open, the server
  (`RoomService`, `MatchmakingConfig.Rooms.BotRooms`) keeps two games hosted by bots in it, one with 1 bot seated and
  one with 2-3, in FFA or 2v2, each with its own countdown and the bots' names and outfits (drawn in the avatar's
  `AvatarView`), listed below the games players made. They are real games whose bot stays the host, so a player who
  joins is a guest (no START or BOTS) and it starts by itself 10 s later with those bots, and bots in any empty seat;
  leaving puts it back as it was. Left alone, one closes when its countdown ends, as if it had started, and a new one
  opens a few seconds later.
- CAMPAIGN (`CampaignController`) shows the chapter's stage map, covered by COMING SOON! while
  `StageConfig.CampaignOpen` is false.
- DAILY shows the day's three challenge cards (PLAY, or REPLAY once cleared) and the chest track; its tab's dot counts
  today's challenges left.
- After a stage, the stars popup (`StageResult`) shows once the player is back in the lobby, first in the
  [lobby pace](#lobby-pace).

### Waiting room

On a match server, `MatchWaitingController` shows the authored `MatchWaiting` screen while the players sent there
arrive.

- It shows the mode and every seat's card in two columns around VS, players and bots alike. Each card is faded with
  JOINING... until its player arrives, then reads READY with a pop; your own card is gold.
- STARTING IN n counts down to the latest start, then GET READY! for the last beat.
- It hides as the round starts behind the match doors, and covers the screen again with BACK TO THE LOBBY... while
  everyone is sent back.
- The server sends `MatchWaiting` on every change and every 2 s while waiting.

## Lobby panels

### Shop

`LobbyShopController` fills `LobbyShop/Shop`, a wide window (aspect 1.75) on the panel art, 9-sliced with a slim
header; the controller sets `SliceScale` from the `HeaderFraction` and `HeaderPixels` attributes whenever it resizes.

- One continuous list holds every section in `LayoutOrder`. Each of the seven tabs (CRATES, WEAPONS, EXPLOSIONS,
  SKINS, DAILY, OFFERS, MEDALS) scrolls the list to its header (0.35 s) and pulses it; the lit tab follows the scroll
  position, and the rest dim.
- An account that can open crates (`PaidRandomAllowed`) sees CRATES and not WEAPONS, EXPLOSIONS or SKINS. An account
  that can't sees the reverse: those three sections list every crate drop to buy outright
  ([MONETIZATION.md](MONETIZATION.md#policy-compliance-randomness)).
- The list fills horizontally and wraps: crate rows sit two to a line, skins three to a line, and headers and
  full-width sections take a line each. Code sizes the canvas from the `UIListLayout` content, because automatic
  canvas sizing ignores sections sized by width.
- The header's Medal counter is a copy of the HUD's: it rolls to the new balance and pops on a gain, and its `+`
  scrolls to the Medals.
- The shop opens on Daily when today's reward is ready, otherwise where it was left. CRATES opens it on the crates.

| Section | Shows | Button |
|---|---|---|
| Crates | One row per crate, free then premium: the crate, its drop cards with odds and up to three pack buttons | Medals: opens the crate (`OpenCrate`); Robux: `PromptProduct { kind = "crate" }` |
| Weapons, Explosions, Skins (crate-free accounts only) | Every drop of the crates: the War weapons, the explosions (icon, or their first two glyphs), the skins three to a row with the skin's tank | OWNED; the Robux prompt for an item with a Robux product; otherwise a Medal price (`BuyWithMedals`) |
| Daily | The 7-day streak; day 7 is the big card | CLAIM on today's card, a countdown when not ready, CLAIMED before it |
| Offers | VIP (tapping it opens the VIP panel first); the Starter Pack while its offer runs; then Tank Club in its place | The price beside its currency icon, OWNED, or JOIN / MEMBER centred in the button (no icon) |
| Medals | The five Medal bundles, the amount in the bottom-left corner | The Robux prompt |

Crate rows:

- Pack buttons follow the crate's packs in `CrateConfig` order: green for Medals, red for Robux. A bulk pack shows its
  count ("x10"), with its saving in gold before it ("-9% x10") when that is at least 5% against the 1-crate price in
  the same currency; a single pack shows no count.
- Drop cards follow `CrateConfig` order with the rolled odds. Each card takes the rarity colour matching its chance
  (10% and up Common, 5% Uncommon, 2% Rare, 0.5% Epic, 0.2% Legendary, below that Mythic), with the odds in white.
- The drop strip does not scroll. A crate with more drops than card slots (the Weapons Crate) shows its most common
  drops first and, while the shop is open, swaps one random slot to an unshown drop every 2.2 s with a pop.
- A drop the player owns keeps its rarity card, darkened, with its picture faded under a green check and OWNED in
  place of the odds, since a duplicate pays Medals (or weapon XP).
- Each cosmetic crate row's dupe meter reads DUPES n/goal; when full, its button opens the Dupe pick
  ([ECONOMY.md](ECONOMY.md#crates)). The pick never offers a jackpot drop, which only ever rolls.
- Each row's ODDS button opens the odds popup on that crate (`OddsPanelController:ShowCrate`).

The odds popup (`Shop/OddsPanelController`, `LobbyOdds/Odds`) lists every outcome of a random reward with its chance
per roll, worked out the way the server rolls it (`Shared/Util/Data/RandomOdds`):

- Opened by a shop crate's ODDS, a held item's ODDS in the Inventory (`ShowItem`, shown only for an openable item
  with more than one outcome) and the Starter Pack's ODDS on its Skin Ticket (hidden where the ticket pays one fixed
  skin). A Skin Ticket's pool is the skins not yet owned.
- The VIP panel's two ODDS buttons page through a road's crates (`ShowItems`, with ◀ ▶ arrows and "1 / 6" by the
  title): on the VIP card every item the VIP road gives (`RandomOdds.VipRoadItems`), on the Tank Club card those plus
  the free road's (`LevelRoadItems`), since the Club doubles every level reward. Both are reached through Robux, so
  their odds show before buying. The arrows hide when one crate or item shows.
- The footer states the chance that an owned prize's Medals pay a 2x XP boost instead (`CrateConfig.DuplicateXpBoost`).
- The header reads "<NAME> · n PRIZES". Each prize is a clone of the authored `odds_card` in the `cards` grid: its
  picture, name, odds, and the rarity name in that rarity's `TextStyle`. The card takes the item's own rarity colour
  (`Shared/Util/Data/ItemRarity`, the same colour the reward reveal uses); Medals, XP and keys take the colour of
  their chance, as on the shop's drop cards.
- An owned prize is darkened, its picture faded, under a green check: it still rolls and pays Medals or weapon XP.
- It opens with the popup shade and takes `UiFocus`; the shade or the close button closes it.

Text and art:

- Tab labels share one box and cap at 34 px, so every tab reads the same size. Button labels cap at 24 px, prices at
  40 px.
- Cards, crate rows, tabs and buy buttons use greyscale art tinted by `ImageColor3` ([ICONS.md](ICONS.md)); a tab's
  authored colour is its lit colour.

Motion (`Shop/Views/ShopMotion`):

- Opening cascades the sections and tabs in, then each crate's drop cards deal in left to right, row after row.
- The tab that lights up pops a little. A claimable day's CLAIM label swells gently.
- While the shop is open, the card and crate glows turn slowly and the crate icons sway.
- Hovering a card lifts it; pressing squashes it. Claiming a daily reward pops its card.

### Weapons panel

`WeaponsPanelController` is the garage: one full-screen panel with TANKS, WEAPONS, EXPLOSIONS and EMOTES tabs, laid
out around the weapon range so the middle of the screen stays clear.

#### Layout

- Top left, an info column in the garage's style with no box (a soft dark fade from the left edge): the item's
  render on a glow in its rarity colour, the rarity name as gradient text, the name in big type, then the details.
- Top right, the close X and the Medal count.
- Along the bottom, the dock: the tabs and the count on its top edge, and a horizontal strip of cards tinted by
  rarity. ◀ ▶ at its ends step the selection and wrap, and the strip glides the selected card into view.
- Unlocked weapons list first.

#### Weapon range

Rules: [WEAPONS.md](WEAPONS.md#weapon-preview-range).

- Selecting a weapon starts the lobby weapon range (`Lobby/World/WeaponRangeController`): your tank fires the weapon
  at a dummy on a loop, with the real effects and sounds. The first shot plays at once, then the tanks rest
  `WeaponRangeConfig.RestSeconds` between shots.
- The camera never travels between the lobby and the range on screen. The backdrop appears at once with the
  window's doors shut, the camera cuts to the range, and a beat later the doors slide apart (`Transition_Open`).
  Leaving cuts straight back to the lobby view while the backdrop fades.
- The range plays inside its own framed window (LIVE PREVIEW) in front of a meadow backdrop. The rest of the screen
  is an armoury blueprint backdrop (a deep blue grid, a glow, viewfinder brackets around the window), so it reads as
  a separate preview. The window and backdrop fade in (`UiMotion.Reveal`) with the LIVE PREVIEW tag popping, and fade
  out when the range stops.
- EXPLOSIONS sets the selected style's death effect off over the dummy on a loop: only the effect (its authored
  `ExplosionFx`, glyphs and sound), with no shot, blast, boom or scrap before it (`WeaponRangeController:ShowExplosion`,
  `FxBlasts.StyleBurst`); locked styles preview too. The style's effect is fetched first (up to `PreloadSeconds`).
- EMOTES pops the emote over your tank on a loop with its sound, at a little over half its match size, with the
  camera framed to fit (`ShowEmote`, through `StickerController:Preview`). Emotes have their own names and
  descriptions (`StickerConfig.List` `name`, `blurb`).
- The info column's spinning showcase (a model, a blast's glyphs or a sticker) shows only when there is no
  `Lobby/WeaponRange`, and stays empty for a weapon with a render.
- Closing the panel, or a match starting, returns the camera to the lobby view.
- The range's camera faces a different way from the lobby's, so while it shows the sun is turned about the vertical by
  the same angle (`RangeSun`, through `Lighting.ClockTime` and `GeographicLatitude`): tanks are lit from the same side
  and height as the lobby tank. The lobby's lighting comes back when the range closes.

#### TANKS tab

- Lists every skin (tanks differ only by skin), with its render on the card and in the header.
- The LIVE PREVIEW window and its backdrop step aside, and your tank stands alone on the range in the selected skin,
  big in the open middle of the screen and turned three-quarters on (`WeaponRangeController:ShowTank`, dummy hidden,
  `WeaponRangeConfig.Showcase`). It stands on a garage turntable (`GaragePad`, `Showcase.Pad`): a metal disc with a
  bolted rim and a soft blue glow that rises out of the strip as the tab opens, turns with the tank and sinks away for
  shots; the grass tufts under it hide while it shows.
- The camera is fitted to each skin's own parts (its widest reach from the middle and its full height) and glides to
  the new fit when another skin lands.
- Dragging across the open area turns the tank to inspect it from any side; it eases back to its showcase angle a
  moment after the drag ends. On a gamepad the right stick turns it.
- Switching to or from TANKS glides the camera between the tank and the shot while the window fades, and the tank
  turns smoothly between side-on and its showcase angle.
- Picking another skin swaps it on the ground: the old tank turns side-on and drives off right along the dirt strip,
  and the new one drives in from the left, brakes in the middle and turns to face the camera, tracks turning and hull
  leaning with the speed.
- The big button reads EQUIP for an owned skin; a locked skin follows the rules under
  [Locked items](#locked-items). A paid skin is bought with `PromptProduct { kind = "skin", id }`, priced by
  `ShopText.RobuxPrice`.

#### Upgrades

Rules: [WEAPONS.md](WEAPONS.md#upgrades).

- Upgrading happens in place, with no separate screen. For an unlocked weapon the info column shows the blurb, then
  damage, radius and ammo rows, each with the next level's gain in green and a lighter bar.
- Under them, the level panel: four steps LV 1 to LV 4 (green once reached, blue for the next, gold READY! once it
  can be bought, dark slate with a lock after), with short links lit green between reached levels, and the XP row (a
  blue bar) with the Robux SKIP.
- Once the weapon has the XP, a wide green UPGRADE TO LV n button replaces the XP row (UPGRADING... and greyed while
  the server answers). At level 4 the row reads MAX LEVEL.
- A successful upgrade pops the new level step and the card. Cards read READY! once their next level can be bought.
- The stars beside an owned weapon's name are its Mastery button: clicking them opens Mastery
  ([Mastery and Collection](#mastery-and-collection)), and the bar under them fills toward the next star (its tasks
  averaged), reading the percent, or MAX once all three are earned. The stars swell smoothly on hover, squash on
  press, and give one soft pop whenever a different weapon is shown. Collection lives in the Profile only. Three stars also show on each card.

#### Locked items

EMOTES shows every sticker with its tier (COMMON, RARE, EPIC, LEGENDARY) in its tier colour; ones not owned are dimmed
with "FIND IT IN REWARD CRATES"
(stickers that aren't `free` come from the universal crates). The match sticker panel lists only owned stickers and
rebuilds when a new one is won.

A locked weapon, skin or explosion (and any emote) shows a dark status pill in place of the level panel, and its
buttons depend on whether the account can open crates (`WeaponsPanelEntries`):

| Item | Account that can open crates | Account that can't |
|---|---|---|
| Unlocks by level | UNLOCK AT LV n (opens Level Rewards); the pill reads REACH LEVEL n | UNLOCK AT LV n, plus BUY IT NOW for Medals on the dock's second button when it has a Medal price |
| Comes from a crate | The dock's `crate_button` offers that crate (otherwise GET, which opens the shop on it); the pill reads WIN IT FROM <KIND> CRATES | BUY n Medals, plus BUY WITH ROBUX second when it has a Robux product |
| Sold only for Robux | | BUY n (Robux) |

- An owned item's big button reads EQUIP; the pill reads EQUIPPED or OWNED.
- The big green button (bottom right) shows only when pressing it does something.

#### Cards and motion

- Hovering a card lightens it and shows its outline faintly (the selected card's outline is solid) instead of growing
  it, since the strip clips; a press squashes it a little.
- A tap counts only if the finger barely moved, so dragging the strip scrolls instead of selecting. Clicking the
  selected card again runs its button.
- The big button and the upgrade button grow on hover and squash on press like every other button, and drop back to
  full size when they hide. The big button's label pulses while it can be pressed. The level steps are images, so
  they never react to the pointer.
- Opening slides the info column, dock and button in from their edges and the cards cascade. A picked card pops and
  the name in the header bounces.

### Mastery and Collection

- Mastery, Collection and Dupe Pick open over a grey shade that fades in behind them. It blocks clicks on the panel
  underneath (the Weapons panel), and tapping it closes the popup.
- MASTERY (`MasteryController`) shows the selected weapon's three stars in order. Each star row has its two tasks
  with progress bars ("have/goal", or COMPLETED once done) and its rewards. CLAIM shows once both tasks are done and
  the weapon has the star's level; a claimed star reads CLAIMED. A star above the weapon's level greys out under a
  lock with LEVEL UP, which opens the weapon and points at its XP. Rules: [WEAPONS.md](WEAPONS.md#mastery-stars).
- COLLECTION (`CollectionController`, opened from the Profile header) shows the collection level, the points bar,
  where the points come from (each category with GO), and a scrolling road of levels, each with its reward and CLAIM.
  Claimed levels fade back behind a CLAIMED pill, the level ready to claim glows green, and later ones show their
  points in a grey pill.
  A "+N COLLECTION" toast follows every gain; once a level's reward is ready it carries a CLAIM button that opens it.
- DUPE PICK (`Shop/DupePickController`) opens from a full dupe meter: pick any item from that crate you don't own.

### Level Rewards

`LevelRewardsController` (with `Lobby/Progress/LevelTrack`) opens from the HUD level plate and the Profile's
rewards button. The road is laid out like Clash Royale's Pass Royale.

- The title band holds the level star and the XP bar through the current level ("220 / 300 XP") beside the X.
- The road scrolls sideways with five levels in view. A dark track runs through the middle, filled orange to the
  player's node plus the share of the next level earned, animated on open.
- Each level is a column: the gold VIP reward on top (dimmed for players without VIP), the node on the track (gold
  once reached, grey ahead; the player's own pulses), and the free reward below.
- On the left, the VIP (gold, crown) and FREE (blue, star) headers line up with the two rows.
- Every `SubscriptionConfig.RoadEvery`-th level's free card carries a purple Tank Club badge naming the crate that
  level opens for members (+SKIN CRATE, +BLAST CRATE or +WAR CRATE), or the name of its fixed prize where paid random
  items are not allowed (`FixedPrize`). A non-member's tap on it opens the VIP panel; it hides on a member's claimed level.
- The road scrolls with the wheel, the bar, a finger, or a mouse drag, like every list (see below).
- The road opens scrolled to the oldest reward still to claim on either row, else the next level. A gamepad's bumpers
  scroll it four levels. On a card waiting to be claimed the reward icon wiggles now and then and swells gently
  (`UiMotion.Excite`), besides the card's pulsing glow; the whole card is the claim button, with an outlined CLAIM!
  in place of the name that swells (like the Supply Drop). The free card up next swells its icon too.
- Opening the panel deals the cards in: each grows from about half size with a bounce, one after another, and columns
  scrolled into view during the opening scroll pop in as they arrive.
- A tap on a waiting card pops it and sweeps its `shine` (`RewardFly.Claimed`, Medals fly out of it), while its prize
  spins once and swells out. When the claim lands the card pops, darkens and its check stamps down big with a bounce.
  A claim that never lands gets its excitement back.
- The bottom bar holds the Tank Club banner (a tap opens the VIP panel), CLAIM ALL (or a hint when nothing waits)
  and, for players without VIP, the gold UNLOCK VIP button with "N REWARDS WAITING". It opens the VIP panel, as does
  tapping a locked gold card.
- Opening it slides the panel up while the title pops and the headers, progress, CLAIM ALL, UNLOCK VIP and the Tank
  Club banner pop in one after another.
- CLAIM ALL fades in over the hint while anything waits, wiggling with the waiting cards while its label swells. A tap
  pops it hard and sweeps its `shine` (`RewardFly.Claimed`, which also flies any Medals paid out of it), and it fades
  back to the hint once everything is claimed.
- A claim sends `ClaimLevelReward` or `ClaimVipReward`; CLAIM ALL sends `ClaimAllLevelRewards` and
  `ClaimAllVipRewards`.
- A non-member's free claim floats a purple "+N WITH TANK CLUB" tag out of the card (`RewardFly.ClubNudge`); so does
  the daily reward.
- Rewards wait on the road until claimed, and the level plate's `badge` breathes while any are. When the
  [lobby pace](#lobby-pace) gives it a turn, `LevelRoadPromptController` plays a level-up (a "LEVEL N!" reveal of the
  weapons, skins, effects and fuel it unlocked, or just the chime), and rewards waiting on the road get a "N LEVEL
  REWARDS WAITING!" toast with CLAIM. The road itself never opens by itself.
- Rules: [PROGRESSION.md](PROGRESSION.md) and [MONETIZATION.md](MONETIZATION.md#vip-track).

### Profile

`PlayerStatsController` shows `PlayerStats` from `PlayerStatsService`, which pushes a fresh snapshot half a second
after any saved stat, XP, streak, weapon use or equipped skin changes (so the page is current the moment it opens after
a match), and sends `RequestPlayerStats` on open as a fallback: `name`,
`userId`, `level`, `stats` { wins, losses, winRate, matches, damage, kills, winStreak, bestWinStreak }, `playtime` in
seconds, and `topWeapons` (top 5 by `WeaponUses`).

- The header card: headshot, name, level, an XP bar through the current level ("220 / 300 XP", from the `Xp`
  mirror) and TIME PLAYED. LEVEL REWARDS opens Level Rewards, and COLLECTION opens Collection; a dark pill on it reads the collection level
  (LV 3) and its badge counts the levels waiting to be claimed.
- Two rows of stat tiles: WINS, WIN RATE, BEST STREAK, MATCHES; KILLS, K/D, ACCURACY, DAMAGE.
- MOST USED WEAPONS: one row per weapon, most used first, with a gold, silver or bronze badge (then a number), the
  weapon's icon beside its name, a
  usage bar relative to the most used weapon and "N SHOTS". Unused rows hide.
- On open the tiles and rows pop in one by one, the numbers count up from 0 and the bars fill.

### Quests

`QuestController` shows both boards; rules in [PROGRESSION.md](PROGRESSION.md#quests).

- Tall dark cards, three across, scrolling for the eight Beginner quests. Cards and gaps are sized in pixels from the
  list's window, each card 0.86 of its height, so the next row peeks out to show the list scrolls. Each shows its kind's icon (Play, Win,
  Damage, Kill, Shot, DistinctWeapons, Earn; `QuestService` sends `kind`), title, progress ("1/3") and reward.
- A crate reward (`rewards.item`) shows the crate's art and name in place of the Medal icon and "+N"; an account
  that may not get random items sees the Medals it is paid instead (`QuestConfig.NoRandomMedals`).
- In progress: GO (closes the panel and opens the Play menu) and, on the Daily board only, a price tagged NEW QUEST
  that swaps that quest for one not on today's board (`QuestService:RefreshDaily`). Finished: one pulsing CLAIM.
  No quest is ever sold finished.
- Claiming pops the card and throws coins up to the Medal counter (with the `Collect` and `CoinPickup` sounds), then
  the card leaves the list; claimed quests are not shown.
- CLAIM ALL, beside the Medal counter, claims every finished quest on both boards at once (`ClaimAllQuests`,
  `QuestService:ClaimAll`; a Beginner chain is walked as each claim unlocks the next). The server side is in; the
  button still has to be authored in Studio and bound in `QuestController`.
- On the Daily board, under the cards, the NEW DAILY QUESTS bar (price, confirm on a second press) buys a fresh set,
  which cascades in; finished quests are claimed first. The Beginner board has no bar.
- Tabs: DAILY and BEGINNER switch boards (BEGINNER reads claimed/total). Daily Challenges live only on the Play menu.
  They behave like the Settings tabs. Once every beginner quest is claimed, the tabs hide and the list takes their
  room.

### Supply Drop card

`SupplyDropController` binds `LobbyHud` `supply_drop` (right column, between the Starter Pack and PLAY; no backdrop).
The set's three prizes are a fanned deck: the front card `hero` is a filled prize waiting to be claimed, else the one
being filled, and its gold `fill` rises with the bar; `back_1` and `back_2` hold the other two in set order, tilted
behind it. A claimed prize is faded with a `done` tick; a prize not yet reachable (or locked by the recharge) is dimmed
with a `lock`; a claimable one glows. Whichever card holds the set's last prize gets the gold outline and the gold
BEST! `tag`. Under the deck, `progress` shows the medal and "12 / 20" toward the prize being filled (the recharge clock while
recharging, ALL FILLED once the set is full) and three pips, one lit per prize filled; there is no backdrop. When the
front card is filled, the whole card becomes the CLAIM button (`open_button`: no pill, a transparent hit area over the
front card with a swelling outlined CLAIM! near its bottom) and its prize wiggles and swells (`UiMotion.Excite`), or
SKIP 9 (`skip_button`) shows while the recharge locks it;
there is no button while it fills. Back in the lobby after a match on another server, the drop first shows where it stood (the server sets
`SupplyFromEarned`/`SupplyFromPoints` on load from the saved `ShownEarned`/`ShownPoints`), then after the HUD slides
in the match's Medals burst from the middle of the screen into the front card (the Medal counter's own coins and
roll-up come from the HUD, see the HUD's Medal counter), and the drop fills up to now. A new set deals in card by card; the recharge starts with the clock pill popping
and the front card shaking, and ends with every card bouncing free. While recharging, a blue `recharge` pill on the front card counts down, filled prizes dim with a lock, and the
next set keeps filling. Motion: Medals gained after a match make the gold fill rise and the count tick up (the medal
pops); a newly filled prize pops its pip, bounces the front card and pops CLAIM!, which then breathes until pressed;
glows behind claimable cards slowly spin. Toasts: a prize filled, and the recharge ending with prizes waiting. Rules
in [ECONOMY.md](ECONOMY.md#supply-drop-supplydropconfig).

### Time Rewards

`GiftsController` shows twelve gift cards, one per `RewardsConfig.Playtime` entry, in a scrolling grid of four across; rules in
[ECONOMY.md](ECONOMY.md#playtime-gifts-rewardsconfigplaytime).

- Each card shows its wait ("15 MIN", "1H 30M", "3 HR") and the reward's icon and its name in the gift's tier gradient
  (with a "2X" badge on boosts).
- Every gift the session has reached lights up with a pulsing green CLAIM, and its reward icon wiggles now and then
  and swells gently (`UiMotion.Excite`). Pressing a gift (the pill or the whole card) claims that gift and every
  earlier one still waiting, never a different gift than the one pressed (`ClaimPlaytimeReward { upTo }`;
  `PlaytimeRewardService:ClaimReward` pays them in order), and each of those cards flies its prize off.
- Every card ends in one pill: green CLAIM, or grey with the countdown to the gift being earned, LOCKED or CLAIMED.
  A claimed card turns grey, fades its icon and greys its name. A locked card sinks toward dark slate, its icon and
  name dim and a padlock shows. The panel opens scrolled to the row of the gift being earned.
- The header reads NEXT GIFT IN mm:ss, GIFT READY!, N GIFTS READY! or ALL GIFTS CLAIMED!.
- Claiming pops the card. Updates arrive as `PlaytimeRewardUpdate`.

### Settings

`SettingsController` reads `SettingsConfig`, the `PlayerData.Settings` mirror and `PlayerData.Xp`. It opens from the
top bar's gear (and mid-match from the HUD's gear).

| Tab | Rows | Sends |
|---|---|---|
| AUDIO | Master, Music, SFX and Emoji volume sliders; drag or tap the bar | `SetSettingValue { key, value }` |
| GAME | On/off switches, including Stickers (hides other players' stickers and their sounds); tap the switch or the row | `ToggleSetting { setting, value }` |
| ACCOUNT | Your profile (headshot, names, level and XP bar), then stats from `PlayerStats` (matches, win rate, kills, K/D, total and average damage, accuracy, best streak, favourite weapon and tank), re-requested on every open, then your User ID; read only | none |

- Five rows fit without scrolling. Names sit at 40% of the row height, so every name renders at the same size.
- RESET (bottom right, red) resets the open tab to its defaults; it hides on ACCOUNT.
- Bars glide to their value (a drag follows the pointer exactly), switches flip with a pop, and toggle rows react to
  hover and press.
- The open tab swaps to its gold `ActiveImage` and the others shrink slightly; the open tab's rows pop in one after
  another.

### Leaderboards

`LeaderboardController` has four tabs: Streak, Wins, Kills and Medals.

- Streak comes from `WinStreakBoard` (`RequestWinStreaks {}`); the others from `LeaderboardSnapshot`
  (`RequestLeaderboard { category }`): `category`, `rows` { rank, userId, name, value } and `me` { value, rank? }.
- `LeaderboardService` builds them all-time across servers: the top `GameConfig.Leaderboards.TopCount`, refreshed at
  most every `RefreshSeconds`.
- Your own row is pinned under the list while you are outside the listed top; the list then stops above it (the
  scroll frame's `ShortSize` attribute) and otherwise runs to the panel's bottom. An empty board shows a message.
- The list scrolls: its canvas follows the row layout's content height (`AutomaticCanvasSize` never grew for rows sized
  by an aspect ratio, so it could not scroll). Names share one size cap (34 px) so long and short names match.
- The Streak tab and its rows show the `Streak` fire icon.

### Inventory

The HUD's INVENTORY button is hidden (`Visible` off in the place), because reward items open by themselves
(`Lobby/Rewards/AutoOpenController`, rules in [ECONOMY.md](ECONOMY.md#items-crateconfigitems)). `LobbyHudController`
still binds it, and `InventoryController` still binds `LobbyInventory`:

- Owned reward items only, in a five-across grid of tinted cards: icon, an "x2" count badge and the name. Skins and
  blasts live in the Weapons panel's TANKS and EXPLOSIONS tabs.
- The header's chips show keys ("3 KEYS") and, while a Medal boost runs, "2X MEDALS mm:ss".
- Tapping a card selects it; the others dim, and the first item starts selected. The details bar shows the selected
  item's icon, name, count and blurb, and one big action button named for what it does: OPEN (crates), PICK (Pick
  Any Card), SPIN (Medal Ball Gacha), USE (Skin Ticket), or a greyed COMING SOON. An openable item that rolls more
  than one outcome also shows ODDS ([odds popup](#shop)).
- The action button's label breathes while it can be pressed. Cards are rebuilt only when what they show changes.

### Party

`PartyController` drives the lobby party card and the `LobbyParty` screens; it sends `RequestPartyState {}` on start.
Rules for queueing as a party are in [GAME_PLAN.md](GAME_PLAN.md#servers-and-the-queue).

| Element | Shows | Sends |
|---|---|---|
| Party card (HUD, hidden in a match) | One round headshot per member, leader first with a crown (just you when solo), then `+` buttons up to `PartyConfig.VisibleSlots` for a leader or solo player; members/max, or QUEUED. A red LEAVE in the header while in a party (asks to confirm) | Tapping the card anywhere (`open_button`) opens the party panel, so a member can reach it too |
| Card buttons | INVITE (solo) or MANAGE (in a party) open the party panel; a `+` opens it on SERVER when anyone else is here, otherwise on FRIENDS | none |
| Party panel (left) | YOUR PARTY with members/max, one seat per `PartyConfig.MaxSize`: headshot, name, LEADER, MEMBER or SIMULATED, and for the leader LEAD and KICK on everyone else. An empty seat (INVITE PLAYER) jumps to the list. INVITE FRIENDS opens Roblox's friend invite, carrying `{ partyInviter = userId }` as launch data so the friend lands in this party; LEAVE (in a party) asks to confirm | `PartyManage { action = "promote" \| "kick" \| "cancel", userId }` |
| Party panel (right) | SERVER (n) lists everyone here not in your party, plus simulated players; FRIENDS (n) lists online friends not in this server (`GetFriendsOnline`, cached 30 s, friends already in this game first). Each card: headshot with a level star (bronze 1, silver 10, gold 25, blue 50, purple 75, red 100; hidden when unknown), name, @username, IN MATCH or PLAYING, INVITE or CANCEL | `PartyInvite { userId }` |
| Invite popup | "<NAME> INVITED YOU TO THEIR PARTY" with a timer, ACCEPT and DECLINE; one invite at a time, hidden in a match and when it expires | `PartyRespond { leaderId, accept }` |
| Leave confirm | LEAVE YOUR PARTY? with LEAVE and STAY | `PartyLeave {}` |

- The party panel is 9-sliced so its header stays a slim band; the controller sets `SliceScale` from `HeaderFraction`
  and `HeaderPixels` whenever it resizes.
- Every outcome is a toast: an invite sent, accepted, declined, cancelled or expired, a member removed or promoted,
  and every refusal (too fast, full party, already invited, not the leader, a member trying to queue or practice, a
  party too big for the mode, a match already running; `MatchmakingService:WhyNotQueue`, `WhyNotPractice`).
- Players in a match cannot be invited. A friend who joins from a game invite is put straight into the inviter's
  party when there is room (`PartyService` reads `GetJoinData().LaunchData`).
- A player who declines an invite or lets it run out can't be invited again by the same leader for
  `PartyConfig.DeclineCooldownSeconds` (the leader is told how long is left). The Game settings Party Invites (off:
  nobody can invite you) and Friends-Only Invites (only Roblox friends can) are checked by the server, and the
  leader is told why the invite didn't go out.
- A member who drops out of the game and rejoins within `PartyConfig.RejoinGraceSeconds` is put back in their party
  (as a member; the lead has passed on), and the party hears "<NAME> is back". Everyone in the party hears who
  joined.

### Reward reveal

`RewardRevealController` plays the authored `LobbyReveal` screen for every crate or item opened (auto-open, shop
crates, the starter rolls) and for a level-up's unlocks (`ShowLevelUp`: titled LEVEL 22!, the cards straight away with
no crate to tap; weapons, skins, effects and fuel reveal at Epic or better). The server rolls everything; the screen
only animates the result.

- A second result waits until the first is claimed. The world blurs, the HUD slides away (`UiFocus`) and the open
  lobby panel is tucked away (`LobbyPanels.SetHidden`) until the last reveal is claimed.
- An item with a rarity of its own (a weapon's rarity, a skin's, effect's or sticker's tier, duplicates included)
  shows it: its card is that rarity's colour (`WeaponConfig.Rarities`, a shade darker), glows in it, carries the
  rarity name in that rarity's `TextStyle`, and the banner names the rarest one (UNCOMMON! to MYTHIC!). Common to
  Mythic play the four effect tiers (Uncommon as Common, Mythic as Legendary).
- Anything else (Medals, XP, keys) gets a tier from its share of the roll it came from: Common, then Rare at 30% or
  less, Epic at 12%, Legendary at 5%; a duplicate plays one tier lower. The tier sets the sparkles, flash, shake,
  banner and sound, and its colour (`Tier_<name>` attributes) where the reward has no rarity.
- On the reels every tile is a rounded card in its item's rarity colour (the ODDS panel's card look), so a good pull
  is visible coming while it spins; a landing reel flashes its winner's colour.
- Each crate opens on its own colour: a `Crate_<id>` attribute on `Reveal` tints the glow and rays behind it (War
  red, Weapons blue, Skin purple, Blast orange, the reward crates in their tier colour...), and each tap shifts it
  toward the colour of the rarest item inside, which fills the backdrop when it bursts.

Crates:

- The crate drops in with a bounce and bobs. The player taps it three times: it squashes, wobbles and its glow shifts
  toward the reward's tier colour, each tap higher in pitch. It opens by itself after 6 s.
- Then it rattles and bursts: the screen flashes white, the cut happens under the flash, and two shockwave rings and
  sparkles spread as it fades.
- A single prize gets the hero reveal: the title swaps to YOU GOT!, the icon spins in big with its tier glow, a
  shockwave and sparkles, then a counting amount and its name fade in and it floats. The tier banner names its
  rarity.
- Several prizes fly out of the centre one by one to a grid of cards that count their amount up with coin ticks,
  sweep a shine, show a tier tag, then float with their glow pulsing. Tapping skips ahead.
- The title slides down as the screen opens. Then the tier banner (RARE!, EPIC!, LEGENDARY! with confetti and a
  jackpot sting) and a breathing TAP TO COLLECT line (CLICK or PRESS A by input) replace a button.
- A tap anywhere, or A, collects (not within 0.35 s of the tap that hurried the cards along), flies coins up to the
  Medal counter for Medals, and fades the screen out.
- Spammed taps can't open another crate by accident: the shop, Weapons panel and inventory OPEN buttons ignore presses
  while a reveal shows, for 1 s after it is collected or closed, and while an open request is still unanswered (up
  to 2 s) (`RewardRevealController:TryOpen`).
- Text uses the reveal's `TextStyle` presets ([UI_STYLE.md](UI_STYLE.md#gradient-text-textstyle)). Cards carry a
  diagonal shine band.

Wheel Spin:

- The wheel spins in with chasing rim lights, and the gold SPIN hub breathes.
- Pressing the hub (or a tap, or 6 s) winds the wheel back and spins it with a ratchet tick and a pointer flick on
  every slice. It lands on the rolled slice: the others dim, the win wedge lights in the tier colour and the hub shows
  the prize. Then the prize flies out of the slice into the hero reveal.

Pick Any Card:

- Three cards deal in as a fan, then SHUFFLING...: two quick swaps, one card hopping over (bigger, on top) as the
  other ducks under, each with a whoosh. Then they bob, growing on hover only while you are choosing. The server rolls
  on the pick, so the shuffle is only for show.
- The picked card lifts with a squash and pop (no jitter) and flips to its amount; the other two settle in place a
  touch smaller, then flip dimmed after it. BEST PICK! shows when nothing beat it.
- On collect the two cards left behind fold away edge-on and fade, and the picked one spins out as its Medals fly
  to the counter.

Starter rolls (shown once to a new player, in their first match; see
[GAME_PLAN.md](GAME_PLAN.md#first-match)):

- No light rays, just a darker dim. Five stacked rows fade and grow in one after another, each a strip of weapon
  icons scrolling the opposite way to the row above.
- Icons swell as they pass under the gold needle, with a ratchet tick on each. Each row stops a beat after the last
  (3.2 s, then 0.45 s more per row) just off-centre on its weapon, then eases onto it; the winner bounces big with a
  shockwave and sparkles and the rest of its row dims. A tap snaps every row home.
- Once all five have landed, the rows fade out under a flash, the title becomes YOU GOT 5 WEAPONS!, the weapons fly
  out as reward cards, then TAP TO COLLECT.
- Tiers come from `CrateConfig.Starter.revealTiers`: a Rare or Epic row lands bigger, in its tier colour with
  twinkles and its tier sound, and its card gets the tier tag.

Text always fades together with its `UIStroke` outline (which ignores `TextTransparency` and `UIScale`), and hides
while anything is tiny, shrinking or edge-on mid-flip, so no bare outlines are left behind.

### Offers and popups

- Starter Pack (`StarterPackPanelController`, panel "StarterPack"): opens only while the pack can be offered and
  closes itself when the offer ends. Its countdown flashes red in the last minute. Its ODDS button shows the Skin
  Ticket's odds (hidden where the ticket pays one fixed skin, which the perk line then names). Closing, it shrinks and
  flies into the HUD offer card, which pops as it lands.
- VIP (`VipPanelController`, panel "Vip"): the VIP perks, how many VIP road rewards are waiting and the buy button;
  the Tank Club card beside it (JOIN fires `PromptSubscription`, or a member's active state); and a Roblox Premium line
  for players without Premium.
- Streak Save (`StreakSaveController`): offers to restore a just-lost win streak for Medals or Robux, with the streak
  number over the `Streak` fire. It is an offer in the [lobby pace](#lobby-pace): it waits its turn until the offer
  runs out. Rules: [PROGRESSION.md](PROGRESSION.md#win-streaks).
- Event (`Lobby/Menus/EventController`, panel "Event"): the game's next event, with its title, text, art and a
  countdown (STARTS IN, then LIVE NOW! ENDS IN). Events are listed in the experience config `LiveEvents` (Creator Hub >
  Configs, type JSON), which changes live without a publish; `LiveEventService` reads it (ConfigService is
  server-only), checks and clips each entry and sends the list (`LiveEvents`). The first entry not yet ended shows:

  ```json
  { "events": [ {
      "eventId": "3791315229363798577",
      "title": "Campaign Update!",
      "text": "New chapters, new stages, new bosses!",
      "image": "rbxassetid://0",
      "startsAt": "2026-10-31T20:00:00Z",
      "endsAt": "2026-11-14T20:00:00Z"
  } ] }
  ```

  `eventId` links a Roblox experience event (Creator Hub > Events): it makes NOTIFY ME open Roblox's RSVP prompt
  (`PromptRsvpToEventAsync`), and every field the entry leaves out comes from that event
  (`SocialService:GetUpcomingExperienceEventsAsync`, asked every 10 minutes). An entry without one needs its own
  `title`, `startsAt` and `endsAt` and shows COMING SOON! instead of the button. Times are ISO dates (UTC with `Z`);
  `image` is an asset id; `"enabled": false` hides an entry; up to 5 are read. With no entries configured, Roblox's
  soonest event shows. NOTIFY ME turns into YOU'RE GOING!; once the event has started it reads IT'S ON! (Roblox
  refuses an RSVP then). The HUD's EVENT button shows while there is an event, once EVENT is unlocked. The popup opens by
  itself once a session per event, again when it goes live, as an offer in the [lobby pace](#lobby-pace); someone already GOING is not shown the upcoming one again. In Studio,
  staged config changes apply to play sessions, and the Workspace attribute `EventPreview` (true) shows a sample event
  when nothing else is configured.

## Tutorials

### First-match hints

`FirstMatchController` shows the authored `MatchTutorial` hints only in a round whose `RoundState.practice` is
`First`. The match itself is described in [GAME_PLAN.md](GAME_PLAN.md#first-match); texts and timings are in
`FirstMatchConfig`.

When hints show:

- They start once the first turn's pre-game is under way (the starter rolls are claimed; the first match deals its
  hand with no draft screen and has a 2 s pre-game), the weapon roll has closed (`UiFocus.WhenClear`) and the map
  title has had its time (`HintStartDelay`). They hide whenever a popup has the
  screen.
- The new player's turns last 150 s in this match (`FirstMatchConfig.TurnSeconds`). Unless they skip the tutorial,
  the HUD (`HudTop`) pops no HURRY UP! and no YOUR TURN! callout all match (the hint says it), and any other turn
  callout is dropped while a hint is up, since both sit under the header where the hint is.
- One hint at a time pops up beside the button it rings (above it, or below it when there is no room), otherwise just
  under the match header, never over it. On a touch screen it is drawn at 80% size (`HINT_TOUCH_SCALE`; it is
  sized in shares of the screen, and at 125% it covered a phone's battlefield) and always waits under the header, with the hand alone at the button, since beside a dial it
  covered the opponent. It never sits beside the aim ring: there it covered the spot being aimed at
  and chased the ring round the screen.
- A hint stays up at least 1.2 s before another replaces it (hiding is immediate), so quick key taps don't flick the
  text between WRONG WAY and DRIVE (`MIN_HINT_SECONDS`).
- A hint is headline text with no backing: a STEP n/total line, a title and one line, worded for keys, touch or a
  gamepad.

The lesson teaches driving and aiming:

1. BEAT YOUR RIVAL! (the goal, 2.5 s). The opponent is dressed and named like any queue-fill bot
   (`BotService:RookieBot` deals a fresh `BotIdentity` at a low level), so it reads as a real player.
2. DRIVE UP THE HILL! The first match is played on a drawn ground (`FirstMatchConfig.Ground`): the player always
   spawns on the left in a dip behind a steep hill, the bot on the right across a valley. A flag
   (`ReplicatedStorage.Assets.TutorialFlag`) stands on the hilltop at `DriveSpot`. The spotlight and the hand ring
   the drive arrow toward it (the drive arrows show on every input; a gamepad has only the hint, the left stick).
   Reaching it (within `DriveSpotReach`) removes the flag and moves on; the tank can still drive afterwards. Driving
   the other way shows OTHER WAY! (advice only, it still drives); 3 s of it in all, or 12 s on the step, has the
   lesson drive them there. The step also ends if the fuel is nearly gone.
3. AIM AT THE RING. The ring sits where a drag sets an aim that hits the opponent this turn with the weapon held,
   wind included: `Arena/View/AimCoach` asks the server (`AimHint`), which plans it like a real shot
   (`BotService:CoachAim`), so weapons that roll, split, bounce or fly on their own aim right too. It shows once the
   answer is in.
   It breathes until the player's aim would hit, then turns green, which finishes the step with a PERFECT! beat
   (0.6 s). If no aim can hit this turn (a hill in the way), the hint reads AIM OVER THE HILL and moving the aim 3
   counts instead.
4. FIRE! The FIRE button gets a tap with the spotlight (`Core/Guide/GuidePointer`).

How the hand teaches aiming (`Core/Guide/GuideHand`):

- With a mouse or a finger alike, the hand drags from the aim's own point onto the ring: the drag is the one way to
  aim, so touch is taught the same gesture (the POWER and ANGLE dials are hidden on every input). The AIM step starts
  the aim 2 degrees and 2 power short of the answer (`AIM_HEAD_START_*`). On a touch screen the ring shows half again
  as big, since a finger covers it. The ring and its numbers shrink with the screen (`ScreenFit`, no smaller than
  0.6), so on a phone the ring is not a fifth of the screen. The ring and the hand's drag are placed through
  `GuidePointer.FromViewport`: the guide screen ignores the safe area, so on a notched phone an unconverted camera
  point landed off by the notch. A held arrow key stops right on the numbers (`ArenaContext.aimLock`, honoured by
  `ArenaInput`).
- During the AIM and FIRE steps only, a dragged or clicked aim within 4 degrees and 5 power of the hitting aim locks
  onto it; a touch drag snaps from 9 degrees and 12 power, since a finger is less exact.

During the lesson:

- The lesson never blocks input: the player can drive, aim and fire at any step. A shot fired early ends the lesson
  there (the coaching takes over), since a lesson that held input back made new players quit. Only input the step can
  use stops the nudges, so a player who only aims while the hint says drive still gets them.
- A player who does nothing on a taught step for 6 s sees its hint wiggle, and pop again every 6 s.
- No step can strand a player: after 30 s (DRIVE) or 40 s (AIM) of their own turn time on it, the lesson does it for
  them: it drives to the flag (`ArenaContext.moveAssist`, giving up after 8 s if stuck) or sets the aim on the ring,
  then moves on.
- FIRE goes back to AIM when its aim no longer hits (a new turn reset it and changed the wind, or the player dragged
  off). A shot counts once it flies (`shotActive`), so one the server refuses leaves the lesson where it was.
- A player doing nothing at all for 45 s on their own turn, from FIRE on (coaching included), has the shot taken for
  them on the aim that hits (or their own aim when none hits), so an idle first match still ends rather than running
  24 turns of 150 s out.
- The flag follows the ground under it (a bot shot can crater the hilltop while the player waits). SKIP TUTORIAL
  shows only during the lesson, not over YOUR TURN, HIT! or SO CLOSE!.

After the lesson (from the player's first shot):

- The match is calm (`ArenaConfig.WindMinLevel`), so there is no wind lesson. Were the match windy, the second shot
  would be one: a breeze of `FirstMatchConfig.LessonWind`, MIND THE WIND! as text only (no ring or hand on the wind
  gauge, which made players think it was a button), and the ring and its aim lock once more, allowing for the wind.
- After the lesson the ring and its aim lock stay for the rest of the first match: a turn whose aim still hits shows
  YOUR TURN (Press Space to fire / Tap FIRE / Press A to fire), and once it no longer does (they drove somewhere new, or the bot's shot moved the ground) AIM AT THE RING
  and its drag hand come back until they are on it again. Without this, a player who drove after the lesson lost
  every aim hint. The bot's turns show nothing, since the match header already says whose turn it is.
- Each of the player's shots ends with HIT! or SO CLOSE! (the X marks where it landed) for 1.6 s, judged by whether the
  bot lost health.

There is no second tutorial match. The first match shows no PLAY AGAIN on its results (`ResultsController`; the
server ignores the request too), so it ends in the lobby, where the lobby guide picks up.

### Match tips

`Arena/Tutorial/MatchTipsController` teaches one new idea per match after the first (`MatchTipsConfig`), in the first
match's hint (`FirstMatchController:ShowTip`): headline text beside what it rings, with no dimming and no STEP line.

- `Tips` is keyed by matches already played (the `MatchesPlayed` attribute, `Lobby/LobbyPace`): AIM FROM YOUR
  LAST SHOT! (text only: short means more power) in match 2, SWITCH WEAPONS! (the inventory button, which opens the weapon grid) in match 3, DRIVE FOR A
  BETTER SHOT! (the fuel bar) in match 4. It shows 1 s into the player's first turn.
- Until `FirstTimeUntilMatches` (6), a match with no tip can show one first-time tip: OUT OF FUEL? once fuel on their
  turn drops to 20%, or LIMITED SHOTS once they hold a weapon with limited ammo. Each shows once a session.
- At most one tip a match, never in the first match or over a menu (`UiFocus`). A tip goes after 4.5 s, on any tap or
  A, or when the turn ends.

### Lobby guide

`LobbyGuideController` shows the authored `LobbyGuide` hints to a player back in a lobby after their first match,
while they have played at most `FirstMatchConfig.LobbyGuideMaxMatches`. It spreads over their first lobby visits: a
step whose button is not [unlocked](#unlocking-as-you-play) yet (`LobbyPaceConfig.GuideSteps`) pauses the guide (the
server sets `LobbyGuide` to `PlayNow`, which is READY? on PLAY once per visit; it comes back each time the Play menu closes and clears once they join a queue or start any match, Training Camp or a room included. It never holds the player back: rooms, the Campaign, Daily and challenges refuse only a real guide step (`Shared/Util/Match/GuideGate`)), the player plays on
their own, and it picks up once a match unlocks it. So visit 1
claims the level reward and equips its skin, visit 2 claims the Supply Drop and upgrades its weapon, visit 3 claims
the quests, buys a crate, opens the Starter Pack and ends on PLAY, and the visit after their next match shows the
party card and, last of all, the Daily Challenges.

- The server names the current step in the `LobbyGuide` player attribute (from `FirstMatchConfig.LobbyFlow`, worked
  out from the onboarding funnel so it resumes on any server) and moves it on when the client reports the step
  (`TutorialStep`).
- Once the loading screen is done and the lobby is clear (no panel, no reveal, not in a match), each step up to PLAY
  shows STEP n/8 with the hint, a big pointing finger tapping what it rings (on a gamepad the button is selected for
  A instead) and the spotlight: the lobby greyed out around the button and a white ring.
- The guide hides while any other panel is open. While it runs nothing auto-opens (`AutoOpenController`), and while
  its hint (or a reward reveal) is up ordinary toasts wait, so a new player meets one thing at a time.
- A step done with its panel still open (the garage after EQUIP or UPGRADE, the shop after a buy): once the player has
  done nothing for `FirstMatchConfig.CloseNudgeSeconds` (2 s), or been there `CloseNudgeMaxSeconds` (12 s) in all,
  ALL DONE HERE! ("Click X to carry on") rings its close button (`LobbyWeapons/Weapons/close`,
  `LobbyShop/Shop/Background/Close_button`) until it closes. The garage steps are reported done only once it closes,
  so the ring is never cut off by the guide pausing (the funnel showed new players stuck in the open garage).

| Step | Hint | Done when |
|---|---|---|
| 1 | LEVEL UP!: spotlights the level plate; once the road is open, CLAIM IT! rings the level-2 reward's CLAIM (`LevelRewardsController:ClaimButton(2)`) | The reward is claimed and the server opens the Level Up Crate into the reveal; closing the road unclaimed still counts (`FirstMatchService` claims it through `RewardService:ClaimLevel`) |
| 2 | NEW SKIN!: spotlights TANKS; the garage opens on Scrapyard (`WeaponsPanelController:Show("Tanks", id)`) and EQUIP IT! rings the action button | The skin is on their tank, then NICE! |
| 3 | VICTORY! ("Your win filled a Supply Drop"; a tap moves on at once, else after 1.6 s): the server puts the Victory Crate (Popcorn Party) in the Supply Drop as its next prize, filled (`SupplyDropService:GuidePrize`), and fills its weapon XP to the first upgrade; CLAIM IT! then rings the drop's CLAIM (`SupplyDropController:ClaimButton`) | The drop's prize is opened and its reveal collected; left 20 s unpressed, the guide claims it |
| 4 | NEW WEAPON!: spotlights WEAPONS; the panel opens on Popcorn Party and UPGRADE IT! rings its upgrade button (`WeaponsPanelController:UpgradeButton`) | An upgrade (`UpgradeResult`) gets NICE!; closing the panel counts too |
| 5 | QUEST REWARDS!: spotlights QUESTS; the panel opens on BEGINNER (`QuestController:SelectBoard`) and CLAIM IT! rings each finished, unlocked quest's CLAIM in turn (`QuestController:ClaimButton`, 20 s each at most): the Beginner board is a chain that counts only its current quest, so the first match finishes Play 1 match, which pays the 150. Then TRAINING DONE! ("Your rewards are in!", a big pop; a tap moves on, else after 2.4 s). With nothing to claim it goes straight to TRAINING DONE! | TRAINING DONE! is done; quests left unclaimed are claimed by the server (`FirstMatchService`) |
| 6 | SPEND MEDALS: spotlights CRATES, then GET A SKIN! rings the Skin Crate's 1-crate button ("Click 150", `LobbyShopController:PackButton`) | The crate is bought and revealed, then NICE!; closing the shop counts too. Skipped where paid random items are barred, or when the player has less than the crate's price |
| 7 | The Starter Pack opens as a popup, no spotlight (`StarterPackPanelController:OfferOnce`; the server starts its clock with this step). Skipped once bought, withdrawn or run out (`MonetizationService:StarterOfferOpen`) | The popup closes, bought or not |
| 8 | READY?: the guide spotlights PLAY (the pack's clock starts here too, for a player who skipped its step; it shows on the HUD offer card) | The mode picker (or any panel) opens. Only the session that reaches it shows it: a player who leaves on READY? and rejoins is past it |
| - | After the match they queue for from READY? (funnel at RealMatchFinished, and `InviteAfterMatches`): PLAY WITH FRIENDS! rings the HUD party card (`party_background/open_button`), then INVITE A FRIEND rings the panel's INVITE FRIENDS; once they invite someone (or look around a while, as above) ALL DONE HERE! rings its close button | The party panel closes; with no card on screen the step is just counted done |
| - | Last, after the invite and waiting for the same match: DAILY CHALLENGES! spotlights PLAY, then the Play menu's DAILY tab, then NEW EVERY DAY! sits over the daily cards for a few seconds (a tap moves on) | The tip is done, or the menu closes |

### Skip button and pointer

- A lobby step that keeps failing to start (its button missing from the HUD) is reported done after 15 tries, so the
  guide never sits on it while its attribute holds back the lobby's offers. WEAPONS first has them claim a victory
  crate still waiting in the Supply Drop, and EQUIP and UPGRADE wait up to 3 s for their button like the other panel
  steps. Skipping before the victory crate still puts it in the drop.
- Both tutorials show a small SKIP TUTORIAL button (`Core/Guide/GuideSkip`) just under Roblox's top bar while a hint
  is up. The first press arms it ("TAP AGAIN TO SKIP" for 3 s); the second reports `TutorialStep { step = "Skip" }`,
  which ends the whole tutorial on the server. `FirstMatchService` marks the onboarding funnel finished without
  logging the skipped steps and logs a `TutorialSkipped` event with the step they were on.
- The lobby guide never offers SKIP on step 5 (QUEST REWARDS! and TRAINING DONE!): it only claims what the player
  has earned.
- Hints over a panel sit beside what they ring, except INVITE A FRIEND and ALL DONE HERE!, which sit at the top of
  the screen over the panel's header so they never cover its list.
- The ring and the hand only point at something really on screen: every frame above it visible, its ScreenGui
  enabled and it inside the screen (`GuidePointer.Shown`).
- Every hint is worded for the device in use (`keys` says Click, `touch` Tap, `pad` Press A, and B closes a panel),
  and both guides redraw the hint the moment the player switches device.

## Match

### Scene changes

`TransitionController` (through `Arena/View/ScreenWipe`, timings in `TransitionConfig`) runs every scene change
behind the `MatchTransition` doors.

- Entering a match, the doors slide shut over the lobby before `ArenaController` and `ArenaSceneryController` build
  the new arena (a mid-match resync rebuilds in place), and open once the ground mesh has drawn.
- Just before the Ending phase runs out they shut again, and open once the lobby is back. A won round also uses them
  for the victory scene.
- Anything that needs the doors open waits on `TransitionController:WhenOpen` (or `WhenOpening`, as they begin to
  slide apart); `BehindDoors` runs something only while they are shut or closing. Doors left shut open on their own
  after 6 s.
- Joining a match server, the loading screen stands in for the doors: the Versus splash waits, laid out, until it
  opens, and `LoadingHandler` turns the match covers (`MatchTransition`, `MatchVersus`, `MatchDeathmatch`) back on
  just before its doors part, so they open onto the splash, never the bare arena.

### Match start

Match start plays one thing at a time.

1. `VersusController` lays out the Versus splash behind the shut doors (one of its two layouts at random, its halves in
   place, its tanks, cards and logo hidden), so the doors open straight onto it. Its beats play as they slide apart.
   In Free for all the `MatchDeathmatch` banner plays instead, starting as the doors begin to open.
2. The splash holds UI focus through the Countdown, so the HUD stays hidden behind it. When the match goes Active the
   splash leaves (both halves sweep out, the logo shrinks).
3. Only then does the first weapon hand open (`VersusController:WhenClear`).
4. When the hand closes, the map title plays (`Arena/Fx/SceneryTitle`, on `UiFocus.WhenClear`). It holds UI focus,
   so the HUD slides in after it.
5. During the 6 s pre-game (`TurnState { userId = 0, pregame = true }`) the timer reads GET READY and every player
   can drive, but not aim or fire (`ArenaContext.CanMove`).

The Versus splash:

- Both layouts cover every side-against-side mode (1v1 to 5v5) and share part names. Each band is painted like the
  loading screen: its doors' blue gradient (red on the enemy band) with the swirl rays turning once every 40 s.
- `Tank_vs_Tank` (a diagonal clash) puts your side on the blue left and the enemies on the red right under the TANK
  vs TANK logo, with YOU / YOUR TEAM and ENEMY / ENEMY TEAM headers, and the mode and map name
  (`SceneryConfig.MapForSeed`) under the logo.
- `Fighter_Bars` puts your side on a blue band across the top and the enemies on a red band across the bottom, a big
  VS on the white seam and the map and mode in one caption at the top.
- Each player gets their own equipped tank in 3D and a card built from the match header's art: the stone slot plate,
  the team portrait (blue on your side, red on the enemy's) with the headshot, the name, and a LEVEL plate. Cards
  stack in rows, wrapping into two columns from 3 a side; you lead your side on a taller row of your own. A lone tank
  stands big; a team stands smaller in two staggered rows, its leader biggest and nearest its cards.
- It plays in beats: the halves sweep in, the tanks drive on (wheels turning, rocking to a stop) and raise their
  cannons, the cards pop, then your side fires a volley and then the enemy's. The logo slams down with `Explosion`, a
  white flash, a shake, a shockwave ring and gold sparks, then breathes while the sunbursts turn. The countdown's
  beeps stay silent under it.
- Each skin fires its own shot in the volley (`Arena/View/IntroShots`). A ViewportFrame draws no particles, trails or
  billboards, so effects come in as models (`Assets/WeaponModels`) and as single-frame particle textures on
  camera-facing cards, with each shot's sound at full volume over a quieter cannon boom. The tanks are the arena's
  own rig (`TankModel` in a WorldModel), so the barrel recoils and the flash, smoke and shell leave the barrel tip.
- What each skin fires: the Dragon breathes fire, the Pirate fires a cannonball in a smoke cloud, the Balloon floats
  a balloon that pops into confetti, Pixel streams pixels, Arcade bounces a neon ball, and every other skin throws
  something of its own (paper wad, scrap, log, brick, pencil, leaves, snowball, burger, traffic cone, bouncy ball).
  A skin without one fires the plain shell.

The map title (the authored `MatchMapTitle`): the map's name slams in from 2.5x, tilted, with the Explosion sound, a
shockwave and sparks; then the BATTLEFIELD caption and the mode pop in. It holds `Scenery.Title.HoldSeconds` (2.6 s),
then fades and lifts away.

### HUD

`ArenaController` owns input and match state and feeds `ArenaHudController`, which binds the authored `MatchHud`
(frame `HUD_1`) and the `MatchWeaponGrid`. Nothing in the match HUD is built from code. Bars fill by moving the
`Offset` of a `UIGradient` mask that turns clear at 0.496 (`HudStyle.MaskEdge`), tweened over `Timing.FillSeconds`.

The HUD is kept Tank Stars simple on every device ("aim, click, shoot"): the bottom holds only one row of left arrow,
fuel bar and right arrow, one weapon button and FIRE, floating with no dock plate (`Battle_HUD`'s own art is
transparent), and shows only while the player can act (their turn, or the pre-game drive); off their turn it hides and
slides back up when their turn comes (`ArenaHudController` `paintPresence`; the camera's floor keeps the dock's room
so the view doesn't jump). The settings gear and emote button stack in the top right (`Button_Container`), and the
wind gauge sits top left. There is no INVENTORY or leave button and no health or armor bar on the HUD: leaving is
LEAVE MATCH in Settings.

| Element | Shows | Input |
|---|---|---|
| Timer | "00:24" and YOUR TURN, <NAME>'S TURN or GET READY (no name while a between-rounds airdrop lands). The box bounces when your turn starts, and turns red and pulses in the last seconds | none |
| Player cards | Headshot, name, health and armor. Team mode: team 2 (red art) on the left, team 1 (blue art) on the right. Free for all: grey portrait, alternating sides. Name and health bar in the nameplate side colour: yellow for you, green for teammates, red for enemies. A hit shakes and punches the bar and flashes it white, a heal flashes it green (armor too; `HudStyle.CardBars`). A destroyed player's card greys out (art tinted grey, name grey, bars empty) and a skull pops onto its portrait. Past 2 a side the header turns compact (below); the active tank's card grows | Clicking a card opens Match Stats |
| Health and armor | Not in the dock: your top card and your tank's tag show them. A hit on your tank still shakes the dock | none |
| Fuel | A pill bar between the two drive arrows that drains from the right, with a white number that counts down; below a quarter (`Fuel.Low`) the number turns red and the bar throbs | The arrows either side of it, on every input (A/D and the left stick drive too) |
| Power, angle | The authored POWER and ANGLE dials stay hidden on every input: the drag is the one way to aim, and the guide's "power · angle" readout under the tank shows the numbers. Three ways to set one aim was what confused new players | none |
| Weapon | WEAPONS over the selected weapon: crosshair ring in the weapon's colour, name, ammo and level pips; faded when out of ammo. The stone carries a light tint of the rarity colour. Hovering turns it the full colour and pops up the weapon's stats (name, rarity, blurb, damage, radius, ammo) at 30% of the screen's height (170 to 260 px), kept inside the screen | A press (tap, click) opens the weapon grid; Q and E switch weapons, skipping empty ones |
| FIRE | FIRE (pulsing) or EMPTY on your turn. Otherwise greyed: LOCKED IN from your shot until your next turn, WAIT before your first turn. Grey states ignore hover and clicks; one click fires once. In a team turn FIRE locks in your shot: the side's shots all fire once everyone is in, LOCKED IN shows on each ready tank's nameplate, every card still aiming pops, the banner reads "Your team's turn" or "Enemy team's turn" and the camera stays on your tank until the shots fire, then follows each shell in turn | Space, Return or the button |
| Settings | The gear opens Settings mid-match | Click |
| Leave | LEAVE MATCH in the Settings panel (only shown in a match) closes Settings and opens `MatchLeaveConfirm` (`ArenaHudController:ConfirmLeave`): GIVE UP? with the share of rewards a leaver keeps (`GameConfig.Payouts.LeftMultiplier`); GIVE UP leaves, KEEP PLAYING or the dimmed backdrop closes it | Click |

The weapon grid:

- Opens with the tiles popping up as a diagonal wave from the bottom-left corner; closing plays it in reverse.
- Tiles are tinted a vivid version of their rarity colour, with white text shadowed in a dark shade of it, and one
  pip per weapon level along the top (a white tick for each level reached, a dark dot for each to go).
- Hovering a tile grows and brightens it, sweeps a shine across it and plays a hover sound. The selected tile is
  slightly larger and brighter. Clicking an empty tile wiggles it with the error sound.

Top of the screen:

- The battle HUD ignores the Roblox top-bar inset, so the header and the settings button sit right at the top edge.
  When either would overlap Roblox's own top-bar buttons (outside `GuiService.TopbarInset`, as on a narrow phone),
  `ArenaHudController` drops it just below them through the `TopFit` padding.
- The header shrinks only as far as it must to fit Roblox's free strip and stay at the very top. If the cards would
  drop below 0.72 of their size, only the timer stays up there (the tank tags still show health); only if even the
  timer will not fit does the header drop below the bar.
- With more than two players a side the header turns compact (`HudPlayers`): only your card and the opponent in focus
  (whoever's turn it is, else whoever had the last one), and "N LEFT" under the timer.

Out of the fight:

- Once your tank is destroyed while the round is Active and at least two sides still fight, the `spectate` strip
  shows (`Arena/Hud/HudSpectate`): SPECTATING · <NAME> for whose turn the camera follows, and LEAVE, which asks first
  (LEAVE MATCH?, KEEP WATCHING).
- While a bot teammate can be taken over (the `CanTakeOver` attribute), its `take_over` offer shows above: a red Robux
  button (`PromptProduct { kind = "botTakeover" }`) and a green Medal one (`TakeOverWithMedals`), priced from
  `MatchOffersConfig.BotTakeover`.
- In a Campaign or Daily stage the destroyed player first gets CONTINUE? (`Arena/Hud/HudContinue`, while
  `RespawnEndsAt` is set): the screen dims, the title slams in, a countdown drains (red for the last 3 s), RESPAWN
  buys the tank back for Robux (`MatchOffersConfig.StageRespawn`) and NO THANKS ends the stage (`DeclineRespawn`).

Sudden Death: the first turn that carries `suddenDeath` replays the `MatchDeathmatch` banner reading SUDDEN DEATH /
"No armor - extra damage!" with the `Blast_Doom` sound, holds 2.4 s and leaves (`VersusController:PlaySuddenDeath`,
after the match-start splash if that is still up). Rules: `RoundConfig.SuddenDeath`.

### Aiming

- While you aim, the guide is most of the shot: glowing white dots with an ink outline along the first 85% of the
  shell's flight from the barrel of the tank as drawn, ignoring wind (still yours to read, once you meet it). A dot
  marks every 0.07 s (further apart on a long flight, to fit 40 dots a shell), so a harder shot spreads them further
  and the dots show the power. The share is of the flight to the ground, so zoom and power never change how much of
  the shot it shows (`TankViewConfig.Aim.GuideShare`). Each upgrade level of the held weapon adds 5% (the whole
  flight at level 4), the weapon's aiming perk; a match fought at base weapon levels shows level 1's. Dots
  never sit closer than 22 px (on a 760 px-tall screen, scaled like the dots), but the last always marks the full
  reach. The guide matches each weapon's first flight: its own speed (`speedMul`), only the middle shell's arc for
  Triple Scoop (one arc per shell crowded the screen), and Puppy Patrol and Kitty Litter end at the top of their climb, where they turn into something else.
- Your last shot stays drawn as a dashed trail with an X where it came down until you fire again
  (`Arena/Fx/FxGhosts`); other players' trails fade. The aim is never reset between turns: each turn starts where
  the last shot was fired from, so a miss is corrected from that X. Dragon Sneeze (a cone weapon) shows
  its dots in a straight line only as far as its cone reaches at that power. The dots stop where the path meets the
  ground or leaves the map. They are sized in screen pixels (12 px shrinking to 6 on a 760 px-tall screen, scaled
  0.5x to 1.3x for others, only their ink rims fading a little along the arc, the white staying solid), so they read
  the same at every zoom.
- The cannon turns from -30 to 210 degrees: the half circle plus 30 degrees below level on each side, to shoot down
  off a hill or into a pit. Pointing further down clamps to the nearer limit.
- A small "power · angle" readout sits just under your tank (the `readout` of `Assets/AimRing`).
- Whoever else is aiming (the turn's tank, or a whole side in a team turn) is shown live to everyone in the match,
  watchers included (`AimGuide`, `TankViews`, `TankMotion`, `TankViewConfig.Aim`): their barrel glides to each relayed
  aim and the same "power · angle" readout sits under their tank. Everyone, spectators too, also sees their dotted arc
  for the weapon they hold, smaller and see-through, in the ally colour for a teammate and the enemy colour otherwise.
  Bots sweep their barrel the same way.
- Other tanks slide between the server's moves, drawn a beat behind, and ease down into craters and onto slopes
  (`TankViewConfig.Motion`); your own tank runs only one send behind so driving stays responsive.
- Like Bowmasters and Tank Stars, the dots and the readout are the whole aim: nothing else is drawn while aiming.
  Drags land on whole numbers; a held arrow key sweeps at 20 a second after its first step.
- The aim is measured from the tank to the pointer: press anywhere and drag, and once the drag is under way the
  aim's own point (out from the tank along the angle, as far as the power reaches, `AimGuide.HandleOnScreen`) sits
  under the pointer, so the arc passes through the finger wherever it is. Half the screen's height out from the tank
  is full power. It reads the same on a mouse and a finger, and a press that moves under 10 px is a tap that changes
  nothing, so a stray click keeps the aim carried over from the last turn. (Two others were tried: an aim set from
  the drag's own direction and length jumped to a tiny random one the moment a drag began, and one nudged from
  wherever the press landed felt detached from the tank.)
- The wind gauge sits in the top-left corner under Roblox's buttons (`Arena/Hud/HudWind`); centred under the turn
  timer it hid too much of the middle of the battlefield: WIND over the number, with three chevrons beside
  it that point the way the wind blows. One chevron per third of `WindMax` lights, white for light wind, orange from
  45% and red from 80% (`HudStyle.Wind`), and a light runs along them in the wind's direction. Each new wind punches
  the number. With no wind the gauge hides (a new player's matches are calm, `ArenaConfig.WindMinLevel`, and only ever
  read WIND 0); a tutorial hint waits under it when it shows.
- The wind also shows on the battlefield (`Arena/Fx/FxWind`, `SceneryConfig.Fx.Wind`): soft white comet-shaped gusts
  fade in, swoosh along the wind with a gentle wobble and fade out, then blow in again elsewhere, kept clear of the
  ground. Stronger wind shows more of them, longer and faster.
- The drive arrows in the dock are the on-screen move control on every input.

### Tanks

- Over each tank floats its tag (`Assets/TankTag`): name, an armor bar (hidden when the tank has no armor) and a
  health bar, each reading now/max. A hit leaves the lost chunk red for a moment before it shrinks; health turns
  orange below half and red below a quarter (not yellow, which is your side colour). A ▼ bobs over the tank whose turn
  it is, in that tank's side colour.
- The name always shows over the bars, at every zoom, so each tank is easy to tell apart (zoomed far out your own
  reads just "You"). Tags are drawn at 1x their authored size, scaled with zoom and screen between 0.55x and 1.1x
  (`TankViews` `TAG_SIZE`, `TAG_MIN_SCALE`, `TAG_MAX_SCALE`; they were 1.3x, 0.45x to 1.45x and hid other names
  when zoomed out).
- Every tank shows its side in one colour: its name, health bar, turn marker, off-screen edge arrow and an outline
  (one `Highlight` per tank, which also carries the white hit flash) are yellow for you (your name reads "(You)"),
  green for a teammate and red for an enemy (everyone else in free for all). A wrecked tank loses its outline.
- As each turn starts, `MatchHud/HUD_1/turn_callout` pops up small just under the timer for under a second: YOUR TURN! in
  gold, or <NAME>'S TURN in green for a teammate and red for an enemy (`HudTop`). On your own turn it pops again in
  red as HURRY UP! <time> LEFT, with a tick, at each `RoundConfig.Turn.HurryAt` mark (1:00 and 0:15 left).
- A tank off the side of the screen shows its name on that edge (`Assets/EdgeArrow`): just the name in its side
  colour with an ink outline, no backing, sized to the screen. It follows the tank's height between 20% and 70% of
  the screen; names on one edge stack a name's height apart so they never overlap.
- While you aim, your own bars hide so they never cover the shot, but your tag stays and reads YOU - YOUR TURN under
  the bobbing ▼, so you can always tell which tank is yours; the header still shows your health.
- In flight the camera follows the leading shell, aimed a little ahead along its path so the shell stays in view.
- A tank whose player leaves the match vanishes in a puff of smoke with a LEFT word over it, and its tag and edge
  name go; one that had already left when you joined is simply not shown.
- Smoke rises from a tank below half health, and fire and embers join it below a quarter (`Assets/TankDamage`).
- Match avatars (`Arena/View/AvatarPortrait`): every avatar slot in a match (HUD portraits, scoreboard and results
  rows, Versus cards, the victory cards) shows the player's headshot. A queue-fill bot has no account to thumbnail,
  so its outfit (`look` on its tank row, from `BotIdentity`) is built once per outfit and shown in the slot's hidden
  `AvatarView` ViewportFrame, framed like a headshot. Bots' levels, skins and explosions also come from their tank
  rows, so they show exactly as a player's would.

### Weapon hands

`DraftController` shows the dealt hand on `MatchWeaponRoll` (rules in [WEAPONS.md](WEAPONS.md#weapon-hands)).

- The cards sit on a full-screen dim with no panel behind them. A big PICK A WEAPON with the seconds left under it
  sits centred at the top, then a pulsing TAP A WEAPON TO PICK. There is no close button.
- Below the cards, two chunky buttons show their name and price on one line (the currency icon, then the number):
  ALL in red, a Robux buy (`DraftConfig.AllRobux`, dev product `DraftAllWeapons`, hidden until it is offered), and
  two REROLLs side by side: blue for Medals (1, 2, 3... per reroll that round; dimmed and refused when the player
  can't pay) and red for Robux (`RerollRobux`, `DraftReroll`). A Robux tap prompts the purchase and the server
  delivers it on the receipt.
- A Tank Club member's free rerolls come first and read FREE (n), with no icon. Where paid random items are barred,
  Medal and Robux rerolls are refused; the free ones still work.
- A new player's first match (the intro) hides both REROLL buttons and TAKE ALL, and the server refuses a
  reroll there, so the intro teaches the draft without selling anything.
- Each card has a body tinted its weapon's rarity colour (a soft gradient from `WeaponConfig.Rarities`), the
  loading-screen swirl turning behind a spinning 3D model or the render (`Shop/Weapons/WeaponView`), the name in
  white, and three numbers: DMG and BLAST at your level (`WeaponView.Stats`) and SHOTS (its `ammo`, or ∞).
- Opening takes UI focus: the HUD slides off, the weapon grid closes and the world blurs. The window fades in while
  gliding up from smaller, the title settles, the buttons spring up and the cards are dealt left to right, each
  popping in out of a tilt.
- Each card then rolls like a slot reel: its crate rattles while the name and colour flick through random weapons,
  slowing down, then it lands on its real weapon with a pop, left to right. A card can't be picked until it has
  landed. A reroll deals and rolls the new hand the same way.
- Landed cards sway gently out of step. Hovering a card lifts and grows it, holds it still, gives it a white outline
  and spins its rays faster, while the other two shrink and darken; pressing squashes it a little. The last 3 seconds
  tick.
- A picked card punches past its size with its outline flaring and stays lifted while the others shrink and darken;
  then the window shrinks away and the HUD slides back. REROLL or ALL when not on offer shakes.
- Clicking a card picks it; clicking outside the window closes it. B on a gamepad does nothing.

### Special objects

- `FieldController` draws each field object under `ArenaView/Field` from the authored effects in
  `ReplicatedStorage.Assets.FieldFx` ([WORLD.md](WORLD.md#field-objects)), scaled from its `FxRadius` to its hitbox
  and drawn a little bigger (`FieldConfig.DrawScale`), with a burst as it appears and as it goes. Objects carry no
  labels. Roblox stops drawing particles far from the camera, so an effect more than 400 studs away (most zoomed-out
  views) is drawn 400 studs away along the same line of sight, shrunk to match: it looks the same on screen at every
  zoom. Its emitters are locked to the part so this never smears them.
- A new Repair Orb falls in from above with a bounce (`DropIn`).
- An airdrop crate arrives by air (`Arena/Fx/FxAirdrop`, timing in `AirdropConfig` via `Shared/Util/Match/Airdrop`):
  three warning beeps, a jet flies over and drops it, it falls free, opens a parachute and sways down, then lands in
  dust, tips and rocks upright while the chute slides off. A drop between rounds holds the next turn until it has
  landed, and the camera holds on it.
- Collecting one floats what it gave over the spot (+N HP, +N ARMOR, +N <WEAPON>) with a burst. Health and armor
  also toast the collector; a weapon gets its card instead (`AirdropRewardController`, `MatchAirdropReward`): it pops
  up mid-screen over a light shade with its rays, name, rarity, numbers and render (or spinning model), holds 1 s
  (short, since it can play on your own turn), then flies into the weapon button, which pops and wears NEW until
  the weapon grid is opened.
- The Wind Tunnel has no authored effect; its code fallback is a translucent box.
- At the start of every third full round every living tank's armor refills, with an ARMOR REFRESHED! toast.
- Rules: [WEAPONS.md](WEAPONS.md#special-objects).

### Combo, kill feed and quips

- `ComboController` pops COMBO! with "X3" (tinted by count) on every enemy hit from the second in a row; a run carries
  across the shooter's turns until a shot hits no enemy.
- A perfect shot on an enemy (closer than a direct hit, once per shot, with a cooldown: `Fx.Hits.PerfectStuds`) pops
  PERFECT SHOT! just under the crosshair it plays on the hit tank (`FxLabels.Perfect`,
  `Assets/PerfectShot`): the ring closes in from big and turned, snaps on, and a filled flash bursts off it, then it
  fades.
- `QuipController` slams a kill splash across the screen (`MatchKillFeed/Feed/ko`: K.O.!, OOPS! for a self-kill,
  FRIENDLY FIRE! for a team kill, each in its own `TextStyle`) with one short line underneath ("A KO'd B", killer in
  gold, victim in red). It waits for the wreck's boom, then slams in from big, spinning onto its tilt, with a flash,
  a ring, sparks and a shake, squashes under its size and bounces back; the line rises in and types itself out. While
  it holds it breathes and rocks gently, then swells and snaps away; the next kill takes its place. `QuipController:SplashLeft` tells the results how long
  the K.O. still needs. It also pops speech
  bubbles over tanks (`Assets/QuipBubble`). A kill keeps the screen to that: no comic word or star burst at the blast
  (only the damage number), no last words from the wreck and no gloat from the shooter while the splash is up. Tunables: `QuipConfig` in [BALANCE.md](BALANCE.md#quips-quipconfig).

### Mode labels

The map title, versus screen, waiting room, match stats and results footer name a match by its real team sizes
(`RoundView.ModeLabel`, `GameModes.Label`): a team match with uneven sides, such as a Daily Challenge where you face
three bots, reads 1V3 instead of the mode's 2V2. Even teams and free-for-all keep the mode's own name.

### Stickers

- NEW EMOTE!: an emote (sticker) the player owns but has never opened the panel for is unseen (`SeenService` kind
  `Sticker`; emotes are never pre-marked, so every player is taught once). On their first turn of a match (not the
  tutorial match) the HUD's emote button breathes and a toast says how to send one (tap the emote button, D-pad down,
  or click it or press T). Opening the panel marks every new emote seen and stops the breathing.
- A destroyed player spectating can still send stickers: the battle dock (and its emote button) hides, so T, D-pad
  down or the spectate strip's `emote_button` (when authored) open the panel, and the sticker pops over their wreck.
- Bots send stickers too, on a big hit, a big hit taken, a miss, their own wreck and a win (`BotService`,
  `BotConfig.Emotes`), through `StickerService:SendAsBot`, so they look and sound the same as a player's.
- In the sticker panel, hovering a sticker grows and lightens its tile and pops and tilts its emoji with the hover
  sound; a press squashes it; sending bounces the emoji before the panel closes. All stickers dim during the
  cooldown.
- A sent sticker plays its own sound and its emoji effect above the sender's tank: the `vfx` template from
  `ReplicatedStorage.Assets.Emojis` is cloned onto the hull and scaled so the emoji is `Pop.Size` pixels at the
  current zoom.
- The emoji emitter fires one particle that lives for `ShowSeconds`: it pops in past full size (`Pop.Overshoot`),
  rises `Pop.FloatSizes` of its height and fades out over `Pop.FadeSeconds`. Every other emitter (the glow) plays as
  authored until the fade starts.
- Weapon art and sounds are preloaded so no weapon hitches on its first shot (`PreloadController`): every weapon in any
  tank's hand (yours or an enemy's) is fetched the moment it is dealt, and the rest of `Assets` (weapon models, shell,
  impact and weapon effects, explosion styles, emojis) and every sound load in small background batches a few seconds
  after the loading screen. Picking a draft card also selects that weapon.
- Effect textures and sticker images are preloaded when the client starts, because a particle emitted before its
  texture loads shows nothing. A sticker without an effect falls back to its flat image. The sheets are fetched through
  image instances: bare ids did not reliably load, and stickers showed blurry on first sight.
- Every screen's art (each PlayerGui ScreenGui) is fetched first in `PreloadController`'s background batches, before
  the tanks and weapons, so a panel opened for the first time shows sharp art rather than a blurry first frame.
- The GAME tab's Stickers switch hides other players' stickers and their sounds. Sticker sounds play at
  `StickerConfig.Pop.Volume` x Emoji Volume.

### Camera

During a match the camera shakes on every blast (more for bigger blasts), kicks on each shot and lunges on a kill
(`Fx/FxCamera`). The arena camera is posed in a bound render step so the shake, bound after it, is never overwritten.

Every match opens zoomed out on the whole map, once its ground has arrived. The widest view is capped at 400 studs
tall on the base map, and the cap grows with a wider map, so even a 4v4's 1000 studs fit on screen.
The view never goes past the map's ends, below the floor or above the widest view's top (the backdrop art fills
exactly that): zooming out further showed the map's end walls and the art's edges. While the player aims, the camera leans up and sideways (it never zooms for it: that made aiming
hard) to take in as much of the aim guide as fits with their tank above the HUD (`ArenaContext.aimBounds`, set by `AimGuide`). Map object labels are drawn at 0.6 of the authored `FieldLabel` (`FieldController` `LABEL_SCALE`).
The view can be dragged around the map (`ArenaCamera.Pan`, from `ArenaInput`): one finger or the left button when the
player is not aiming, the right button at any time, two fingers (which pinch-zoom as well), and on a gamepad the right
stick when it is not aiming (off your turn, or while the stick is held in, R3). The drag is an offset on
what the camera follows, kept inside the map edges, and is dropped when a shell flies or lands, a weapon frames its own
shot, or a new turn starts, so the action is never left off screen.

## Results

`ResultsController` runs the end of a round, after `RoundResult`.

Defeat: a lost round has no splash. For 1.8 s the final blast and your tank's death play out while the world drains
to grey (a `ColorCorrectionEffect` that stays until the lobby), then the results card comes in with the lose sound.

The result waits for a K.O. on screen (`QuipController:SplashLeft`): the last kill ends the round at once, and its
splash plays out before any of this starts.

Victory:

- The Round Won splash (`Arena/View/ResultSplash`) plays the win sound as it opens: the ribbon slams down and
  breathes, the level badge pops, and the XP bar rises and fills; a level-up bumps the badge.
- The arena turns into a victory scene (`Arena/View/VictoryStage`) behind the doors. `ResultsConfig.Stage.CloseDelay`
  after the win the doors shut and the logo pops. Behind them the battlefield's tanks, aim guide, field objects,
  shell effects and planted scenery are lifted out, the map's ground is rebuilt flat at the terrain's average height,
  and the `Assets/VictoryStage` layout is placed on it under the map's own sky and backdrop: your tank (and
  teammates) on the left facing right, the enemies on the right as wrecks, each with a name card (avatar, name,
  level; blue for your side, red for enemies) and fireworks behind. A side with more tanks than authored slots
  carries on outward at its last two slots' spacing; the wide shot then pulls back until every tank fits, and the
  name cards shrink with the tanks so they never overlap.
- The doors open once the rebuilt ground and the avatars have loaded (`TransitionConfig.MaxLoadSeconds` at most) on a
  close shot of the winner. The banner's gold sunburst grows in and turns, its three stars pop in once the ribbon
  lands, and a shine sweeps across VICTORY! every couple of seconds (`Arena/View/VictoryBanner`).
- The camera pulls back to the wide shot over `PushSeconds` and keeps creeping in; the winners hop and wave their
  barrels, confetti falls and rockets trail up to each firework. The cards pop in once `CardsAt` of the pull-back
  has played.
- The HUD and edge arrows stay hidden, and the scene stays up behind the results card until the lobby. After
  `ResultsConfig.Stage.Seconds` the name cards go and the ribbon lifts away, crossfading into the results card.
  Without an arena the card shows straight away.

The results card (the authored `MatchResults`; nothing on it is built from code):

- The shade fades in, the ribbon drops in, the panel rises and pops, the three reward tiles (Medals, tank XP, player
  XP) pop and count up one after another, then the standings rows pop in one by one.
- The ribbon text comes from `ResultsConfig` by outcome (Won, Lost, Draw, Abandoned) and its art from the banner's
  `WonImage` / `LostImage`; in team mode `winnerTeam` and `team` decide Won or Lost.
- Standings come from the latest `MatchStats` rows (requested again on show): the winners first, then kills, then
  damage, each with a headshot. Team 2 rows use the enemy art, and your own row gets a white outline.
- The card shows only results: rewards, standings and the mode line (the mode and the top award). The XP fill plays
  on the Round Won splash, and a level-up waits for the lobby.

The choice:

- The report card sits left of centre with one slot on its right. While the card shows on its own
  (`RoundConfig.Phases.Ending`, 5 s) the slot holds the DOUBLE IT offer when the match paid enough Medals; then the
  PLAY AGAIN? panel takes its place. Choosing alone (no other player on the result screen) the offer moves into the
  panel, where the player list would be, and stays for its whole window; with others it makes way for the list.
- PLAY AGAIN? (`RematchService`, the same everywhere: lobby servers, Studio and match servers) lists everyone still on
  the result screen, one row each (`Arena/Results/PlayerChips`): headshot, name, a crown on a party leader, and
  READY! (green check), DECIDING with animated dots (amber badge) or LEAVING (red cross). Your own group comes first,
  each party's members under their leader; "+n BOTS" says how many seats bots will fill. The list scrolls past about
  six rows.
- Under it, the bar: WAITING FOR PLAYERS... until everyone's buttons have shown, then CHOOSE · n (or WAITING FOR
  PLAYERS · n once you are in), draining over each player's own `RematchConfig.ChoiceSeconds`, counted from when
  their buttons appeared (`RematchSeen`), so a long victory scene never eats into the winner's time.
- One row of buttons, centred: a blue LOBBY and a green PLAY AGAIN n/m (RETRY on a lost Daily Challenge or campaign
  stage). Pressed, PLAY AGAIN greys and reads READY! n/m. A party member's PLAY AGAIN reads LEADER DECIDES: the
  leader's press readies the whole party, the leader's LOBBY takes undecided members along, and a member's own LOBBY
  leaves alone (the party splits).
- When it is settled the buttons give way to GET READY! (a rematch), BACK TO THE LOBBY or NOBODY ELSE STAYED (the
  lone stayer of a real match goes back through the queue), and the doors close. A rematch keeps them shut through
  the switch (`TransitionController:HoldShut`) until the new arena opens them.
- Anyone who has not chosen when their time runs out goes to the lobby; a bot takes their seat.
- Then the players staying vote on the ground (`MatchVote`, real matches only: custom games keep the host's map,
  practice restarts as it was), and the rematch starts in place: the same seats, the same bots.
- The first match hides PLAY AGAIN; LOBBY stays. With no rematch to fill the card, it shows REWARD WAITING! over the
  Supply Drop's star crate and glow (`choice/tutorial_next`, popping in): the level-up reward the lobby guide opens
  first. The Roblox player list stays hidden until the arena is left (`PlayerListController`).

## Gamepad and console

`Core/System/InputMode` follows `UserInputService.PreferredInput` ("Gamepad", "Touch" or "Keyboard"), so a pad picked
up on a PC, or a keyboard plugged into a console, switches every prompt with it. Hints, the reveal's TAP / CLICK /
PRESS A wording and the guide hand (pointer, finger, or none on a gamepad) all read it.

In battle (`Arena/View/ArenaInput`):

| Input | Does |
|---|---|
| Left stick | Drives (pushed past 0.45 it sends -1 or 1, all the server takes) |
| Right stick | Aims: left and right turn the barrel, up and down set power, both analog; letting go sends where the aim settled |
| D-pad left / right | Nudge the angle |
| A | Fire |
| LB / RB | Switch weapon |
| LT / RT | Zoom out / in |
| Y | Weapon grid |
| X | Scoreboard |
| D-pad down | Stickers |

Start (the Roblox menu) and D-pad up (TopbarPlus's top bar) are left alone. While a menu holds the pad's selection,
the sticks and buttons stand aside.

Menus (`Core/System/GamepadController`):

- On a gamepad something is always selected. A shown modal keeps the selection inside it (weapon grid, stickers,
  scoreboard, weapon hand, results, leave confirm, party invite and leave popups, Streak Save, and the reward reveal:
  the wheel's hub or a face-down card, nothing while it waits for a tap, when A taps). An open lobby panel does the
  same (`LobbyPanels.CurrentRoot`), and the idle lobby comes back to PLAY.
- B closes the top modal or the open panel, or leaves a queue search (`QueueController:CancelSearch`). The top bar
  keeps B while one of its icons is selected.
- The lobby guide selects the button it rings, so its pad hints say "Press A on ...".
- Buttons react to selection as to hover (`UiMotion`), garage cards pick on A, and settings volume bars are
  selectable and slide with the D-pad. Full-screen click catchers (the focus shade, the weapon grid dismiss, the
  leave-confirm shade, the header's scoreboard hit) are not selectable.
- The selection highlight is the gold frame `StarterGui.GamepadSelection.highlight`.
- LB and RB flip the open panel's tabs (Shop, Garage, Quests, Party, Leaderboards, Settings) or pages (Level Rewards):
  each panel registers a `tabs` stepper with `LobbyPanels.Register`, the bumpers call `LobbyPanels.StepTabs`, which
  walks its tabs left to right skipping hidden ones, and `GamepadController` binds the bumpers only while a panel is
  open, so in battle they still switch weapons.
- View/Select (Share or the touchpad on PlayStation) turns Roblox's virtual cursor on or off
  (`GamepadService:EnableGamepadCursor`), starting on the selected button. While it is on the selection is left alone;
  it turns itself off in battle unless a modal is up, since the stick aims there, and Roblox turns it off when the
  player picks up the mouse or touches the screen. It needs `StarterGui.VirtualCursorMode = Enabled`, set in Studio
  (scripts cannot set it).
- In a match the right stick aims; off your turn, or held in (R3), it pans the view round the map instead.
- The right stick turns the garage's 3D showcase (`WeaponRangeController`, 220 degrees a second at full tilt); it
  eases back like a dragged one when let go.

Button glyphs: any ImageLabel with a `PadKey` attribute (a KeyCode name such as `ButtonA`) shows that button's Xbox or
PlayStation icon (`UserInputService:GetImageForKeyCode`, repainted when a different pad connects), only while the
player is on a gamepad. The match HUD has them on FIRE (A), the weapon button (LB and RB) and the sticker button
(D-pad down); Y still opens the weapon grid. Only buttons that really answer a pad button get one:
- B (`pad_glyph`, top-left corner of the button) on the close button of every `LobbyPanels` panel, the Searching
  cancel button, the match scoreboard and the sticker panel. Collection, Mastery, Odds and DupePick have none, since B
  does not close them.
- LB/RB (`pad_glyph_left` / `pad_glyph_right`, siblings of the tab row) at the ends of the Shop, Garage, Quests,
  Party, Leaderboards, Settings and Play tab rows. Play and Quests have them as small badges on the bottom corners of
  their tab pill, since the header has no room either side. Level Rewards has them above its page arrows.
- View on the Settings Game tab's CURSOR MODE row (`controls_row`, attribute `GamepadOnly`, so it shows only on a pad).
- The reward reveal's preview button has X.

Roblox's chat bubbles over players are drawn at a fixed pixel size, so `Core/Ui/ChatBubbleFitController` shrinks
`BubbleChatConfiguration.TextSize` with the screen (`ScreenFit`, never below 11) and keeps at most 2 bubbles per head on
a small screen; the authored values (20, 3) apply on a full-size one.

Console (`GuiService:IsTenFootInterface()`): `Core/Admin/ConsoleController` turns the chat window and chat bar off,
as Roblox's console guidelines ask, and pads the lobby and match HUD roots (`LobbyHud/HUD_3`, `MatchHud/HUD_1`) 3% in
from every edge, so a TV that crops its edges loses nothing. Panels and popups are already inset. PC and phone layouts
are untouched.

## Admin tools

Admins (`GameConfig.Admins`; everyone in Studio while `AllowInStudio` is on) get the admin panel
(`Core/Admin/AdminPanelController`) and chat commands (`CommandService`, re-checked on the server; `/help` lists
them). Most commands act on the admin's own save or tank.

Testers (`GameConfig.Testers`, by UserId) get only the commands listed there, for testing weapons and replaying the
tutorial: `/reset` (`/wipe`), `/unlockweapons`, `/unlockskins`,
`/lockweapons`, `/weapons`, `/xp`, `/level`, `/testrange`, `/respawn`, `/endtest`, `/maps`, `/map` and `/help`. They
act on the tester's own save only (naming another player is refused); `/map` still pins the map for the whole server.
They get a "Tester commands ON" toast on joining, and no admin panel.

| Command | Does |
|---|---|
| `/currency n`, `/setcurrency n` | Add or set Medals |
| `/reset [name\|all confirm]` (`/wipe`) | Reset your save, a named player's, or everyone's here; the player is kicked to rejoin fresh |
| `/unlockweapons [name]` | Unlock every weapon for good (into `OwnedWeapons`) on your save, or on a named player's here (they are told) |
| `/unlockskins [name]` | Unlock every skin, explosion and sticker for good, on your save or a named player's here (they are told) |
| `/lockweapons [name]` | Take back every weapon owned outside the level road (bought, won or unlocked by command), on your save or a named player's |
| `/maps`, `/map name\|number\|random` | List maps, pin one for this server, or unpin ([MAPS.md](MAPS.md#how-a-map-is-picked)) |
| `/damage n`, `/heal [n]`, `/armor n`, `/fuel n` | Change your own tank in the current match (damage hits armor first; health stops at 1) |
| `/weapons [n]` | n of every limited weapon, unlocked for the match |
| `/win` | Destroy every enemy tank, so the round ends through the normal path |
| `/ko` | Knock out the nearest enemy with a real blast from your tank (`TurnService:KnockOut`): the wreck's boom and the K.O. splash play, and the round ends if it was the last one |
| `/item id\|all [n]`, `/clearitems` | Add reward items, or empty `Items` |
| `/keys n`, `/boost [minutes]`, `/xpboost [minutes]` | Grant keys, or a Medal or XP boost (default 10 minutes) |
| `/xp n`, `/level n` | Add account XP, or go to a level: up plays the level-ups (the lobby's LEVEL N! and road), down only sets the XP |
| `/unclaim` | Makes every free and VIP level road reward claimable again |
| `/starter` | Replay the starter rolls |
| `/firstmatch` | Replay the first match |
| `/botmatch [ffa\|1v1\|2v2\|3v3\|4v4\|5v5]` | From the lobby: a full match of that mode (2v2 by default) with bots in every other seat, played as a custom game (no rewards), to see a mode's HUD |
| `/quests complete\|claim\|reset [daily\|beginner]` | Finish, claim or restart the quest boards |
| `/party show [n]\|fake [n]\|fill\|invite\|busy\|takelead\|clear` | Simulated lobby players for party testing (below); `show` adds them and fills your party in one go, so the lobby lineup appears |
| `/lineup` | Toggles the lobby's tank and avatar markers (yours and `PartySlots`) and prints where each stands, measured from your tank as the camera sees it, to the server log |
| `/lootbox on\|off\|auto [name]` | Force the paid random item policy ([MONETIZATION.md](MONETIZATION.md#policy-compliance-randomness)) |
| `/streaklost [n] [reset]` | Offer a Streak Save for a lost streak |
| `/perfect` | Preview the perfect-shot crosshair (`AdminPreview { kind = "perfect" }`, on the nearest opponent or your own tank) |
| `/testrange` | From the lobby: a duel against a Target Dummy (`BotConfig.TestRange`, 300 health) that never shoots and passes its turn at once. Every weapon (War weapons too) is refilled to 9 shots each of your turns, turns last 120 s, no weapon hands are dealt, the round never ends on its own and you are never dropped for idling |
| `/respawn [me]` | In a test range: brings the dummy (or your own tank) back at full health and armor, moved to solid ground if it fell into the void |
| `/endtest` | Closes the test range |
| `/airdrop [weapon\|health\|armor] [weaponId]` | Drops an airdrop crate into your match now: random contents, the kind given, or a Weapon crate holding that weapon ([WEAPONS.md](WEAPONS.md#airdrops)) |
| `/spectate name`, `/unspectate` | Watch the match a player here is in (a partial user or display name works), the camera following their tank; `/unspectate` goes back to the lobby. Admins skip every `SpectateConfig` limit but are never participants. The admin panel's PLAYERS (SPECTATE) list shows everyone's state (lobby, or mode, alive/dead and match id) with a SPECTATE button per player in a match, and a Stop Watching button |
| `/suddendeath` | Starts Sudden Death in your match now, whatever the round: the banner plays, armor is stripped and hits deal double (`RoundConfig.SuddenDeath`; works in a test range too) |
| `/supply [add n\|match n\|fill\|all\|lock [seconds]\|unlock\|reroll\|reset]` | The lobby Supply Drop: alone it shows the set, earned, opened, Medals toward the next prize and the recharge left. `add n` fills the bar by n Medals (animates like a payout in this server), `match n` replays a lobby return after a match elsewhere that paid n (the coins burst and fly into the drop), `fill` fills the next prize, `all` fills all three, `lock` starts the recharge (3 h, or the given seconds), `unlock` ends it, `reroll` rolls new prizes, `reset` starts a fresh set |
| `/errors [clear]` | Script errors this server has seen, its own and its players' clients' (`ErrorReportService`): the list goes to the server log (F9, Server tab), a count to the admin |

Party testing: `/party fake [n]` adds simulated lobby players (real accounts, so headshots load) who answer invites
after a moment (70% accept, 15% decline, 15% never answer, so the expiry notice shows). They can be kicked or made
leader (you then see the panel as a member; `/party takelead` takes it back). `/party fill` fills your party,
`/party invite` has one invite you, `/party busy` puts one in a match and `/party clear` removes them. Matchmaking
never sees them (`PartyService:GetGroup` returns real players only). The admin panel has buttons for these.

Client errors reach the server through `Core/System/ErrorReporterController` (`ClientError`, each distinct error
once, at most 25 a session).
