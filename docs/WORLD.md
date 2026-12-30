# World

The contract between the place in Studio and the code: every authored instance name that code looks up. What each
screen does is in [UI.md](UI.md); how it looks is in [UI_STYLE.md](UI_STYLE.md).

## Rules

- Code looks up only the names on this page. Renaming one breaks the code that binds it; most controllers warn which
  part is missing.
- Never hard-code a Workspace path in code: lobby paths resolve through `Shared/Util/Match/Maps`. The one exception
  is `LoadingHandler`, which runs before the framework and looks up `Workspace.Lobby.CameraView` directly.
- The battlefield is not authored. `ArenaController` builds the terrain and tanks on each client from the `ArenaState`
  packet, so there is no arena model to maintain.
- Everything here lives in the place file, not under `src/`. Argon keeps unknown instances in
  `ReplicatedStorage.Assets` and `ReplicatedFirst` (`$keepUnknowns`), so they can be authored next to synced code.

## Workspace

| Path | Type | Read by | Notes |
|---|---|---|---|
| `Lobby` | Folder | `Maps` | The lobby model. Required |
| `Lobby/CameraView` | Part | `LobbyCameraController`, `LobbyViewService` | Invisible, anchored marker the lobby camera sits on, looking along its front face. Players have no character (`CharacterAutoLoads` off), so it is also every player's `ReplicationFocus` for streaming. Required |
| `Lobby/PlayerTank` | Part | `LobbyTankController` | Where the player's tank stands, framed by `CameraView`. Bottom face = the ground; +X (front face) = the way the cannon points; `Size.X` (14) = the track length. Hidden at runtime |
| `Lobby/PlayerAvatar` | Part | `LobbyAvatarController` | Where your avatar stands: on the grass right of the tank and a little toward the camera, clear of PLAY and the party card. Bottom face = the ground; front face (-Z) = the way the avatar looks (toward the camera, turned a little toward the tank). Hidden at runtime |
| `Lobby/PartySlots` | Folder | `LobbyPartyController` | Where your party members stand, Fortnite-style, in a V either side of your tank: `Slot1` (near left), `Slot2` (near right), `Slot3` (further left and well back, so it shows above `Slot1`); one per other member of a `PartyConfig.MaxSize` party. Party tanks are 12 studs long, close to your 14. A slot's `NameplateLift` attribute (studs) raises its member's nameplate; `Slot3` uses 4 so its name clears `Slot1`'s. Each slot is a tank footprint like `PlayerTank` (bottom face = ground, +X = cannon, `Size.X` = track length) with an `Avatar` child Part in front of the tank, placed like `PlayerAvatar`. `Nameplate` (BillboardGui) is the template cloned over each member's head: `plate/name_text` (ComicBlue TextStyle), `plate/level_badge` (the HUD's level star; its `Gap` attribute is the space left of the name) and `crown` for the leader. Members keep their slot while they stay. `/lineup` shows the markers. Hidden at runtime. Optional |
| `Lobby/WeaponRange` | Model | `WeaponRangeController` | The weapon preview range ([below](#weapon-range)). Optional: without it the Weapons panel keeps its spinning showcase |
| `WeaponRangeView` | Folder | | Created by the client while the range shows. Never authored |
| `ArenaView` | Folder | | Created by each client during a match; `ArenaView/Field` holds the field objects. Never authored |
| `ArenaFx` | Folder | `ProjectileFxController` | Created by the client for shot and blast effects. Never authored |
| `ArenaScenery` | Folder | `ArenaSceneryController` | The map's sky, backdrop, plants, animals and buried decoration, built per match. Never authored ([MAPS.md](MAPS.md)) |

Other Workspace folders (`On Map Vfx`, `LobbyBaseplate`) are Studio work areas that no code reads. `On Map Vfx`
holds the sources of `Assets.FieldFx`. The old preview areas (`MapPreviews`, `MapPreviewCur`, `GroundPreview`,
`PreviewArenaCode`, `VfxMaps`) and loose test models were deleted, since everything in Workspace replicates to every
player.

### Weapon range

`Lobby/WeaponRange` is a floating meadow island 120 studs above the lobby's ground and 1,500 studs out past its far
edge (-Z), clear of anything the lobby grows into, so the range window only ever shows the range, its island and its
painted backdrop.

- Its `ModelStreamingMode` is Persistent: it is far from where players stand, so streaming would otherwise never send
  it.
- Move it as one piece (it carries a `Lifted` attribute). The range is drawn along world +X with the camera on its +Z
  side, like the arena, so keep it unrotated.
- Keep everything clear of the strip itself (x 720..904, z -2027..-2017, y 121..141), which code draws and digs.
- Code builds the strip, your tank and the dummy in `Workspace/WeaponRangeView`.

| Part | Notes |
|---|---|
| `Stage` | Invisible marker of the dirt strip. Its centre is the middle of the drawn strip (`WeaponRangeConfig.DrawFrom`..`DrawTo`) at ground level (`GroundHeight`), and `Size.X` (184) matches the strip's length. It sits at (812, 141, -2022), on top of the island, so the strip's layered dirt shows like a match's ground |
| `CameraView` | Invisible marker whose look direction (straight along -Z, pitched slightly down) the range camera keeps; distance and centre are fitted to each shot. Attribute `CameraFov` is the field of view while the range shows |
| `Scenery/Island` | A `Cliff` under the plateau (x 642..978, y 101..121), flush with the strip's front at z -2017 and in the strip's deepest stratum colour, so the ground reads as one cross-section. It shows only when a deep-digging weapon frames low, and casts no shadow onto the lobby below |
| `Scenery/Plateau` | The grass bank behind the strip, level with its top at y 140.9. `ShoulderLeft` / `ShoulderRight` carry the strip's Meadow look (strata, grass lip, scallops, tufts) on out to x 675 and 949, so a far-zoomed shot never frames the island's ends; `EndBankLeft` / `EndBankRight` are rounded banks easing down onto the island at x 656..675 and 949..964. The big pieces cast no shadow |
| `Scenery/Props` | `TargetBoard` behind the dummy, `WindFlag`, `RangeMarkers` every 10 studs along the strip's back edge, `Bunting` on two striped poles behind the shooter's side, `BackHedge` along the plateau's back edge (x 660..968), and copies of the lobby's sandbags, crates, barrels, hedgehogs and palms |
| `Scenery/Backdrop` | A 480 x 268 stud board at z -2100, centred at (830, 146.5) (a little right of the strip, because the range window sits right of the screen's middle), facing the range camera. Its unlit `Art` SurfaceGui is laid out like the match's Sunny Meadow backdrop: the sky, four far-hill tiles and eight hill tiles at their source rectangles in a 3344 x 1882 `FixedSize` canvas |

## Workspace attributes

| Attribute | Type | Purpose |
|---|---|---|
| `LobbyOrigin` | Vector3 | Reference point of the lobby. Only `Maps.Validate` reads it, and nothing calls that. Not set in the place |
| `ArenaOrigin` | Vector3 | World position of the battlefield's bottom-left corner, in the X/Y plane at Z = 0 (`Maps.Origin("Arena")`). Not set in the place, so the arena uses the default (0, 300, 0). Keep it far from the lobby and any other geometry |
| `LogLevelServer`, `LogLevelClient`, `LogLevel_<Tag>` | string | Logging thresholds (`Shared/Util/Core/Log`) |
| `StudioAutoRound` | boolean | `false` turns `StudioConfig.AutoRound` off ([BALANCE.md](BALANCE.md#studio-testing-studioconfig)) |
| `EventPreview` | boolean | In Studio only, `true` makes `EventController` show a sample event, to preview `LobbyEvent` |

## Tags

| Tag | On | Read by |
|---|---|---|
| `TankZone` | A Part with attribute `ZoneKind = "Queue"` | `MatchmakingService` (server) and `QueueZoneController` (client). Standing in the part joins the queue; leaving it leaves the queue |

## ReplicatedStorage.Assets

| Asset | Type | Read by | Contents |
|---|---|---|---|
| `AimRing` | Frame | `Arena/View/AimGuide` | Only its `readout` TextLabel is cloned: the "power · angle" under the player's tank while aiming. Its other children are not read |
| `EdgeArrow` | TextLabel | `Arena/View/TankViews` | Cloned once per other tank onto the match ScreenGui: an off-screen tank's name on the screen edge. Scale size (0.13 x 0.03), TextScaled with a UITextSizeConstraint (9-20) so it stays small on a phone, ink UIStroke, no background; code sets its colour, side anchor and alignment. `Gap` attribute = space between stacked names (share of screen height) |
| `TankTag` | BillboardGui | `Arena/View/TankViews` | Cloned over every tank: `tag` (with a UIScale) holds `turn_marker`, `player_name`, then `armor_bar` and `health_bar`, each with `*_track`, a red `*_chip`, `*_fill` and a `*_text` reading now/max |
| `TankDamage` | Attachment | `Arena/View/TankViews` | Cloned onto every tank's hull. Its `Smoke` emitter runs below half health, and every other emitter (`Fire`, `Embers`) joins it below a quarter. All are authored disabled |
| `QuipBubble` | BillboardGui | `QuipController` | Cloned over a tank for its quips: `Body` (with a `Pop` UIScale, a `Tail` and a `Seam`) holds `Text`. Its height sets how far above the tag it sits |
| `Emojis` | Folder | `StickerController` | One sticker effect per `StickerConfig` `vfx` name: a hidden Part whose Attachment carries `em` (the emoji) and `glo` (the glow) emitters, authored disabled |
| `PerfectShot` | BillboardGui | `FxLabels.Perfect` | The perfect-shot crosshair: the `PerfectRing` ring and the filled `PerfectLock` flash |
| `XpGain` | Frame | `Core/Ui/XpPop` | The "+N XP" pop with the `XpUp` icon |
| `TankModels` | Folder | `Arena/View/TankModel` | One tank Model per `SkinConfig` id ([below](#tank-models)) |
| `WeaponModels` | Folder | `Arena/Fx/FxShells` | One projectile Model per `WeaponConfig` id ([below](#weapon-models-and-effects)) |
| `ShellFx`, `ImpactFx`, `ExplosionFx`, `WeaponFx` | Folders | `Arena/Fx/FxShells`, `FxVfx` | Authored flight, impact, explosion and weapon effects ([below](#weapon-models-and-effects)) |
| `Animals` | Folder | `SceneryAnimals` | The animals that stand behind the tanks and get flung by blasts |
| `FieldFx` | Folder | `FieldController` | One Part per field object kind ([below](#field-objects)) |
| `FieldLabel` | BillboardGui | `FieldController` | Cloned over every field object (both Warp Gates): `name_text`, white with an `Outline` UIStroke that code tints to the object's colour, showing its `FieldConfig` `short` name. AlwaysOnTop, 120 x 26 px scaled to the screen |
| `TutorialFlag` | Model | `FirstMatchController` | The flag on the first match's hilltop at `FirstMatchConfig.DriveSpot` |
| `VictoryStage` | Model | `Arena/View/VictoryStage` | The won-round layout ([below](#victory-stage)) |
| `TeleportScreen` | ScreenGui | `TeleportScreenController` | The teleport screen ([below](#teleport-screen)) |

### Tank models

`Assets/TankModels/<SkinId>` is one Model per skin, named by the id. Every MeshPart in it is `RenderFidelity = Precise`:
the arena camera starts far out and zooms in, and on `Automatic` the small wheel meshes swapped detail levels and
popped in and out. `PreloadController` fetches the skins of every tank in a match as soon as `ArenaState` arrives.

- Its pivot is the bottom centre of the tracks, with +X pointing the way the cannon points. Parts are anchored with no
  collision.
- `Arena/View/TankModel` rigs it by part name:
  - `HeadCannon` is the joint the cannon pitches about; it and its descendants (`Cannon` ...) aim.
  - An Attachment `Muzzle` inside `Cannon` marks the barrel's opening, where shots and the muzzle flash are drawn from.
    Without it, the far end of the `Cannon` part's long axis is used.
  - `LeftWheel` / `RightWheel` (and their other non-numbered children) are the tracks; parts named `*Wheel<n>` are the
    road wheels that spin. Everything else is the body.
- The paid skins' extras are found by part name too (`SkinFlairConfig`):

| Skin | Parts |
|---|---|
| Pirate | `Bodyacc2` (the flag) |
| Pixel | `Accent` (neon pixel tiles on the hull sides) |
| Arcade | `Screen` (under `Head`, both turret sides) and the `*Neon` strips |
| Dragon | `MouthLower` and `MouthUpper` (the jaws, under `Cannon`; the `Muzzle` sits between them), `LeftWing`, `RightWing`, `Tail` (a union) and `Ember` (vents on the back deck) |

### Weapon models and effects

- `WeaponModels/<WeaponId>` is flown by `Arena/Fx/FxShells` in place of the glowing shell. Its pivot is its centre
  with the front facing +Z (toward the arena camera). A `NoseAngle` attribute (degrees from +X to the nose) makes a
  pointed one fly nose-first; without it the model tumbles. A weapon with no model keeps the glowing shell.
- Variety picks its model in its kit: `Variety_Red`, `Variety_Yellow`, `Variety_Pink`, `Variety_Blue` (rigged balls with
  faces, pivot at the origin with no turn so the face is on +Z; the kit keeps it turned to the camera). `Variety` itself
  is the showcase model: the four on a ring 1.45 studs out, faces outward, so a spinning card shows each in turn.
- A `<WeaponId>_<kind>` model replaces it for that kind of projectile only: `SteelStampede_Skim` is the mini tank
  that charges along the ground (faces +X; turned round when it charges left), `Skybreaker_Marker` the drone fired as
  Skybreaker's marker (flies upright), `WarthogRun_Drop` the bomb Warthog Run drops.
- A weapon kit may also place a whole model in the arena (`FxKitArt.Prop`): the `WarthogRun` jet on its strafing run,
  the `Skybreaker` satellite overhead, the `SteelStampede` shell cracking open (its `Rotate` part is the lid) and two
  `SteelStampede_Skim` escorts. Kits can hold the arena camera on a spot for a moment with `FxCamera.Frame`.
- A part named `...Lv<n>` (for example `NeonLv3`) shows only once that weapon is upgraded to level n: in a match by
  the shooter's level, in the range preview and the Weapons panel by yours (`WeaponLevel.ShowParts`).
- `ShellFx/<WeaponId>` is a Model holding an invisible `Carrier` part the size of the authored projectile, with its
  flight `Trail`s and emitters. `FxShells` scales it to the shell, flies it along, and drops the code trail and sparks
  for that weapon. A kit authored pointing one way (Pop Shot's exhaust sits at the tail of an upright carrier) carries
  a `NoseAngle` attribute (90 for upright) and turns to fly nose-first; otherwise it is never turned.
- `ImpactFx/<WeaponId>` is a Folder of impact effect Models; one is picked per blast (a flavour or colour).
- `ExplosionFx/<ExplosionId>` is one Model per `ExplosionConfig` style. `Arena/Fx/FxVfx` plays it at the blast,
  replacing the code fireball, embers and glyphs for that style; a style with no Model keeps them. It leans
  `ExplosionConfig.CameraTilt` degrees toward the camera (a `CameraTilt` attribute on the model overrides it).
- `WeaponFx/<name>` is played by a kit at a moment of its own (`FxVfx.Effect` once, `FxVfx.Hold` / `Release` for an
  effect held on): `BunkerBusterEruption`, `SkybreakerBeam` and `WarthogFlare`.

Effect Models (all four folders) follow the VFX plugin's conventions:

- They are pivoted on the blast centre and built for a 40-stud radius; an `FxRadius` attribute on a Model overrides
  it.
- Emitters are authored disabled and use the plugin attributes `EmitDelay`, `EmitCount` and `EmitDuration`.
- A Model inside an effect with a `Start` and an `End` part is a mesh emitter (Frosty Fizzle's shockwave ring, Petal
  Pop's lotus, grass and debris). Each copy grows from Start's size, mesh scale and attachment positions to End's over
  `EffectDuration`, spins from `Part_RotSpeed_Start` to `Part_RotSpeed_End`, starts at a random turn between
  `MinInitRot` and `MaxInitRot`, and its decals fade in and out.
- Beams with `EffectDuration` are authored disabled and fade out over it, from their saved transparency divided by
  `Transparency_Scale_End`.
- The plugin's packed `*_Curve` attributes are not read.

### Field objects

`FieldFx` holds one Part per field object kind, named after it: `GravityOrb`, `ReboundBarrier`, `WarpGates`,
`WarpGatesExit` (the second gate), `PowerBubble2`, `PowerBubble3`, `BlastBubble`, `FrostBubble`, `RepairOrb`.

- The Part's `FxRadius` attribute is the radius the art was built at; the effect is scaled to the object's own radius
  times `FieldConfig.DrawScale` (clamped to 0.6x to 2.5x), so tune its size there.
- Emitters under a `startup` attachment burst as the object appears, and those under `ENd` as it is collected or
  expires (`EmitCount`, `EmitDelay`). Every other emitter loops while it is up.
- A kind with no Part gets the code fallback: a neon ball, or a translucent box for the Wind Tunnel (which has none).

### Victory stage

`VictoryStage` is placed in the arena itself, pivoted on the flattened ground at the map's middle. The sky, backdrop
and ground are the map's own.

- Tank slots `Left1`, `Left2`, `Right1`, `Right2`, `Right3`: invisible parts; your side on the left. A side with more tanks than slots carries on outward at its last two slots' spacing, and the closing shot pulls back (with smaller name cards) so all of them fit.
- `CameraStart` (the close opening shot on `Left1`) and `CameraView` (the wide shot it pulls back to).
- `Fireworks`, whose `Burst*` attachments carry `Spark` and `Flash` emitters (authored disabled; attribute `Burst` =
  particles per burst).
- `Rocket`: the template cloned to fly up to each burst (an invisible neon ball with a `Trail` and a `Fizz` emitter).
- `Confetti`: a sheet above the shot whose five coloured emitters are switched on at the reveal.

### Teleport screen

`Assets/TeleportScreen` (DisplayOrder 1000): `TeleportScreenController` hands a copy to
`TeleportService:SetTeleportGui`, with `content/Loading` reading JOINING YOUR MATCH... in a lobby or BACK TO THE
LOBBY... on a match server. It is a copy of the loading screen: the shut doors with `edge` and `rim` hidden, and
`content` with only `rays`, `GFX` (the logo) and the `Loading` label.

## ReplicatedFirst

| Path | Type | Purpose |
|---|---|---|
| `Loading` | ScreenGui, disabled | Cloned into PlayerGui by `LoadingHandler` during the join |

- `left_door` and `right_door` are copies of `MatchTransition/Transition`'s doors, shut, with their `edge` and `rim`
  hidden so the closed screen reads as one background; code shows them as the doors part.
- `content` holds `rays` (the Versus sunburst, faint, turning), `GFX` (the logo), `Bar` (a dark
  rounded track with `BarItself`, the green fill, and `Tank`, the side-on tank render riding the fill's edge),
  `Loading` (the stage and percent), `Tips` (rich text: a gold TIP, then the tip) and `skip` (hidden; TAP TO SKIP
  in white with the ink outline, under the tip, shown by code once the join can be skipped).
- Any part may be missing; without doors the screen fades instead.

## StarterGui

- One ScreenGui per screen, each with `ResetOnSpawn` off and one root frame. Prefixes give the group: `Match*` in a
  match, `Queue*` for matchmaking, `Lobby*` in the lobby.
- Keep the ScreenGuis enabled (except `GamepadSelection`): code shows and hides the root frame. A
  root marked "hidden in StarterGui" must stay `Visible = false` when saved; tick it only while editing.
- Hidden templates (a `*_row`, `*_card` or the first sample in a list) are cloned by code, and leftover samples are
  cleared.
- A headline label's drop shadow is a copy named `<label>_shadow` ([UI_STYLE.md](UI_STYLE.md#headline-style)); code
  that sets a label's text sets its shadow's too.
- `ProgressBar/barbkg` is one instance whose name contains a slash. Every reader looks it up by that literal name, so
  never split it into a `ProgressBar` frame holding a `barbkg`.
- A `badge` frame holding a `badge_text` label is a notification badge (`Core/Ui/Badge`,
  [UI.md](UI.md#badges-and-new-items)). It sits on the lobby HUD buttons and level plate, the Weapons panel tabs,
  cards and dock buttons, the Quests tabs, the Play menu's `tab_daily`, the Level Rewards nodes and the Profile's
  `collection_button`.

| ScreenGui | Root | DisplayOrder | Bound by |
|---|---|---|---|
| [`MatchHud`](#matchhud) | `HUD_1` | 10 | `ArenaHudController` |
| [`MatchWeaponGrid`](#matchweapongrid) | `Weapons_Bottom_frame` | 20 | `Arena/Hud/HudWeapons` |
| [`MatchWeaponRoll`](#matchweaponroll) | `Weapon_Rolling` | 20 | `DraftController` |
| [`MatchAirdropReward`](#matchairdropreward) | `Reward` | 21 | `AirdropRewardController` |
| [`MatchResults`](#matchresults) | `Results` | 50 | `ResultsController` |
| [`MatchVote`](#matchvote) | `Vote` | 50 | `Arena/Results/MapVote` |
| [`MatchLeaveConfirm`](#matchleaveconfirm) | `Confirm` | 40 | `Arena/Hud/HudConfirm` |
| [`MatchStickers`](#matchstickers) | `Stickers` | 20 | `StickerController` |
| `MatchScoreboard` | `Match_Stats` | 30 | `MatchStatsController` (M key or a header card) |
| [`MatchTransition`](#matchtransition) | `Transition` | 200 | `TransitionController` through `Arena/View/ScreenWipe` |
| [`MatchVersus`](#matchversus-and-matchdeathmatch) | `Tank_vs_Tank`, `Fighter_Bars` | 40 | `VersusController` |
| [`MatchDeathmatch`](#matchversus-and-matchdeathmatch) | `Deathmatch` | 40 | `VersusController` through `Arena/View/DeathmatchBanner` |
| [`MatchRoundWon`](#matchroundwon) | `Round_Won` | 40 | `ResultsController` |
| [`MatchTutorial`](#matchtutorial-and-lobbyguide) | `Hint` | 25 | `FirstMatchController` |
| [`MatchCombo`](#matchcombo) | `Combo` | 15 | `ComboController` |
| [`MatchKillFeed`](#matchkillfeed) | `Feed` | 30 | `QuipController` |
| [`MatchMapTitle`](#matchmaptitle) | `Map_Title` | 15 | `Arena/Fx/SceneryTitle` |
| [`MatchWaiting`](#matchwaiting) | `Waiting` | 40 | `MatchWaitingController` |
| [`QueueGameModes`](#queuegamemodes) | `Game_Modes` | 30 | `QueueController`, `PlayHereController`, `CampaignController` |
| [`QueueSearching`](#queuesearching) | `Searching_For_Players` | 30 | `QueueController` |
| [`LobbyHud`](#lobbyhud) | `HUD_3` | 0 | `LobbyHudController` and others |
| [`LobbyShop`](#lobbyshop) | `Shop` | 20 | `LobbyShopController` |
| [`LobbyWeapons`](#lobbyweapons) | `Weapons`, `highlight` | 20 | `WeaponsPanelController` |
| [`LobbyMastery`](#lobbymastery) | `Mastery` | 30 | `MasteryController` |
| [`LobbyCollection`](#lobbycollection) | `Collection` | 30 | `CollectionController` |
| [`LobbyDupePick`](#lobbydupepick) | `DupePick` | 30 | `DupePickController` |
| [`LobbyOdds`](#lobbyodds) | `Odds` | 35 | `OddsPanelController` |
| [`LobbyEvent`](#lobbyevent) | `Event` | 34 | `EventController` |
| [`LobbyLevelRewards`](#lobbylevelrewards) | `Level_Rewards` | 20 | `LevelRewardsController`, `LevelTrack` |
| [`LobbyStats`](#lobbystats) | `Stats_2` | 20 | `PlayerStatsController` (the Profile) |
| [`LobbyQuests`](#lobbyquests) | `Quests` | 20 | `QuestController` |
| [`LobbyTimeRewards`](#lobbytimerewards) | `Time_Rewards` | 20 | `GiftsController` |
| [`LobbySettings`](#lobbysettings) | `Settings` | 20 | `SettingsController` |
| [`LobbyWinStreaks`](#lobbywinstreaks) | `Win_Streaks` | 20 | `LeaderboardController` (Leaderboards) |
| [`LobbyInventory`](#lobbyinventory) | `Inventory` | 20 | `InventoryController` |
| [`LobbyParty`](#lobbyparty) | `Party`, `Invite`, `LeaveConfirm` | 22 | `PartyController` |
| [`LobbyReveal`](#lobbyreveal) | `Reveal` | 60 | `RewardRevealController` |
| [`LobbyStarterPack`](#lobbystarterpack) | `StarterPack` | 20 | `StarterPackPanelController` |
| [`LobbyVip`](#lobbyvip) | `Vip` | 20 | `VipPanelController` |
| [`LobbyChallenge`](#lobbychallenge) | `Offer` | 40 | `PlayHereController` |
| [`LobbyCampaign`](#lobbycampaign) | `StageResult` | 20 | `CampaignController` |
| [`StreakSave`](#streaksave) | `Backdrop` | 55 | `StreakSaveController` |
| [`LobbyCoinFly`](#lobbycoinfly) | | 40 | `Core/Ui/RewardFly` |
| [`LobbyGuide`](#matchtutorial-and-lobbyguide) | `Hint` | 32 (above the Play menu's 30, which it rings PLAY and DAILY in) | `LobbyGuideController` |
| [`Notifications`](#notifications) | `Toasts` | 100 | `NotificationController` |
| [`GamepadSelection`](#gamepadselection) | `highlight` | | `GamepadController` |

The unused screens (`MatchTeamHeader`, `MatchWeaponDraft`, `MatchRoundLost`, `QueueWaiting`, `LobbyTanks`) and the
designer's source kit `Iorus_full` were deleted; every ScreenGui left is bound by code.

### Match screens

#### MatchHud

Names `ArenaHudController` and its `Arena/Hud` helpers look up under `MatchHud/HUD_1`; renaming any breaks the HUD
(it warns which one is missing). `MatchHud` ignores the GUI inset.

| Path | Used for |
|---|---|
| `Container_Up/match_header/time_label/time_text`, `turn_text` | The timer (upper 13-59% of the plate) and whose turn it is below it (63-89%, one line, scaled to fit so a long name never wraps into the timer) |
| `Container_Up/match_header/Left1..Left5`, `Right1..Right5` | Player cards, each with `Portrait/Headshot` (holding the hidden `AvatarView`), `Portrait/dead_icon` (the KILLS skull art 118158497437578, hidden; shown once the player is destroyed), `PlayerName`, `HealthBar/Fill/Value` and `ArmorBar/Fill/Value` (the armor fill is the blue `ArmorBarFillBlue` art; the health fill is the white `HudBarFillWhite` art, tinted by side like the nameplates: `HudStyle.Palette.Me` yellow for you, `Ally` green for teammates, `Enemy` red for the rest, on the bar and `PlayerName`); each `Fill` has a `UIGradient` mask |
| `turn_callout` (directly under `HUD_1`) | Compact centred TextLabel (size 0.3 x 0.065) that pops up as each turn starts; `HudTop` moves it just under the timer on every device, whatever size the timer ended up; hidden by default, styled by `HudTop` |
| `Container_Up/match_header/time_label/alive_text` (and its `_shadow`) | "N LEFT" under the timer in the compact header |
| `Button_Container/settings_button` | The gear: opens Settings |
| `Container_Up`, `Button_Container`, `Wind_Container` | Carry the `TopFit` UIPadding that drops them below Roblox's top-bar buttons when needed. `match_header` gets a `TouchFit` UIScale (created by code when missing) that shrinks it to fit Roblox's free strip of the top bar |
| `Container_Bottom/Battle_HUD/fuel_bar` | The fuel bar, in one row between `drive_left` and `drive_right` at the bottom left, about the arrows' height (aspect 3.4): `back` (flat Ink, `UICorner` 0.18, no image) and `fill` inset in it (96.5% x 82%, white with the `level` UIGradient running yellow to orange, which code also masks to the fuel left), `fuel_label` (FUEL), `fuel_number` with its shadow, and `pad_glyph` (`PadKey` Thumbstick1, centred above the bar, shown only on a gamepad) |
| `Container_Bottom/Battle_HUD/drive_left`, `drive_right` | The square drive arrows either side of the fuel bar: copies of the power dial's arrows, hidden in the place, with a gold `drive_tint` UIGradient; `HudDock` shows them on every input. Each has a `key_hint` TextLabel (A / D, white with a scaled Ink stroke, in its outer top corner, hidden) that `HudDock` shows on mouse and keyboard only |
| `Container_Bottom/Battle_HUD/power_panel`, `angle_panel` | Aim dials, each with `left_button`, `right_button` and `value_box/value_text`. Touch only, like the drive arrows: on mouse and keyboard or a gamepad `HudDock` hides them, and the aim guide's readout shows the power and angle |
| `Wind_Container/wind_gauge` | Wind plate in the top-left corner under Roblox's buttons (anchor 0, 0 at X 0.015, Y 0.13; centred under the timer it hid too much of the battlefield), one row reading WIND 7 >>> (0.145 x 0.068 of the screen, aspect 4.2; the turn timer's stone plate art 140005557671242, 512 x 243, 9-sliced at `SliceCenter` 70, 52, 442, 191 so it widens without stretching its edges; its `ArtHeight` attribute 243 lets `HudWind` keep `SliceScale` at height / 243 on every screen; slides in from the left with the HUD; `Wind_Container` is full-screen with a `TopFit` UIPadding, so it drops below Roblox's top-bar buttons like the header): the pale `title` WIND on the left, the big white `value_box/value_text` (the box's art hidden) in the middle, and `chevrons` on the right holding `chevron_1..3` (`WindChevron` art, white so code tints it; `chevron_1` is nearest the number; code turns them 180° for a wind blowing left) |
| `continue_panel` | Hidden full-screen CONTINUE? moment (no card) shown while a Campaign or Daily stage waits on your choice after your tank is destroyed, i.e. while the `RespawnEndsAt` attribute is set (`HudContinue`): a dark `shade` (UIGradient, darker at top and bottom), the big `title_text` "CONTINUE?" (slams in), `hint_text` "YOUR TANK WAS DESTROYED" and `count_text` (Red preset for the last 3 s, a small punch each second), all in the headline style (white, Ink outline, each with an Ink `<name>_shadow` copy 4 px down), `timer_bar` (a thick outlined navy track) with `fill` (gold gradient with a `shine` stripe; drains with the countdown and turns red for the last 3 s), the red Robux `respawn_button` (a copy of `spectate/take_over_button`: `label_text` RESPAWN, `price_icon`, `price_text`), and the small `decline_button` "NO THANKS" |
| `spectate` | Hidden, frameless strip at the bottom shown once your tank is destroyed while the round is Active and at least two sides are still fighting, never once the round has ended (`HudSpectate`): `watching_text` ("SPECTATING · PLAYER2", whose turn it is; white headline with its Ink `watching_text_shadow`), `leave_button` on the right (asks LEAVE MATCH? first through `MatchLeaveConfirm`; a destroyed player is paid on the way out, without the quitter's cut), `emote_button` left of it (a copy of `Battle_HUD/icon_button` with its `pad_glyph`; opens the emote panel, `StickerController`), and left of that the hidden tabs `airdrop_tab` (green, AIRDROP; shown while the `AirdropCallReady` attribute is set) and `take_over_tab` (blue, TAKE OVER; shown while `CanTakeOver` is set). Pressing a tab pops its price group up above the strip (pressing it again closes it; one open at a time): `airdrop` (a copy of `take_over`): `title_text` "CALL IN AN AIRDROP?" (with its `title_text_shadow`), the red Robux `airdrop_button` (`price_icon`, `price_text` 5) and the green Medal `airdrop_medals_button` (`price_icon`, `price_text` 25); `take_over`: `title_text` "TAKE OVER YOUR BOT?" (with its shadow), the red Robux `take_over_button` (`price_icon` left, `price_text` 9) and the green Medal `take_over_medals_button` (the shop's coin icon, `price_text` 39). Watching a game you are not in (`WatchService`), the strip shows from the countdown until the round ends: `watching_text` reads "WATCHING · NAME", `emote_button` and the offer tabs are hidden, and `leave_button`'s `give_up_button_text` reads STOP WATCHING (no confirm; back to the lobby behind the doors). `follow_prev` / `follow_next` (two small arrow buttons either side of `watching_text`; not authored yet, code warns once) step the camera through the living tanks and back to following turns, for watchers and destroyed players alike; Q/E and the D-pad left/right do the same |
| `Container_Bottom/Battle_HUD/weapon_button` | `weapon_header`, then `selected_tile` (no background) with `weapon_icon` (crosshair ring tinted by code; hidden while `weapon_image`, the render, shows), `name_label`, `number_label` (ammo) and `level_pips/pip_1..pip_4` (`on` / `off`); `weapon_stats` (power panel art, shown on hover) whose `content` frame sits inside the art's border and holds `stats_name`, `stats_rarity`, `stats_blurb`, `stats_damage`, `stats_radius`, `stats_ammo` and their `*_label`s |
| `Container_Bottom/Battle_HUD/weapon_button/badge` | A copy of the lobby's badge, hidden: NEW after an airdrop weapon flies in (`AirdropRewardController`), cleared when the button is used or the match ends. A press on `weapon_button` opens the weapon grid (the INVENTORY button and the dock's health and armor bars were removed to keep the HUD simple) |
| `Button_Container/icon_button` | Opens the stickers; under the gear (LayoutOrder 2). `Battle_HUD` itself is the old dock plate, now `ImageTransparency` 1 so the bottom buttons float |
| `Container_Bottom/Battle_HUD/fire_plate/fire_button/fire_text` | FIRE: `fire_plate` is the grey stone, `fire_button` the red art over it, `fire_text` the label |
| `fire_button/pad_glyph`, `weapon_button/pad_glyph_left`, `pad_glyph_right`, `icon_button/pad_glyph` | Gamepad button icons: ImageLabels, hidden, ZIndex 50, in a corner of their button, with `PadKey` ButtonA, ButtonL1, ButtonR1 and DPadDown. `GamepadController` paints and shows them only on a gamepad. The lobby panels carry the same kind: `close/pad_glyph` (ButtonB) on each panel's close button, `pad_glyph_left`/`pad_glyph_right` (ButtonL1/ButtonR1) beside each tab row and on Level Rewards' `left_button`/`right_button` (raised to ZIndex 6 so the FREE card no longer covers them), and `Settings/background/settings_scroll/controls_row/pad_glyph` (ButtonSelect). See UI.md |

#### MatchWeaponGrid

- `Weapons` is a ScrollingFrame sized to fit between the POWER and ANGLE panels. Rows are cloned from the first, and
  `First_Row`'s tile count (4) sets the tiles per row.
- Each `Weapon_label` has a `weapon_icon` crosshair ring (hidden when its `weapon_image`, the render, shows), a `shine`
  frame whose UIGradient sweeps on hover, and `level_pips/pip_1..pip_4` in the bottom-right corner beside the damage,
  each with an `on` pill (white) and an `off` pill (faint white).
  The tile (about 3.2:1) has `name_label` and the ammo `number_label` on its top line and `damage_label` under them,
  in the tile's rarity colour toward white (`HudStyle.Inventory.DamageTint`):
  DMG and the weapon's top damage at your level (`WeaponLevel.DamageText`, "48 x6" for a multi-hit weapon).

#### MatchWeaponRoll

- `shade`: the full-screen dim the cards sit on.
- `Background` holds `Bk_icon` (the sunburst), `Cards_container/card_1..3` placed by hand (no layout, so code can lift
  a hovered card), and `Buttons_Container`.
- Each card: `card_stroke` (its outline; code turns it white and thicker on hover), `rarity_tint` (a UIGradient code
  sets from the rarity colour), `art` holding `rays`, `weapon_icon` (the render), `weapon_view` (a ViewportFrame for
  the 3D model when there is no render) and `crate_icon` (shown while the card rolls), then `name_text`, `rarity_text`
  (kept hidden), `tap_text`, and `damage_value`, `radius_value`, `ammo_value` over their labels.
- `Buttons_Container/all_background`, `reroll_background` and `reroll_robux_background` (in that LayoutOrder), each
  holding its `all_button` / `reroll_button` / `reroll_robux_button` with
  `cost_text` and a `currency_icon` whose art comes from the button's `MedalIcon` / `RobuxIcon` attribute.
- `title_plate` with `title_text` and `timer_text` (the seconds left), and `pick_prompt`.

#### MatchAirdropReward

The weapon an airdrop crate gives you, shown before it flies into the HUD's `weapon_button` (which then shows its
NEW `badge`). `Reward` is hidden in StarterGui:

- `shade`, then `card`, a copy of `MatchWeaponRoll`'s `card_1`: `art` holding `rays`, `weapon_icon` (the render),
  `weapon_view` (the 3D fallback) and `crate_icon` (both hidden), `name_text`, `rarity_text` (kept hidden),
  `rarity_tint`, and `damage_value`, `radius_value`, `ammo_value` over their labels, each with a `_shadow`.
- `title_text` NEW WEAPON! and `hint_text` ADDED TO YOUR WEAPONS (with a `Pulse` UIScale), each with a `_shadow`.

#### MatchResults

Laid out inside Roblox's safe area (`CoreUISafeInsets`, GUI inset on), so the card and its ribbon stay below the top
bar's buttons. `Results` holds:

- `shade` and `click_block` (both reaching 80 px up over the top bar, so the whole screen dims), and `banner` (attributes `WonImage`, `LostImage`) with `banner_text`.
- `panel`, in the Level Rewards palette (no art): a charcoal frame, `stitch` as the blue gradient body, and a red
  `header_bar` reading `report_text` "MATCH REPORT"; `info_frame` and `mode_frame` are navy bars (thin `Outline`
  UIStroke); every border is a thin ScaledSize stroke (about 2.5 px); `title` is a gold result badge at the bar's right
  end whose own text is hidden and whose child TextLabel shows the result (code writes it into both, "VICTORY!" /
  "DESTROYED", since the `banner` lifts away; "MATCH CANCELLED" fits); `rewards/reward_medals`, `reward_tank_xp`,
  `reward_player_xp` as navy tiles (each `icon`, `amount`,
  `label`; medals and player XP also a hidden `boost_tag`, "2X BOOST" in green when a boost multiplied it, a small
  tilted sticker in the tile's top-right corner, clear of the amount);
  the `info_frame` header; `standings` (a scrolling list that fits four rows, so a full FFA shows without scrolling)
  with the hidden `player_row` template (kept at its art's own 16:1 shape, since the column dividers are drawn into
  the art and it can't be 9-sliced; attribute
  `EnemyImage`: `place_text`, `player_icon`, `player_name`, `dmg_text`, `kills_text`, `deaths_text`, and a disabled
  `own_stroke` UIStroke lit on your own row); and `mode_frame/info_text`. The header sits right under the reward tiles.
- `choice`, the PLAY AGAIN? panel right of the card (hidden until the choice comes up, `Phases.Ending` after the
  card), styled like the card with its own red `header_bar`: `players`, a ScrollingFrame whose canvas code fits to
  its rows, holding the hidden `player_chip` row template (seat art; `avatar`, `crown`, `name_text` and `status_text`
  with `_shadow` copies, `status_text` attributes `InColor`, `OutColor`, `DecidingColor`; a `status` badge with
  attributes `InImage`, `OutImage`, `WaitImage`) and the hidden `bots` row (`bots_text`); `timer_bar` (`fill`,
  `timer_text` and shadow); and `buttons`, one centred row of `lobby_button` (blue art, `lobby_text`) and
  `play_button` (green art, `play_text`), each text with a `_shadow`, both the row's full height. The first match
  hides PLAY AGAIN, so LOBBY takes its size and `header_bar/report_text` reads WELL PLAYED!
- `notice` (`notice_text` and shadow, hidden) sits over the button row: GET READY!, BACK TO THE LOBBY or NOBODY ELSE
  STAYED replace the buttons as the doors close.
- `panel/double_card`, the hidden DOUBLE IT offer (`DoubleMedalsController`), a child of the panel placed over the
  slot `choice` uses, so it grows with the panel. When `choice` shows, code moves it into `choice/double_slot` (an
  empty frame over the player list) if the player chooses alone, or hides it. Built like a small copy of the panel: charcoal frame, blue `body`, red `header/title_text` "DOUBLE IT!", the `medal_icon` medal stack with a
  tilted `x2_text`, a navy `gain_bar` behind `label_text` "+16 → +32", a `Pop` UIScale, and `double_button` (the same
  green art as `play_button`) holding `price_icon`, `price_text` and a `shine` UIGradient swept every few seconds
  while it shows.
- `panel` has `RaisedPosition` / `RaisedSize` attributes: after the `banner` holds for a moment it lifts away and the
  panel grows to them.

#### MatchVote

The terrain vote between PLAY AGAIN and the rematch of a real match (`Arena/Results/MapVote`). `Vote` (hidden) holds
`backdrop` (TerrainVoteBackdrop art), `shade` and `panel` with `title_text` ("CHOOSE TERRAIN"), `timer_text` ("STARTING IN 10") and `options`, whose
`option` card (hidden template, cloned once per `ArenaConfig.MapStyles` entry) has `name_text`, `info_text` (the
style's blurb), `votes_text` and a `picked` outline (white stroke with a dark `edge` round it), plus `voters` (a hidden
`voter` headshot template, cloned per vote, its UIStroke turned gold for a VIP) and `more/more_text` ("+3"); code puts
the style's card art (`ImagesConfig.Terrain`) on each card. Labels have `_shadow` copies. `panel` also has
`vip_text` (shown to VIPs: their pick wins a tie) and a `players` strip (the same `player_chip` parts as the result
screen, as small chips: checked once they have voted). Laid out in the safe area like `MatchResults`.

#### MatchLeaveConfirm

`shade` (the dimmed click-to-cancel backdrop) and `panel` with `title`, `message`, `give_up_button` and `stay_button`.

#### MatchStickers

Opened by the HUD's `icon_button`: `panel` with `title`, `close` and the `grid` ScrollingFrame. `grid/row` is the
template row, and its `sticker` buttons (each with an `icon`) set how many stickers fit per row.

#### MatchTransition

`left_door` and `right_door` (each anchored on its inner edge, with an `edge` ink band and a light `rim`) slide shut
from the screen edges; the `emblem` (the Tank vs Tank logo, with a `pop` UIScale) pops in while the next scene is
built behind them; then they slide apart.

#### MatchVersus and MatchDeathmatch

`MatchVersus` ignores the GUI inset and holds two layouts, `Tank_vs_Tank` (a diagonal clash) and `Fighter_Bars`
(bands top and bottom). Both share part names:

- `left_side` / `right_side`, each with `tank_view` (a ViewportFrame template, cloned per player), `players` (a
  `UIListLayout` with one sample `player_card`: the stone slot plate, `avatar`, `name_text` and a `level_label` plate
  holding `level_text`) and `side_text`.
- `left_band` / `right_band`: CanvasGroups painted like the loading screen, with the swirl `rays` art.
- `logo` (the TANK vs TANK logo), `shockwave`, `sparks`, `mode_text`, `map_text`, `flash` (white, for the logo slam)
  and `shade`.
- Code clears the samples left in the views and lists.

`MatchDeathmatch/Deathmatch` plays instead in Free for all: `Background` (the strip; slides in from the left and out to
the right) with `title_text` (punches in) and `subtitle_text` (rises in), and `Rocket` (swoops up from the bottom
left, hovers, and launches up-right on exit).

#### MatchRoundWon

The Round Won splash before the results card. `Round_Won` has no backdrop of its own and sits over the victory stage.
Like `MatchResults` it stays inside Roblox's safe area, so the VICTORY! title's stars clear the top bar.

- `Background/level_icon/Number_label` (the level badge) and `Background/ProgressBar/barbkg` holding the XP fill
  `BarMoving` and `xp_text`.

- `Background` holds `victory_rays` (ten `ray_*` bars through the centre with a `pop` UIScale) behind the
  `Title_image` ribbon, whose `Title_Text` has a `Gold` gradient, with `Title_Shine` (a white copy masked by its
  `Sweep` gradient) and `star_left`, `star_mid`, `star_right` (each with a `pop` UIScale), driven by
  `Arena/View/VictoryBanner`.
- A hidden `player_card` template (`player_icon`, `player_name`, `level_text`) is cloned under each staged tank; its
  `Shade` gradient is coloured from the card's `AllyTop` / `AllyBottom` or `EnemyTop` / `EnemyBottom` attributes.

#### MatchTutorial and LobbyGuide

Both are placed by `Core/Guide/GuidePointer` and `GuideHand`, and both start hidden.

- `Overlay`: full screen, with black `Top`, `Bottom`, `Left` and `Right` frames (Active off) that frame the hole.
- `highlight`: a transparent rounded frame with a gold UIStroke and a darker `edge` ring.
- `Hint` (ZIndex 6, above the overlay; 0.5 x 0.1 of the screen, under the match header at 0.3, or at 0.2 in the lobby;
  hidden in StarterGui): `step_text` (a small STEP n/total line, optional), `title_text` and `keys_text`, each with a
  `UITextSizeConstraint` and a `<label>_shadow`, and a `UIScale` the pop animates. No background panel.
- Over a panel `LobbyGuide`'s code moves the hint beside what it rings, or near the bottom.
- `hand`: an ImageLabel (72 px, ZIndex 20, hidden, with a UIScale). Attributes `Mouse` and `Touch` hold the pointer
  and finger art, and `MouseTip` / `TouchTip` where each tip sits.
- `hand_ripple`: a round white frame with a UIStroke (ZIndex 19).
- `skip_button` with `skip_text` SKIP TUTORIAL (`Core/Guide/GuideSkip`), shown on the first step (the match's first
  lesson; the lobby guide's first step each time it starts or resumes) and on any counted step whose hint points at
  nothing and sits alone in the middle, kept away from the HUD and from what the guide
  asks you to tap: in `LobbyGuide` it is authored inside `Hint` and rides with it, under it (or above it when the hint sits above what
  it rings);
  in `MatchTutorial` it stays where authored, top-right under the settings gear.
- `MatchTutorial` only: `aim_target`, the aim ring (a white round frame with an ink `edge`, a `dot` and an `aim_text`
  "power · angle" label under it).

#### MatchCombo

The root is shown by code. `combo` (a `Pop` UIScale; `count` reads "X3" and is tinted by count, `title` reads COMBO!)
and `perfect` (a `Pop` UIScale; `text` PERFECT SHOT!) are hidden until they pop.

#### MatchKillFeed

- `ko` (hidden, centred at 0.36 of the screen's height) is the kill splash with no backing, laid out in pixels
  (520 x 150) because scaled text stops at 100 px: `title` (K.O.!, TextSize 100, tilted -6°, its TextStyle set by
  code: Fire, or ComicPurple for OOPS!, Red for FRIENDLY FIRE!), `title_shadow` (a dark copy offset behind it) and
  `line` (RichText, scaled to fit one line up to 26 px; code colours the killer gold and the victim red). Its `Pop`
  UIScale sizes it to the `ScreenShare` attribute (0.3) of the screen's height, 0.8 of that on a touch-only phone
  (`ScreenFit.TouchScale`), after slamming in from 2.6 times that. It also holds
  `shockwave` (an orange ring) and `sparks` (copied from `MatchMapTitle`), which burst on impact, and `Feed/flash` is
  the full-screen orange flash under it. Code holds the splash until the wreck's boom (`Fx.Kill.BoomDelay`).

#### MatchMapTitle

A centre slam with no backing: `name_text` (the map name, tilted -3°, with a `Pop` UIScale), `caption_text`
(BATTLEFIELD) above and `detail_text` (the mode, such as 1V1) below, each with an Ink outline and a `_shadow` copy;
`shockwave` (a round white ring, kept round by its aspect-ratio constraint) and `sparks` (gold dashes authored where
their burst ends).

#### MatchWaiting

Match servers only; `Waiting` is hidden in StarterGui.

- The loading screen's shut doors (`left_door`, `right_door`, seam hidden), `title` (WAITING FOR PLAYERS, or BACK TO
  THE LOBBY...), `mode_text`, and `timer_text` (STARTING IN n, then GET READY!).
- `seats` with the columns `team_a` and `team_b` (each a vertical `UIListLayout`) around `vs_text`. Team modes put
  each team in its own column; other modes alternate.
- The first `seat` card in `team_a` is the template (a copy of the Versus `player_card`: `avatar` with its
  `AvatarView`, `name_text`, `level_badge/level_text`, plus `status_text` JOINING... or READY). The samples are
  cleared.

#### Match avatar slots

Every avatar ImageLabel in a match holds a hidden, full-size `AvatarView` ViewportFrame (with the slot's `UICorner`):
`MatchHud` `Left1..5` / `Right1..5` `Portrait/Headshot`, `MatchScoreboard` `player_container/player_icon`,
`MatchResults` `standings/player_row/player_icon`, `MatchVersus` `player_card/avatar` on both sides, and
`MatchRoundWon` `player_card/player_icon`. `AvatarPortrait` shows a queue-fill bot's outfit in it, since bots have no
headshot thumbnail. Keep it when restyling a slot.

### Queue screens

#### QueueGameModes

`Game_Modes/background` holds:

- `title` (PLAY), `close`, and `tabs`, the slider tab bar: a dark rounded track holding the green `pill` (it glides
  under the open tab) and five TextButtons, `tab_here`, `tab_online`, `tab_campaign` (with the purple `soon_tag`),
  `tab_daily` (with a `badge` counting today's challenges left) and `tab_challenges` (CHALLENGES). Each has an `icon`
  and `button_text` that fade back when closed. The pill moves to the open tab's own position and takes its width
  (keeping its authored share of a tab), so the tabs can be resized freely.
- ONLINE's parts: the tall featured card `Mode_FFA`; `first_row` with `Mode_Duel`, `Mode_Teams`, `Mode_Teams3`; and
  `second_row` with `Mode_Teams4`, `Mode_Teams5`, `Mode_Beginner`. Each card has `mode_title_img` (the stone plate
  with its name), `art` (the matchup's tank renders), `info_text` in its dark bottom strip, `select_stroke` (gold, on
  the selected card), `check_icon`, `lock_icon` (locked modes), `queue_badge` (with its `live_dot` and `badge_text`),
  `shine` and a `UICorner`. `Mode_Beginner` also has `new_badge` (a green NEW sticker with `badge_text`, tilted 12
  degrees on the card's top-right corner; its `queue_badge` sits a little lower so the two never overlap). Cards carry
  `ColorImage` and `HoverImage` attributes. Also `selected_text`, and
  `button_background` (the green button art) with `play_button/play_text`, which code hides because tapping a card
  queues at once. `party_bar` (bottom row, right of `training_button`; a horizontal UIListLayout holding the
  `player_icon` and `add_button` templates, copied from the HUD party card) with `party_open` over it (a clear
  TextButton on top that opens the party panel, which hands back to the Play menu when it closes); both show on the
  ONLINE tab only, since the other pages' panels cover the bottom row. `selected_text` sits right of it, left-aligned.
- `training_button` (the chunky blue pill with the training tank `menu_icon`, TRAINING CAMP) is hidden in the place,
  though code still binds it.
- `scope_toggle_unused` (`scope_local`, `scope_global`) is hidden, and code looks for `scope_toggle`, so no scope
  toggle shows: ONLINE takes the server's default scope.
- `here_page` (PLAY HERE, `PlayHereController`):
  - `games`: `games_title`, `list` with one hidden `room_row` template (`avatar` with a hidden `AvatarView` ViewportFrame for a bot host's outfit, `title_text`, `info_text`,
    `friends_icon`, `join_button`, `start_button`, `bots_button`, `leave_button`, `watch_button` with its
    `button_text` WATCH), `empty_text`, `create_button`. Games in progress here that this player may watch
    (`WatchService`) are listed after the rooms as copies of `room_row` ("LIVE · 2V2", "3 / 4 TANKS LEFT") showing only
    `watch_button`; a place without `watch_button` uses `join_button` relabelled WATCH (and warns once).
  - `people`: `people_title`, `list` with one hidden `player_row` (`avatar`, `name_text`, `status_text`,
    `challenge_button` 1V1, `invite_button`, `join_button`, `watch_button` WATCH: shown on a player IN MATCH whose game
    can be watched; falls back to `join_button` the same way), `empty_text`.
  - `room_view` (hidden; shown in place of `games` while you are in a game): `room_title`, `timer_text` (hidden; the
    Blue countdown to the room's auto-start, between the title and the chip), `who_chip/chip_text`,
    `side_left` / `side_right` (TEAM 1 / TEAM 2), `seats` (a two-column `UIGridLayout` whose one `seat` is copied per
    seat: `ring`, `avatar` centred on top (with a hidden `AvatarView` ViewportFrame for a bot's outfit), `name_text` across the card under it with a `UITextSizeConstraint` the code sizes to the box, `host_icon` crown, `empty_text` OPEN SEAT), `hint_text`, `leave_button`,
    `bots_button`, `start_button`, `waiting_text`.
  - The create popup is `QueueGameModes/create_panel`, at the gui's top level so its shade covers the whole screen
    (tabs and top bar included); it closes with this page or the menu, and tapping the shade closes it. Its `card`:
    `create_title`, `close_create`, `mode_label` + `modes/mode_Duel`..`mode_FFA`, `terrain_label` + `terrains` (one
    `terrain_<MapStyles id>` picture card each, with `name_text` and a `picked` outline; art from
    `ImagesConfig.Terrain`), `who_label` + `who_public` / `who_friends`, `bots_label` + `bots_on` / `bots_off`, and
    `create_go`. Each group sits on its own lighter rounded `section_mode` / `section_terrain` / `section_who` /
    `section_bots` box. Every choice uses one look: the picked button blue (`CREATE_PICKED`), the rest grey; green is
    only CREATE.
- `campaign_page` (CAMPAIGN, `CampaignController`): `chapter_title`, `chest_text`, `star_total/total_text`, `path` with
  the `scene` art, `track` and `nodes` (one `stage_node` copied per stage: `glow`, `badge` hex with `number_text` and
  `lock_icon`, `stars/star_1..3`, `boss_tag`), `details` (`stage_name`, `stage_blurb`, `goals/goal_1..3` with `star`
  and `goal_text`, `reward/reward_text`), `side` (`enemy_text`, `twist_text`, `play_button`), and `coming_soon`
  (COMING SOON! and a `daily_button`, covering the map while `StageConfig.CampaignOpen` is false).
- `daily_page` (DAILY): `daily_title`, `reset_text`, `Backdrop_<map>` attributes giving each map's card art, `cards`
  (one `daily_card` copied three times: a slate card with a `ring` stroke, `banner` with the map art, a dark `shade`,
  `name_text` and the `difficulty` chip EASY / NORMAL / HARD / BOSS; `enemy_text`, the blue `twist` chip,
  `reward/reward_text`, the green `cleared` chip and `play_button` PLAY / REPLAY), and `chest_row` (`chest_icon`,
  `chest_glow` once all three are won, `chest_text`, `track/fill` with two notches, `count_text` "1 / 3").
- `challenges_page` (CHALLENGES, Visible false until its tab opens): `title_text` (BOSS CHALLENGES), `hint_text`
  (SOLO OR WITH YOUR PARTY · PRACTICE REWARDS) and `cards` (a UIListLayout) holding one hidden `challenge_card`, the
  daily card's look, that `ChallengesController` clones once per `ChallengeConfig` entry: `banner` (art from the
  config) with `name_text` and `difficulty/chip_text`; `enemy_text` (YOU VS MEGA TANK, or YOUR PARTY (3) VS MEGA
  TANK); `twist/chip_text`; `reward/reward_text` with its icon; `play_button/button_text` (FIGHT!, or LEADER STARTS for
  a party member).

#### QueueSearching

`Searching_For_Players/Background`: `Title`, `Time`, `Close_button`, `duel_label` (the short mode name: FFA, 1V1,
2V2...) and `slots`, which shows one tank icon per seat cloned from its hidden `slot` (attributes `FilledColor` and
`EmptyColor`). The gui uses `ScreenInsets` DeviceSafeInsets and its root a 4 px top padding, so the bar sits up in
the Roblox top bar's row, between its buttons, and never covers a menu or the HUD.

### Lobby screens

#### LobbyHud

`LobbyHudController` finds its buttons by name anywhere under `HUD_3` (`HUD_2` is kept hidden):

- `Container_Left` stacks from the top under the same `UIPadding` top as the level plate (0.012 + 58 px, clear of
  Roblox's top bar on a phone): `plate_gap` (a clear spacer the plate's size, so the buttons start under it), then
  `buttons_1_frame`: `crates_button`, `weapons_button`. `Container_Left/buttons_2_frame`:
  `leaderboards_button`, `career_button` (PROFILE), `training_button`, `tasks_button` (QUESTS), `rewards_button`,
  `event_button` (EVENT, the purple star card icon; hidden until there is an event), top-aligned so it grows down. Each has a `menu_icon` or an `ImageLabel`, and the
  badged ones a `badge` with `badge_text`. Every `badge` in the game has a `fill_gradient` (green where a reward
  waits: Quests, Rewards, the level plate, quest and Daily tabs, Collection, mastery; red elsewhere), a dark outline and
  a `shine`; it sits on the button's top-right corner. `career_button` (PROFILE) has a green `badge` counting Collection rewards to claim. PLAY has a red `badge`
  counting daily challenges left; the Profile's REWARDS and the Shop's `tab_daily` have green ones (level rewards waiting,
  daily reward ready).
- `Container_Up/Button_Container`: the Medal counter `number_background` (`number_text`, `medal_icon`) and its `add_button`.
- `Container_Bottom/Frame`: SHOP (`shop_button`, the red pill) and TANKS (`customize_button`, the blue pill; its
  `ImageLabel` is the Arcade skin render, spilling over the button like SHOP's basket), both at a 2.9 aspect, plus the
  hidden `inventory_button` and `play_gap`.
- `Button_Container/button_background`: PLAY, big (0.26), bottom centre (the container's list is centred along the
  bottom). It has no art and the green pill's shape; `play_button` fills it with a `play_text` label inside, and
  `mode_tag` (with `mode_chip`) is hidden.
- SHOP and TANKS flank PLAY: `Container_Bottom`'s and `Frame`'s lists are centred and the visible `play_gap` (PLAY's
  width plus 6%) holds PLAY's place between them, so SHOP and TANKS sit right beside it; `Frame` is 0.8, so they are big. All three share one bottom edge (`UIPadding` bottom 0.018).
- `Container_Center/level_plate` (top-left, below Roblox's top-bar buttons and above CRATES: anchor 0,0 at 0.012, 0.012 +
  58 px, so a phone's chat and menu buttons never cover it; size 0.28; slides up with the HUD; laid out as one clean line: the star overlaps the bar's start, the name sits
  left-aligned above the bar, the next reward is centred on the bar's end; bound by `LevelRewardsController`): `level_badge` (the gold
  star) with `Number_label`, `player_name`, `bar` (the dark inset track) holding `BarMoving` (the striped green fill,
  masked by a `UIGradient`) and `xp_text`, `reward_1` (the next level's reward `icon` with the white `level_1` label "LV
  22"), a `badge`, and a clear `level_button` over it all, sized past the plate's edges so the level star, the next reward and its LV label are all part of the click. Art for rewards without a render comes from the
  `Icon_Medals`, `Icon_Fuel`, `Icon_<CrateItem>` and `Icon_Default` attributes on `level_plate`.
- `Container_Boosts/boosts` (`BoostChipController`; slides out left with the HUD): a row in the bottom-left corner,
  beside SHOP. `xp_boost` and `medal_boost` are icon tiles, hidden until that boost runs: a spinning `glow` behind, a
  clear `tile` holding the `icon` (no backing, it breathes) and a tilted `tag` ("2X"), with a `timer` pill (`text`, "29:59") over the tile's
  bottom edge that turns red in the last minute. A tap toasts what the boost does and how long it has left.
- `Container_Right/party_background` (`PartyController`; a short strip as wide as the offer card; the column's top padding is 0.02 + 58 px, so it always clears Roblox's top bar and the TopbarPlus icons, whose taps would otherwise eat the card's header): `title`, `status_text` (in
  the header's red band) and `party_members` (the `player_icon` and `add_button` templates; the + tiles open the invite
  panel). It has no `invite_button` any more: inviting moves into the Play menu. `open_button` (a clear TextButton
  covering the card, ZIndex 4 so it is on top of the headshots and + tiles: any tap on the card opens the panel) opens the party panel; `leave_button` (the red LEAVE art,
  top-right of the header, hidden by default) shows while in a party and opens `LobbyParty/LeaveConfirm`.
- `Container_Right/supply_drop` (`SupplyDropController`; LayoutOrder 3, under the offer card): no backdrop. Prize
  cards `hero` (front, with a gold `fill`), `back_1` and `back_2` (tilted behind), each `icon`, `lock`, `done`, `glow`,
  a `border` UIStroke and a gold `tag` (`tag_text` BEST!), plus `bk_icon` and `shine` art that code does not read; a
  `progress` row (`medal_icon`, `progress_text`, `pip_1`..`pip_3` each with a gold `on`); a blue `recharge` pill
  (`time_text`) over the front card; the hidden `open_button`, the claim button (no art: a transparent hit area the
  size of `hero` over it, with CLAIM! `button_text`, which breathes while a prize is ready, and `button_text_shadow`
  near its bottom); and the hidden `skip_button` (`robux_icon`, `button_text`), both over the front card.
- `Container_Right/offer_slot/offer_card` (`HudOfferController`; LayoutOrder 2, under the party card, the same width):
  the card is crop-scaled backdrop art with a `Pop` UIScale. Code reads its direct children `title_text` /
  `title_text_shadow`, `info_text` (the countdown or the item's rarity) and `tag_text` (LIMITED!, FEATURED or MONTHLY
  for Tank Club); `item_icon` (with a `Bob` UIScale); `contents` (the Starter Pack's `medals`, `ticket` and `weapon`
  tiles, each `icon` + `amount`, shown only for the Starter Pack); `buy_button` (`price_icon`, `price_text` and the
  `old_tag` corner tag with the struck-out `old_price`); a `shine` sweep; and a topmost clear `hit_button`. The ink
  `border`, `glow` and the ribbon `tag_bg` are art that code does not read.
- Attributes on `offer_card` hold the art it swaps in: `Backdrop_Starter`, `Icon_Starter`, `Backdrop_Item`,
  `Backdrop_<CrateId>` and `Icon_<CrateId>`, `Backdrop_Club` and `Icon_Club`, `RobuxIcon`, `MedalIcon`, and the
  `RobuxColor`, `MedalColor` and `ClubColor` button tints.
- `offer_card` is anchored bottom-right. It and some of its children carry `CompactSize` / `CompactPosition` (UDim2)
  attributes: the narrower layout (card width 0.62, the item icon 0.56 of the card tall) used for crates, items and the Club,
  so a single item fills it. The `shine` frame covers the card exactly (Position 0, 0), so its sweep stays on the card. The authored Position/Size is the wide Starter Pack layout.

#### LobbyShop

`Shop/Background` carries `HeaderFraction` (0.13: the red and blue header band is that share of the panel's height, set
by `LobbyShopController.fitArt` through `SliceScale`) and `HeaderPixels`. The band holds one line: the `SHOP` title
(`TextLabel` and `title_shadow`) on the left, then `Shop/Buttons` (aspect 12, most of the band's height) with the seven
tabs (`tab_crates`, `tab_weapons`, ...) in one `UIGridLayout` row filling the space up to the `medal_counter`;
`LobbyShopController` shares the row's width among the tabs shown (four, or six without crates, at most 0.24 each),
so four tabs are not drawn at six-tab size (a copy of the HUD's: `number_background` with the `add_button`
+ overlapping its right end), then `Close_button`. Each `button_text` carries a `UITextSizeConstraint` that
`LobbyShopController` keeps at 0.38 of the tab's height (what EXPLOSIONS fits at), so the words read alike at any screen
size. Panel parts are scale-sized only: a pixel size breaks on other screens. `shop_scrolling` (its scroll bar inset,
so the right column is never under it) starts right under the band and holds the sections in `LayoutOrder`:

| Section | Parts |
|---|---|
| `header_*` | One header per tab's page |
| `crate_row` (six; attribute `CrateId`: `FreeSkin`, `Skin`, `FreeExplosion`, `Explosion`, `Weapon`, `War`) | The red banner with `crate_glow` and `crate_icon`; `title_text`; `drops`, a strip of `drop_card`s (the greyscale card art tinted by rarity: `drop_icon` over `drop_view` (3D fallback), `drop_glyph`, `drop_name` (wrapping, capped by a `UITextSizeConstraint` the code keeps at 0.27 of the card's height so names match in size), `drop_odds`, `owned_text`, `owned_check`; five slots, four on the Premium Blast Crate); `Button_frame` with up to three `pack_button`s (`coin_icon`, `price_text`, `count_text`; Color3 attributes `MedalColor` / `RobuxColor`, icons from the frame's `MedalIcon` / `RobuxIcon`); and `dupe_meter` (`meter_bar` with `BarMoving` and `meter_text`, and `pick_button`) over the bottom of the crate icon, hidden while `CrateConfig.DupeMeter` is empty (it is now) |
| `weapons_container` | Five `Weapon_image` cards, each with `card_glow` and `stat_text` |
| `names` | Four `explosion_card`s, each with `card_glow`, `explosion_icon` and `glyph_text` |
| `skins` | The `offer_card` cloned per paid skin: `skin_icon` (the render) over `skin_view` (3D fallback) |
| `days` | `day_1..7` (day 7 the big card), tinted from Color3 attributes on `days` (`LockedColor`, `TodayColor`, `ClaimedColor`, `ReadyButtonColor`, `WaitButtonColor`); a card's own attribute overrides |
| `pack_1`, `pack_2` | `bundle_1..6`: the five Medal bundles; the sixth card hides |
| `gamepasses` | `offer_card`s: VIP, the Starter Pack, and the Club card (attribute `Offer` = Club) |

#### LobbyWeapons

`Weapons` is a transparent full-screen frame (hidden in StarterGui; tick Visible to edit its sample cards).

- `shade` (the garage's fade) and `range_view` (behind everything, shown only while the range plays): four `mask_*`
  ImageLabels covering the screen around `range_window`, each showing its own crop (`ImageRectOffset` /
  `ImageRectSize`) of the one `RangeBackdrop` image (1024 x 576), so the pieces line up into one picture at any screen
  size, plus `mask_topbar` in its top edge colour under Roblox's top bar.
- `range_window` (x 0.37..0.975, y 0.13..0.62): a thick dark rounded border with a red `live_tag` LIVE PREVIEW, and
  `doors`, a clipped copy of the match transition's `left_door` / `right_door`. The range camera frames each shot into
  the window's on-screen rectangle. `RangeBackdrop` is drawn to this place; redraw it if the window moves.
- `close` (top right).
- `info_slot/info_card`: `info_slot` (top left, 0.28 x 0.6 of the screen, `UIAspectRatioConstraint` 0.87) only caps
  the card's width on short screens. `info_card` has no art: a left-aligned `UIListLayout` with `AutomaticSize` Y of
  rows sized from its width, every row 0.95 of its width so their edges line up.
  - `hero`: `portrait` (`glow`, a soft round light tinted by rarity, and `hero_icon`, the render; `hero_glyph` for a
    blast) and `titles` (`chips/tier_chip/tier_text`, the rarity name as gradient text with no chip behind it;
    `name_text`, the lower half; and `mastery_chip`, a clear ImageButton filling the top-right quarter (so it sits
    inside the card, clear of the tier, which keeps to the left half, and of the name) holding `stars/star_1..star_3` over
    `bar` (the game's bar art: `fill` masked by a hard-edged UIGradient, and `percent_text`) and a `badge`).
  - `blurb_text`, and `showcase` (hidden while the range plays: `preview_view` spinning model, `preview_icon` sticker
    art, `preview_glyph` a blast's glyphs).
  - `stats` with `stat_damage`, `stat_radius`, `stat_ammo`: dark rounded pills with a `stat_icon`, `info_text`,
    `ProgressBar/barbkg/BarMoving` (masked by a `UIGradient`, with a fainter `BarNext` behind it for the next level)
    and a rich-text `info_number`. Hidden for explosions and emotes.
  - `level_panel` (unlocked weapons only): a dark rounded frame with its own `UIListLayout` and `UIPadding`, sized from
    its width by a `UIAspectRatioConstraint` with scale padding. It holds `buttons_frame` (four
    `button_background/level_button` steps: ImageLabels of the `WhitePill` art, tinted by state from the
    `ReachedColor`, `NextColor`, `ReadyColor`, `LockedColor` and `LockedTextColor` attributes on `buttons_frame`;
    LayoutOrder 1..7 with the `next_text` links between them; a `lock_icon` on the locked ones) and `upgrade_buttons`
    (`xp_row` with the XP bar, its `BarMoving` the `WhiteBar` art tinted blue, and `upgrade_button_red`, the Robux SKIP;
    then `upgrade_button`, the green button art 9-sliced at `SliceCenter` 90, 60, 410, 110, or `max_text` MAX LEVEL).
  - `status_strip` (a dark pill) with `status_text`, `lock_icon`, `owned_icon`, shown instead of `level_panel` for
    locked weapons, explosions and emotes.
- `action_button` (bottom right, the garage's green button) with `button_text` and `button_icon`, and a `level_up`
  burst played on an upgrade.
- `dock` (the garage's dock, `SliceWidth`): `tabs` (`tab_tanks`, `tab_weapons`, `tab_explosions`, `tab_emotes`; the
  open one takes the `ActiveImage` attribute on `tabs` and shows its `ActiveOutline`, the others take `InactiveImage`),
  `summary_text` (the count, shown when no crate offer is), `crate_button` with `crate_icon` (the second button: a
  crate or a buy offer, in the count's place), `list` and `left_button` / `right_button`.
- `list` is a horizontal `UIListLayout` strip (cards top-aligned at 0.88 of its height, and `HorizontalScrollBarInset`
  None, so the scrollbar showing or not never resizes the cards); its first card holding `weapon_name` becomes the
  template, and code sets
  `CanvasSize` from the content width. Each card is an ImageButton with the Weapons card art tinted by rarity:
  `weapon_name`, `weapon_lvl` (the corner tab), `weapon_view` (a ViewportFrame with the `Assets/WeaponModels` model),
  `weapon_icon` (the render; `weapon_view` shows only when there is none), a hidden `glyph_text`, `lock_icon`, a
  disabled `select_stroke`, a hidden `stars` row and a `badge`. The cards' and tabs' badges are pills (1.9 times as
  wide as tall) so they fit NEW.
- Its buttons have no `HoverImage` / `PressedImage`: `UiMotion` and the controller give the feedback.
- `highlight` (beside `Weapons`, hidden): the guide ring `Shop/Weapons/WeaponsPanelUpgrade` puts round the upgrade
  it points at (`Core/Guide/GuidePointer`, as in [MatchTutorial and LobbyGuide](#matchtutorial-and-lobbyguide)).

#### LobbyMastery

LobbyMastery, LobbyCollection and LobbyDupePick each hold a `popup_shade` beside their root: a blank black
TextButton at 0.45 transparency, ZIndex 0, reaching 80 px over the topbar (`Core/Ui/PopupShade`).

Every menu window and popup shade has a `click_block` as its first child: a blank, see-through TextButton (ZIndex 0,
full size, not selectable, `ClickBlock` attribute) behind its content. A plain Frame, even an Active one, lets clicks
through to buttons beneath it, so a tap on the empty part of a menu would press a HUD button behind it. Click sounds,
button motion and gamepad picks skip `ClickBlock` buttons. Give any new menu window one, except a screen
that listens for taps on its own background (`LobbyReveal/Reveal` taps to speed up or continue; the create popup listens on
its `click_block` instead).

Popups over the Weapons panel and the shop share the Quests panel's frame: `background` with `title` and `close`.

`Mastery/background`: `weapon_icon`, `weapon_name`, a `stars` row (`star_1`..`star_3`), and `road` holding three
`star_row`s (LayoutOrder 1..3). Each row has:

- `star_icon` with `star_text`, `level_text` (the weapon level the star needs) and a `border` UIStroke.
- `task_1` / `task_2`, each with `task_icon`, `task_text` and the Weapons panel's stat bar `ProgressBar/barbkg`
  (`BarMoving` masked by a hard-edged `UIGradient`, and `progress_text`).
- `rewards`: a row of `reward_chip`s (`chip_icon`, `chip_text`); the first is the template.
- `claim_button`: the button art with `button_text` CLAIM; it fires `ClaimMastery`.
- `done_icon`: a copy of `claim_button` (the same button art in dim green, Active off) reading CLAIMED.
- `upgrade_button`: the same button in blue, LEVEL UP. It and `lock_hit` close the popup and point at the weapon's
  upgrade (`WeaponsPanelController:PointUpgrade`).
- `locked_text` (IN PROGRESS or LOCKED), and for a star above the weapon's level `lock_big`, `lock_text` (UNLOCKS AT
  WEAPON LV n) and `lock_hit`.
- Code only shows and hides the buttons; their text is authored.

The frame carries `GreyColor` (a level-locked row), `Icon_Uses` / `Icon_Damage` / `Icon_Kills`, the `Icon_<reward>`
art, and the `ActiveColor`, `LockedColor`, `DoneColor` and `ActiveStroke` row tints.

#### LobbyCollection

`Collection/background`: `title`, `close`, `level_text`, `next_text`, `points_bar` (`BarMoving`, resized to the
progress, and `progress_text`), `categories` and `levels`. The frame carries the `Icon_<reward>` art.

- `categories` holds five `category_row`s (`Weapon`, `WeaponLevel`, `WeaponStar`, `Skin`, `Explosion` in their
  `Category` attribute), filling the column: `stat_icon`, then `info_text` and `info_number` on the top line with a
  wide masked `ProgressBar/barbkg` under them, and `go_button`.
- `levels` is a scrolling road (5 px `UIPadding`, 10 px gaps) whose first `level_row` is the template: `level_text`,
  `reward_icon`, `reward_text`, `claim_button`, `done_icon` (a dark-green CLAIMED pill), `locked_text` (a grey points
  pill) and a disabled `ready_glow` UIStroke. Rows keep a 5.2 aspect ratio (a tall Y offset under a
  `UIAspectRatioConstraint`), so they grow with the panel. Every icon is untinted (white `ImageColor3`).

#### LobbyDupePick

`DupePick/background`: `crate_name` and `items`, whose first `item_card` (`item_icon`, `item_name`, `pick_button`) is
the template; the samples are cleared.

#### LobbyOdds

The ODDS popup, built from the DupePick look with its own `popup_shade`. `Odds/background`: `title` (ODDS), `close`,
`crate_name` ("SKIN CRATE · 10 PRIZES"), `footer_text` (chance per roll, owned prizes still roll, the rounding note)
and `cards` (ending above the footer), a scrolling five-wide grid (the DupePick card look; `OddsPanelController` sizes
its canvas from the grid, as `AutomaticCanvasSize` never grew past the window) whose first `odds_card` (`rarity_text` along the top,
`item_icon`, `item_name`, a white `odds_text` with its Ink `odds_text_shadow`, and the green `owned_check` in the top
right corner) is the template; the samples are cleared. An item's card is tinted by its own rarity
(`ItemRarity`, the same colours as the reward reveal) and names it in that rarity's `TextStyle`; Medals and XP take
their chance's tier colour and no name. An owned prize is dimmed, its picture faded, and shows the check. The `odds_button`s that open it sit top-left on
every shop `crate_row` (a small round blue button, the round `add_button` art 83745674096460 tinted `45, 140, 255`,
with a white `odds_glyph` "%" in Ink outline, HoverScale 1.08), beside OPEN in
`LobbyInventory`'s `details` (no `button_text` inside, which stays the action button's), and on the Starter Pack's
`perk_2` (the Skin Ticket line). `background` also holds `prev_button` / `next_button` (the Level Rewards panel's
arrows, each with `arrow_text`) at the grid's sides and `page_text` ("1 / 6") right of `crate_name`, all hidden until
a road's crates are paged (`ShowItems`).

#### LobbyEvent

The event popup (the `Event` panel of `LobbyPanels`), on the ODDS panel art, opened by the HUD's `event_button` or on
its own once the lobby is clear. `Event` is hidden; tick Visible to edit. It has a `click_block` and no `popup_shade`.
`Event/background`: `title` (EVENT), `close`, `event_name`, a 16:9 `thumbnail` (rounded, Ink outline, blue until the
event's art loads), `event_text` beside it, `timer_caption` and `timer_text` along the bottom left, and on the right
the green `notify_button` (NOTIFY ME in its `button_text`, the chunky button art) or the hidden `going_text` in its
place.

#### LobbyLevelRewards

`Level_Rewards/background` is hidden in StarterGui (tick Visible to edit, untick it before saving). Its art is a clean
1550 x 1000 panel (a red diamond-checker title band over a dark body with a light inner rim) at the frame's 1.55
aspect, so nothing stretches.

- `title`, `close`, and `level_progress` (`star` with `level_text`, and `bar/fill` with `xp_text`) beside the X.
- `road_bg` (rounded, with the `scene` art: a deep blue lane with faint chevrons and dots) behind `road`.
- `road`: a sideways ScrollingFrame (no scroll bar, `ColumnFraction` 0.2) holding `content` with the `track` (a dark
  rounded bar through the middle), `track_fill` (orange, with `stripes` and a `gloss` line) and `columns`. Its one
  authored `column` is pooled (`LevelTrack`): about eight copies show whichever levels are in view and are re-filled
  as the road scrolls. A waiting card pulses its `glow`, not its size:
  - `vip_slot` on top: its prize shows at full strength even without VIP (it sells VIP); only a claimed one darkens.
  - `node` on the track: a hex `badge` with `outline`, `node_glow` and `node_text`, tinted by `NodeReached` /
    `NodeLocked` on `road`.
  - `reward_slot` below: `icon`, `name`, `lock_icon`, `check`, `glow`, `claim_button`, `hit_button`, and the purple
    `club_badge` (kept hidden).
  - Both slots' `claim_button` is a clear button over the whole card (no art, no aspect constraint) holding an
    outlined white `button_text` CLAIM! and its dark `button_text_shadow` where the `name` sits; `name` hides while it
    shows.
  - Both slots hold a hidden `club_card`: a purple panel with a gold edge, with `icon`, a `club_text` pill, a
    `club_crown` on its corner, a gold `plus` on its left edge and a clear `hit_button` (sells the Club to
    non-members; claims the card for members). On a two-prize level the column is 1.6 times wider, the cards stretch to match, the row's own prize
    moves left and `club_card` shows on the right: the member's second copy on the free card (levels in
    `SubscriptionConfig.ShowcaseLevels` and every `ShowcaseEvery`-th), the Club crate on the VIP card (every
    `RoadEvery`-th). A claimed two-prize card's `check` sits on the left prize.
- Each free card is tinted by its prize: Common blue (small Medals), Uncommon green (50+ Medals, Keys, Fuel), Rare
  purple (crates), Epic orange (a weapon, skin or effect), Legendary gold (every 10th level); claimed cards darken,
  cards not reached yet dim. A `Tier<Name>` Color3 attribute on `road` retunes a colour. Icons fill most of the card,
  and `lock_icon` is a small badge in the top-right corner rather than a cover.
- `road` also holds the `Icon_*` reward art.
- `vip_header` (gold, crown, VIP) and `free_header` (blue, star, FREE) on the left, each with `tab_icon`,
  `header_text` and `shine`. `vip_header` also has a clear `hit_button` that opens the VIP and Club offer.
- Along the bottom: `club_chip` (the Tank Club banner: `club_badge`, `club_title`, `club_text` and a clear
  `hit_button`; an optional `join_pill` is used when present), `claim_all_button` (CLAIM ALL; a
  `shine` frame with a `UIGradient` inside it is swept on a tap when present), `hint_text`, and the
  gold `vip_button` (`button_text` UNLOCK VIP, `count_text`).
- `next_card`, `rewards_card`, `rewards_title`, `left_button`, `right_button` and `page_text` stay hidden.

#### LobbyStats

The Profile panel, `Stats_2/background`:

- `player_background`, the header card: `player_icon` (headshot), then a column starting just clear of it (X 0.168): the
  name, `level_label/level_text` (a dark rounded pill, no art), an XP bar
  `ProgressBar/barbkg` whose `BarMoving` mask fills through the current level with `xp_text` "220 / 300 XP",
  `time_background` with TIME PLAYED and `time_number` (beside the level pill), and on the right two wide green
  buttons stacked (the button art, 9-sliced, each with a `button_icon` and left-aligned `button_text`):
  `rewards_button` (LEVEL REWARDS, medals) over `collection_button` (COLLECTION, a crate, a dark `level_pill` holding
  `level_text`, and a `badge`). The header's aspect ratio is 4.3 so the buttons have height; the XP bar is 9.5 to 1;
  the stat rows sit below it.
- `first_row` (WINS, WIN RATE, BEST STREAK, MATCHES) and `second_row` (KILLS, K/D, ACCURACY, DAMAGE): four dark
  `stat_image` tiles each, matched left to right, each with its own icon.
- `weapons_row`: one `weapon_image` row per weapon, with a `rank_icon` badge (gold, silver, bronze from its `Rank1` to
  `Rank3` attributes) or `rank_number`, `weapon_icon` (the weapon's icon, set by code, full row height beside the
  badge), `weapon_text`, a `usage_bar` and `uses_text` "N SHOTS".

#### LobbyQuests

`Quests/background`:

- `tabs` for DAILY and BEGINNER; the open one swaps to its `ActiveImage` attribute and shows
  `ActiveOutline`. When the tabs hide, `quests_scroll` moves to its `SoloPosition` / `SoloSize` attributes.
- `quests_scroll`, a `UIGridLayout` of `quest_container` cards: `quest_icon` (art from the attribute named after the
  quest kind: Play, Win, Damage, Kill, Shot, DistinctWeapons, Earn), `quest_title`, `ProgressBar/barbkg` with
  `progress_text`, `reward_icon`, `reward_text`, `go_button`, `buy_button` (the price, with a `swap_tag` reading NEW QUEST shown on the Daily board) and
  `claim_button`.
- The hidden `coin` thrown up toward the Medal counter on a claim.
- `complete_all`: the medal icon, `quests_text`, `complete_sub` and `buy_button` with `money_text`.

#### LobbyTimeRewards

`Time_Rewards/background`:

- `gift_1..12`: card art tinted by the card's `CardColor` attribute, `time_label/time_text`, `reward_icon` (art from
  its attributes `Medal`, `Medals`, `CoinBoost`, `PickCard`, `CoinGacha`, `Keys`, `WeaponCrate`, `ExplosionCrate`,
  else the grant kind or item id), `boost_badge` ("2X"), `reward_text`, `lock_icon` and
  `claim_button/button_text`. The pill is on every card: green CLAIM, or grey with the countdown, LOCKED or CLAIMED
  (claimed cards turn grey).
- `next_text`, `hint_text`, `close`.

#### LobbySettings

`Settings/background`:

- `settings_scroll`: rows cloned from the first `setting_frame` (`setting_name`, `setting_percentage`,
  `ProgressBar/barbkg` with its `BarMoving` fill masked by a `UIGradient`, and an optional wide `setting_value` that
  replaces the bar and percentage on text-only rows). GAME's switches are cloned from the authored `toggle_frame` row,
  whose `toggle` shows `toggle_on` (green ON) or `toggle_off` (red OFF).
- ACCOUNT's `profile_frame` and `stat_cell`s use the Profile panel's stone plate (`105156567031471`, 9-sliced at
  `SliceCenter` 40, 40, 472, 126), not the round pill.
- ACCOUNT's authored `profile_frame` row (4.6:1): `avatar_frame/player_icon` on the left; beside it `player_text`
  (display name), `handle_text` (@username, small and grey) and the XP bar with `xp_text`, stacked; on the right a
  big `level_label` (the HUD's level star) whose `level_text` is the bare level number; then `stats_row`s (8:1) of two
  `stat_cell`s: a `stat_icon` on the left (set per stat by code, the Profile panel's icons), `stat_title` small and
  grey over `stat_value`. With no RESET on ACCOUNT the list runs to the panel's bottom.
- `buttons_frame` with `first_button` (AUDIO), `second_button` (GAME) and `third_Button` (ACCOUNT); the open tab swaps
  to `buttons_frame`'s `ActiveImage` attribute.
- `button_background/reset_button` (the red RESET pill) and `close`.
- `leave_background/leave_button` (a mirrored copy of the RESET pill, bottom left, LEAVE MATCH): hidden, shown by
  `SettingsController` only while the player is in a match (`InMatch`); it opens the match's GIVE UP? confirm.

#### LobbyWinStreaks

The Leaderboards panel, `Win_Streaks/background`:

- `tabs` with `tab_streak`, `tab_wins`, `tab_kills`, `tab_medals` (attributes `Board` = WinStreak, Wins, Kills, Medals,
  and `Icon` = the value icon; the selected tab's `ActiveOutline` shows).
- `value_text` (the column title) and `players_scrolling` (vertical only, from under the column titles to the panel's
  bottom; its `ShortSize` attribute is its height while `my_row` shows), whose rows clone the hidden `player_frame` (`rank_icon`
  with `Rank1`..`Rank3` badge-art attributes, `rank_number`, `player_icon` holding the `headshot`, `player_name`,
  `value_icon`, `value_number`).
- `my_row` (your own row pinned under the list) and `empty_text`.

#### LobbyInventory

Its only opener is the HUD's hidden `inventory_button`, so players can't reach it. `Inventory/background` holds
`title`, `close`, `chips` (`keys_chip/text`, `boost_chip/text`) in the header's top right, `empty_text`,
`items_scroll` (the five-across grid) and `details`.

- `item_card`: an ImageButton (tinted reward card art; attributes `DefaultIcon` / `Icon_<itemId>` and `DefaultColor` /
  `Color_<itemId>`) with `swirl`, `icon`, `count_text` and `name_text`.
- `details`: `detail_icon`, `detail_name`, `detail_count`, `detail_blurb` and `action_button/button_text`.

#### LobbyParty

- `Party` (one of the `LobbyPanels`) on the Shop and Inventory panel art. `background` carries `HeaderFraction` (0.11)
  and `HeaderPixels` (100, the art's header height).
  - Left: `left/section_text` (YOUR PARTY), `left/count_text`, and `left/slots` with the hidden `slot` template (the
    sliced reward card art, tinted by the `slots` attributes `FilledColor` / `EmptyColor`). A filled seat (`member`)
    has `player_icon`, the `crown`, `name_text`, `role_text`, `promote_button` (LEAD) and `kick_button` (KICK); an
    empty seat (`empty`) has `add_icon` (the chunky outlined `+` art) and INVITE PLAYER.
  - `invite_friends_button` and `leave_button`; `background/bots_button` PLAY VS BOTS (a copy of the invite art, bottom of
    the right column), hidden, shown only to a party leader (starts a party-vs-bots match, `PartyController`).
  - Right: `tabs` (`tab_lobby` SERVER (n), `tab_friends` FRIENDS (n); art from the `ActiveImage` / `IdleImage`
    attributes) over `party_list`, a two-column grid of hidden `player_row` cards: the headshot with a `level_star`
    (the level centred in a star coloured by its highest reached `Color_<minLevel>` attribute), name, @username,
    `status_text`, `invite_button` / `cancel_button`. `empty_text` covers an empty tab.
- `Invite`: the inviter's headshot, `invite_text`, `timer_text`, `accept_button`, `decline_button`.
- `LeaveConfirm`: `confirm_text` (code sets it: LEAVE YOUR PARTY?, or for the leader who leads next or that the
  party breaks up) with `leave_button` and `stay_button`.
- The HUD card's parts are under [LobbyHud](#lobbyhud): `party_members` clones one `player_icon` per member (a round
  headshot with a dark `Ring`, the leader wearing its `crown`) and `add_button`s (the glossy round art tinted blue,
  with the chunky `plus`).

#### LobbyReveal

`Reveal` holds the dim backdrop with `flash` (white) and `stage` (shaken as one):

- `glow`, `rays_back`, `rays_front`, `title`, `subtitle`, `item` (`item_glow`, `item_icon`, a `UIScale`).
- `prize` (the single-prize hero, hidden): `prize_glow`, `prize_icon`, `tier_text` (unused, hidden), `amount_text`,
  `name_text`, a `UIScale`.
- `rewards` (a grid) with the hidden `reward_card` template: `glow` and `face` with `swirl`, `icon`, `amount_text`,
  `name_text`, `tier_text`, `shine`.
- `pick_cards`: three `pick_card` ImageButtons, each with its own `UIScale` (so the lobby's generic hover leaves them
  alone), `back_text` and `front/icon`, `front/amount_text`.
- `wheel`: `disc` with `slice_1..8/icon` and `/amount_text`; `shadow`, `win`, `bulbs` (16 `bulb`), `hub` (an
  ImageButton with `label` and `icon`) and `pointer`.
- `fx` (hidden `sparkle`, `confetti`, `coin` and `ring` templates) and `claim_button`.
- `rolls` (the starter rolls, hidden in StarterGui): `rows` (a vertical `UIListLayout`) holding five `roll_row`
  CanvasGroups (`LayoutOrder` 1..5, no background, a `UIGradient` fading both ends), each with a `strip` of sample
  `roll_tile` ImageLabels (the rounded swirl card art of `LobbyOdds`'s `odds_card`, with its `UICorner` and thin Ink
  `border`, tinted by code to the item's rarity colour, holding its `icon`; a `UIAspectRatioConstraint` sets the
  shape and code spaces them 0.35 of a row's height apart), and the gold `needle` down the middle. The first
  `roll_tile` becomes the template and the samples are cleared.

Attributes on `Reveal`: `Icon_<itemId>`, `Icon_Crate`, `Icon_<rewardKind>`, `Icon_Default`, `Icon_Coin`,
`Color_<rewardKind>`, `Color_Default`, `Tier_Common`, `Tier_Rare`, `Tier_Epic`, `Tier_Legendary`, and
`Crate_<crateOrItemId>` (the backdrop colour each crate opens on, e.g. `Crate_War`, `Crate_Skin`, `Crate_EpicCrate`).
`Icon_Medals` and `Icon_XpBoost` are the art a duplicate turns into. The `reward_card` face and the `prize` each hold
a hidden `dupe_stamp` TextLabel (DUPLICATE), shown when a duplicate converts; without it the conversion still plays.

#### LobbyStarterPack

Hidden in StarterGui (tick Visible to see it). A copy of the VIP panel's layout with one centred `card` (the green
starter art):

- `tag_bg` / `tag_text` (the LIMITED! ribbon), `timer_text` (top right), `title` / `title_shadow`.
- `rays` behind the `hero` medal pile, with `hero_ticket` and `hero_weapon` (the pack's weapon art) tucked behind it.
- `perks` (`perk_1`..`perk_3`, each `icon` + `perk_text`: Medals, Skin Ticket, the weapon, labelled from
  `PremiumShopConfig`) and `note_text` (ONE TIME ONLY!).
- `buy_button` (`price_icon`, `price_text`, and `old_tag/old_price` struck through); it fires
  `PromptProduct` for `StarterPack`.

#### LobbyVip

Hidden in StarterGui (tick Visible to see it).

- `vip_card` (gold `Backdrop`): `title` / `title_shadow`, `rays`, `hero` (the Pirate render), `perks` (a `UIListLayout`
  of `perk_1..4` rows: `icon`, `perk_text`), `waiting_text`, `buy_button` (`price_icon`, `price_text`) and `owned`
  (`owned_text` VIP ACTIVE, `levels_button`), and bottom-left an `odds_button` (the shop rows' round "%" button).
- `club_card` (purple `Backdrop`): `club_title`, `club_sub`, `club_perks`, `club_price` ($4.99/MONTH), `club_join`
  (fires `PromptSubscription`), `club_active` (shown for a `ClubMember`) and an `odds_button` left of JOIN.
- `premium` (`premium_text`, `premium_button`; hidden for Premium members) and `close`.

#### LobbyChallenge

Hidden in StarterGui. The challenge popup at the top of the screen, on the war art: `avatar`, `title_text` ("NAME
CHALLENGES YOU!"), `sub_text`, `accept_button` (FIGHT!), `decline_button` (NO THANKS) and `timer_bar`, running down
its 20 s.

#### LobbyCampaign

Hidden in StarterGui. Only `StageResult`, the stars popup, and its sibling `result_shade` are bound. `StageResult`
holds `card` with `rays`, `result_title`, `stage_text`, `stars/star_1..3`, `reward/reward_text`, `chest_text`,
`tip_text`, `ok_button`, `next_button` and `skip_button` (fires `PromptProduct` for the daily SKIP). The CAMPAIGN and
DAILY pages live in [QueueGameModes](#queuegamemodes); there each `daily_card` also has a `skip_button`, and `chest_row`
carries `Icon_<prize>` and `Icon_Medals` attributes.

#### StreakSave

`Backdrop/Window`: `title`, `streak_text` over the `flame` (with a `Pulse` UIScale), `rays`, `message_text`,
`timer_text`, `step_text`, `Skip`, a `Pop` UIScale, and `medal_button` / `robux_button` (each with `price_text` and a
`Motion` UIScale).

#### LobbyCoinFly

`Core/Ui/RewardFly` clones the hidden `coin` to fly Medals from a claimed card into the HUD's Medal counter (and sweeps
the counter's `number_background/shine`), `club_nudge` (with `nudge_text`) for the "+N WITH TANK CLUB" tag, and `gain_text` (a hidden 200 x 58 TextLabel in
the counter's font, an `ink` UIStroke and a `Pop` UIScale) for the "+N" under the counter when Medals from a match arrive.

### Shared screens

#### Notifications

`Toasts` (forced visible at startup):

- `top`, a stack under the queue bar, an optional `bottom` (falls back to `top`) and an optional `match` (just under
  the match header at Y 0.135, used in matches; falls back to `bottom`), each with its own UIListLayout and sized in
  pixels. Code adds a `ViewScale` UIScale so they fit the screen.
- Hidden templates cloned per message: `toast` and the per-kind `toast_info`, `toast_error`, `toast_success`,
  `toast_purchase` and `toast_warn` (each falls back to `toast`), and `toast_action`, which adds
  `action_button/button_text`. An action toast always uses `toast_action`; without it the action is dropped.
- Each toast is the HUD's dark stone plate (the Medal counter's art `73616236774436`, 9-sliced at `SliceCenter` 50,
  50, 462, 117 and `SliceScale` 0.33, so it stretches without losing its rough edges), 56 px tall, growing with its
  text (AutomaticSize X with a `UISizeConstraint` minimum width). A horizontal UIListLayout holds `icon` and `text`
  (20 px LuckiestGuy, white with a black outline, AutomaticSize X, up to 760 px wide).
- The kind shows only in the icon: the green check (success), the Medal (purchase), the red X (error), or an authored
  badge for `toast` / `toast_info` (blue "i") and `toast_warn` (orange "!"): a rounded square with a black outline
  holding a `glyph` TextLabel.
- A template made a CanvasGroup also fades on exit.
- `streaming` (hidden): the "Loading area..." notice `StreamingPauseController` shows at the bottom while streaming
  pauses gameplay; a copy of `toast_info`.
- Without this ScreenGui no notifications are shown.

#### GamepadSelection

A disabled ScreenGui holding the gamepad selection frame `highlight` (transparent, rounded, a 4 px gold UIStroke, 7 px
bigger than what it frames). `GamepadController` clones it into `PlayerGui.SelectionImageObject`.
