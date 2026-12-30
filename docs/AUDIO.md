# Audio

Which sound plays when, the ids behind each name, and the rules for adding sounds. Tunables for weapon sounds are in
[BALANCE.md](BALANCE.md#weapon-sounds-weaponsoundconfig).

## How sounds play

- Every one-shot plays on the client through `Core/Audio/SFXController` (`:Play(name)`, or `:PlayAt(name, where)` for a
  positioned sound), by name. Clips are built under `SoundService.SoundEffects` from `SFXController.DEFINED` (the place
  authors none, so every clip starts at the engine's 0.5); takes are in `VARIANTS`, and loudness comes from the
  [mix](#mix).
- `Sfx.Play(name, volume, speed)` (`Shared/Util/Ui/Sfx`) takes an optional pitch. An explicit `volume` replaces the
  name's level but still goes through its bus, the limit and the group.
- `Core/Audio/SfxThrottle` drops a restart inside a name's gap, caps how many copies of a name play at once, ducks
  each extra copy, and softens everything while many clips are sounding.
- The one raw id is the ocean ambience `Core/Audio/BGMusicController` loops (`OceanAmbience`, `OceanVolume`) whenever
  music is on.
- `EffectService` / `Shared/EffectRegistry` are unused for sound.

## Mix

All levels are in `Shared/Config/Core/SoundMixConfig` (values and reasons in
[BALANCE.md](BALANCE.md#sound-mix-soundmixconfig)). The players' sliders sit on top and are unchanged.

- **Clip:** `Levels[name]` (or `DefaultLevel`), times its bus (`Ui` by default, or `Reward`, `Sticker`, `Arena`;
  everything played from the arena, `FxSound`, uses `Arena`), times the caller's `VolumeScale` and the throttle's duck,
  limited to `MaxClipVolume`.
- **Effects group** `SoundService.SfxGroup`: `SfxHeadroom` x Master x Sfx, with a soft `PeakLimiter`
  (CompressorSoundEffect) so stacked booms don't clip. Muting SFX zeroes the group, so clips already playing stop too.
- **Music group** `SoundService.MusicGroup`: `MusicHeadroom` x Master x Music. `BGMusicController:Duck()` dips it to
  `MusicDuck` for a moment whenever a `MusicDuckOn` sound plays (big booms, a kill, the win and lose stings).
- Sticker sounds are also scaled by Emoji Volume (`StickerController`).
- Rough balance: a normal blast is the loudest thing in a match; a cannon shot sits just under it; music sits about
  11 dB under the blasts; a button click and a hover sit above the music, so the UI is always heard.

## Music

`BGMusicController` plays two shuffled playlists from `SoundService.Bgmusic` (authored in Studio). Each Sound's `Scene`
attribute is `Lobby` (playful APM library tracks: Funny Games, Zippy, The Pocket Orchestra, Secret Handshake) or
`Battle`. Matches play only the two tracks uploaded to the Tank Trouble group on 2026-10-15:

| Sound | Asset | Scene | Source file |
|---|---|---|---|
| Military Action | 105466502421683 | Battle | ROYALTY FREE Military Music Action (MUSIC4VIDEO) |
| Sports Rock | 134686168888980 | Battle | Fretbound - Energetic Sports Rock Trailer |

The earlier battle tracks were removed (Villain's Lair 1835323368, Ghost Ship 9043602056, Triumphant Return
1835176977, Major Event 1835835328), and so were the Pixabay tracks Energetic Drive 128303473745479, Upbeat Rally
106947292951404 and Full Throttle 111086613353503. Energetic Rock 78831950981415 and Power Up 118143263086564 are
uploaded but not in the game.

Entering or leaving a match fades the playing song out over 1.2 s and starts the other playlist. Swap in new music by
replacing the Sounds and keeping the attribute.

## Match sounds

| Event | Sound | Played by |
|---|---|---|
| Cannon fire | The weapon's `fire` sound at the firing tank | `ProjectileFxController` on `ShotFired` |
| Shell in flight | A quiet `Shell_Whistle` on the lead shell of every barrel shot of 0.8 s or more, its pitch rising with the shell to the top of the arc and falling with it, cut at the landing (`ShellWhistleLoop`, `ShellWhistlePitch`); `incoming` once per shot where sky-dropped shells start | `ProjectileFxController` |
| Blast | The weapon's `impact` sound at the blast, louder and lower for bigger radii; its `layer` on the first blast | `ProjectileFxController` on `BlastResolved` |
| Tank hit | `Tank_Hit` metal clang at the most damaged tank | `BlastResolved` hits that are not lethal |
| Tank destroyed | `Tank_Kill` at the dead tank | A lethal `BlastResolved` hit |
| Animal flung | `Animal_Fling` (one of four takes), plus each flung kind's own cry (`Scenery.Animals.Voices`: moo, cluck, gobble, chirp, growl, else a squeak), at most two per blast | `SceneryAnimals` on `BlastResolved` |
| Turn start | `Turn_Start` | Your turn begins (`Arena/Hud/HudTop`) |
| Turn warning | `Timer_Tick` | Each of your last 5 seconds |
| Match start | `Match_Start` | The round countdown reaching zero (`HudTop`) |
| Victory and defeat | `Match_Win`, `Match_Lose` | `ResultsController` |
| Transition doors | `Transition_Close` (doors start shutting), `Transition_Slam` (they meet), `Transition_Open` (they slide open) | `Arena/View/ScreenWipe` |
| Driving, aiming, picking | `Tank_Moving`, `Angle_Adjust`, `Weapon_Select`, `Weapon_ConfirmedSelected` | Arena HUD and input |

## Weapon sounds

- `Shared/Config/Weapons/WeaponSoundConfig` maps each weapon to `fire`, `impact`, an optional `layer` and `incoming`,
  optional `firePitch`, `impactPitch` and `volume`, and optional `cues`: extra sounds at moments of the weapon's own
  effect (`FxSound.Cue`). A weapon without an entry uses `Tank_Shot` / `Explosion`.
- Cues reuse the sounds below at other pitches, for example a squeaky-toy `Animal_Squeak` for Duck Drop's rubber duck
  and Kitty Litter's mew, `CoinPickup` for Piggy Plunge's coins, `Card_Flip` for duck flaps, `Boing` pitched up for
  quill twangs, cherries and the donut hole's hops, and a high `Fire_Pop` rattle for Warthog Run's guns. Most kits also
  have a cue on their after-beat (Bloom Boom's bud, Bubble Trouble's floaters, Goo Boo's ghost, Sprout Scout's ta-da,
  Tick-Tock's flying face, Wheelie Trio's hubcap, Yo-Yo's twinkle, Puppy Patrol's bone, Bunker Buster's falling
  rocks).
- Yo-Yo plays a `Boing` as it lands, a `Shell_Whoosh` as it shoots out and a lower one as it comes back, and a soft
  `Angle_Adjust` ratchet every 0.3 s while it rolls (higher on the way back); it used one `Angle_Adjust` tick per
  leg, which testers could not hear.
- A cue's `volume` scales its sound's level (times the weapon's `volume`), capped at `MaxClipVolume`. Cues stay at 1
  or below except Doomsday's nuke layers (up to 1.6), its headline boom.
- Middle sub-blasts of a chain play quieter and at most every `SubBlastGap` seconds, so the final blast always lands a
  full boom inside `SfxThrottle`'s cap.
- The arena camera sits hundreds of studs back, beyond any sound's roll-off, so world positions are folded into a
  small space just in front of the listener (`EarDepth`, `EarSpread`, `EarReach`): on-screen sounds stay loud and pan
  by screen side, and off-screen ones fade.

| Name | Id | Sound |
|---|---|---|
| Fire_Pop | 9117841602 | Airy pop with a thud, most light weapons |
| Fire_Heavy | 131068121289461 | Heavy tank cannon, most War weapons |
| Fire_Launcher | 12222065 | Rocket launch: marker and breach weapons, and Warthog Run |
| Flame_Whoosh | 7106659874 | Fireball whoosh, Dragon Sneeze |
| Boing | 2772396665 | Cartoon spring, Spring Chicken and Yo-Yo |
| Bubble_Pop | 9117183955 | Comic pop, bubble weapons |
| Pop_Small | 106984966606682 | Tiny pop, splitting weapons |
| Splat | 124719605934887 | Goo splat, Goo Boo and Bubblegum Boom |
| Zap | 9114277757 | Electric zap, Zap Bug and Skybreaker |
| Drill | 9117875267 | Drill burst, digging weapons |
| Mine_Beep | 80890994815283 | Warning beeps, Tick-Tock and Cookie Crumble |
| Pierce_Ding | 9126073001 | Bright ding, Unicorn Dart and Porcu-Pop |
| Dirt_Mound | 9118617342 | Dirt thump, Sprout Scout and Dirt Shark |
| Ghost_Wail | 129823359634605 | Ghost wail, Spooky Surprise |
| Blast_Small | 3149249837 | Small explosion |
| Blast_Big | 9114362626 | Big rumbling explosion |
| Blast_Doom | 94978851787238 | Deep cinematic boom: Bunker Buster's layer. Doomsday's nuke cues (Boom, Body, Rumble, Aftershock) layer it at 0.7 pitch with Explosion (0.55), Rock_Burst (0.6, +0.35 s) and Blast_Small (0.45, the aftershock) |
| Doom_Boom | 9125484367 | Deep reverberant boom with a rumbling tail (ProSoundEffects), Doomsday's layer |
| Rock_Burst | 9118577751 | Rocky explosive burst (ProSoundEffects), Bunker Buster punching through (a cue) |
| Metal_Clang | 9116887596 | Booming metal tank impact (ProSoundEffects), Steel Stampede's shell cracking open (a cue) |
| Jet_Pass | 9114377046 | Fast air-mass pass-by (ProSoundEffects), Warthog Run's jet (a cue) |
| Orbital_Whoosh | 9119380579 | Solar whoosh fly-by (ProSoundEffects), Skybreaker's satellite arriving (a cue) |
| Energy_Surge | 9116426815 | Oscillating energy burst (ProSoundEffects), Skybreaker charging its laser (a cue), and looped at 0.6 pitch as the laser's hum for as long as the beam is on (`Fx/Weapons/Skybreaker`, `SFXController:PlayLoop`) |
| Animal_Fling | 110155909255526, 70477990885226, 91975345493897, 525743689 | Cartoon fling and yeet takes from the Creator Store, an animal launched by a blast |
| Cow_Moo | 138223429 | Cow moo, pitched up when a cow is flung |
| Animal_Cluck | 77584650945481, 101833869886488 | Chicken clucks |
| Animal_Gobble | 188831155 | Turkey gobble |
| Animal_Chirp | 136598865488265, 70471553536780 | Bird chirps: parrot, toucan, flamingo |
| Animal_Growl | 9120039903, 9120040138 | Short tiger growls (ProSoundEffects): cheetah, panda |
| Animal_Squeak | 122646293717106 | Squeaky-toy squeak for every other animal |
| Tank_Hit | 9119072660 | Metal clang |
| Shell_Whoosh | 9126229715, 9126229267, 9126229700 | Airy whoosh-by (ProSoundEffects), played quietly |
| Shell_Whistle | 116150406781332 | Falling whistle (free Creator Store, Grummgus), 6 s; its steady 3.4 to 4.9 s stretch is played, re-pitched to the shell's height |
| Tank_Shot, Explosion, Tank_Kill | 98838885221462, 137394388266558, 73769357795201 | Defaults |

## UI sounds

| Name | Id | Played by |
|---|---|---|
| ButtonClick | 88442833509532 | Every GuiButton click |
| UI_Hover | 139800881181209 | Pointing at any button, or a gamepad selecting it (`SFXController`; not on touch, not a backdrop over half the screen); `UiMotion` hover |
| UI_Open | 15675024286 | `UiMotion.Open` (panels) |
| UI_Close | 15675028888 | `UiMotion.Close` |
| UI_Pop | 17815909162 | Medal gain, HUD badges, gift and daily claims, match found |
| Success | 90497703063099 | Success and purchase toasts, reward reveal |
| ErrorSound | 87519554692663 | Error toasts |
| Turn_Start | 100627295196919 | Your turn begins (`HudTop`) |
| Timer_Tick | 77099300996707 | Each of your last 5 seconds |
| Countdown_Beep | 9062373867 | Each second of the round countdown |
| Match_Start | 135309651997361 | The countdown reaching zero: a boxing bell |
| Claim | 91735091370012 | A claimed reward card (`RewardFly`, `GiftsController`, `LevelRewardsController`): the same chime as `Collect` |
| Collect, CoinPickup | 91735091370012, 4612375051 | Collecting a reveal or claiming a quest, played together |
| Chaching | 129022784031041 | The Jackpot Jamboree explosion style |
| Reveal_Burst | 9117841338 | A crate bursting open on the reward reveal (Pro Sound Effects "Pop Airy 1") |
| Reveal_Chime | 9048764475 | Rare and Epic rewards, BEST PICK (APM "Magical Meetup - Hit2") |
| Reveal_Jackpot | 1848281810 | Legendary rewards (APM "Everything Works Out - Tag2") |
| Reveal_Spin, Card_Flip | 119868279005714, 77158612385089 | Reveal cards dealing and flipping |
| Wheel_Win | 9038314266 | The Wheel Spin landing on its prize |

The reward reveal (`RewardRevealController`) also reuses `Transition_Close` and `Transition_Slam` for the item
dropping in, `Pop_Small` and `UI_Pop` rising in pitch with each tap, `Transition_Open` as the riser, `Blast_Small`
under the burst, `MoneyLand` and `Timer_Tick` for the count-up, `Angle_Adjust` as the wheel's ratchet tick, and
`Pierce_Ding` when the wheel lands.

`DEFINED` also holds `MoneyLand`, `Health_Gain` and the `Sticker_*` emote sounds. `Notification` is played (toasts,
and the sticker fallback) but not defined, so it sounds only if the place authors it under `SoundEffects`.

## Rules

- Assets must be public or owned by the universe's creator (user or group), or they will not load.
- Add a sound to `SFXController.DEFINED` and play it by name; a weapon's sounds go in `WeaponSoundConfig`.
- Respect the user's saved sound settings: every clip routes through the SFX sound group.
- Give a new sound a level and bus in `SoundMixConfig.Levels`. Keep cue volumes at 1 or below (only a headline boom like Doomsday's goes over), and give a sound that
  repeats fast (ticks, hovers, rattles) a `Throttle.Gap`.
