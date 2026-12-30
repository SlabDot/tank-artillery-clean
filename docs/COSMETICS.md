# Cosmetics

Tank skins and explosion styles: where each comes from, how equipping works, and how they are drawn. They change looks
only, never a shot, damage, speed or hitbox ([GAME_PLAN.md](GAME_PLAN.md#design-goals)). Tunables are in
[BALANCE.md](BALANCE.md#cosmetics-skinconfig-explosionconfig-skinflairconfig); prices and odds in
[ECONOMY.md](ECONOMY.md#crates).

- A skin is its own mesh tank (`Assets/TankModels/<id>`, [WORLD.md](WORLD.md#tank-models)).
- An explosion style is a death explosion: an authored effect (`Assets/ExplosionFx/<id>`) or a colour palette plus
  flying glyphs on the blast effects.
- The paid skins' extras are drawn by `Arena/View/SkinFlair` ([Skin extras](#skin-extras)).

## Data model

| Key (`ProfileTemplate`) | Shape | Meaning |
|---|---|---|
| `OwnedSkins` | `{ [skinId] = true }` | Skins the player owns beyond the free ones: crate wins, Skin Tickets, the VIP road and the VIP pass, the Level Up Crate, direct buys. Free skins and level unlocks need no entry |
| `EquippedSkin` | string, default `"Cardboard"` | The skin drawn on the player's tank |
| `OwnedExplosions` | `{ [explosionId] = true }` | Explosion styles the player owns beyond the free ones |
| `EquippedExplosion` | string, default `"ClassicKaboom"` | The death explosion of every tank the player destroys |

Configs (`Shared/Config`):

- `SkinConfig.Skins`: an ordered list of `{ id, name, description, extra?, free, tier, unlockLevel?, scheme }`.
  `scheme` holds `hull`, `turret`, `tread`, `wheel`, `spoke`, `barrel`, `muzzle`, `accent` colours, an optional body
  `material` and `accentNeon`. `SkinConfig.TierColors` tints the TANKS cards and rarity names.
- `ExplosionConfig.Explosions`: an ordered list of `{ id, name, description, free, tier, unlockLevel?, palette?, glyphs,
  glyphColors, sound? }`. `sound` plays over `DeathBoom` when the style goes off. `palette` holds `fireball`, `hot`,
  `ring`, `sparks`, `smokeDark`, `smokeLight`; when it is nil the weapon's own colours are kept (ClassicKaboom).
- Both have `Default`, `Get(id)`, `Exists(id)` and `IsFree(id)`.

Ownership rules (`CosmeticService`, which reads the saved `Xp`):

- A free item without an `unlockLevel` is owned from the start. An item with an `unlockLevel` is owned once the account
  reaches that level.
- Scrapyard comes from the Level Up Crate that level 2 pays; anyone already level 2 or higher who does not hold that
  crate is given it on join.
- On every profile load `CosmeticService` writes Wooden, Pencil, Snow and Roadwork into `OwnedSkins` for an account
  past levels 6, 18, 38 and 70, so accounts from when those were level unlocks keep them.

## Ids

The economy grants items by writing these exact ids into `OwnedSkins` / `OwnedExplosions`. Never rename or remove a
shipped id: saves store it.

| Skin id | Tier | Comes from | Look now | Art-pass description |
|---|---|---|---|---|
| Cardboard | Common | Free from the start | browns, red caps, tape beige | Taped cardboard body, bottle-cap wheels, and a paper-tube cannon |
| Scrapyard | Common | Level Up Crate (level 2), Skin Crate | rust and grey metal | Rusty metal panels, mismatched wheels, and an exhaust-pipe cannon |
| Wooden | Common | Skin Crate, VIP road 1 | wood planks, iron bands | Plank armor, wooden wheels, and a barrel-shaped turret |
| Brick | Common | Free at level 10, Skin Crate | red, yellow, blue, green blocks | Colorful building-block body with studded treads and a blocky cannon |
| Pencil | Rare | Skin Crate, VIP road 8 | pencil yellow, eraser pink | Eraser turret, pencil cannon, ruler side panels, and sharpener wheels |
| Garden | Rare | Skin Crate, VIP road 26 | terracotta, leaf green | Flowerpot turret, watering-can cannon, and leafy vines around the body |
| Snow | Rare | Skin Crate, VIP road 38 | snow white, ice blue, carrot orange | Packed-snow body, ice treads, and a carrot-shaped cannon |
| Burger | Epic | Skin Crate, VIP road 52 | bun, patty, lettuce, fries | Burger-bun turret, stacked ingredient armor, and a french-fry cannon |
| Roadwork | Epic | Skin Crate, VIP road 70 | construction yellow, cone orange | Yellow construction body, traffic-cone cannon, and striped hazard panels |
| Bumper | Legendary | Skin Crate, VIP road 90 | pink and blue, rubber trim | Rounded bumper-car body, rubber trim, and a tall flag antenna |
| Pirate | Rare | Premium Skin Crate, Skin Crate jackpot, the VIP pass, Skin Tickets, Robux | ship wood, brass | Mini pirate ship on treads, brass cannon, and a crow's-nest turret. Extra: swaying pirate flag and a cannon-smoke puff |
| Balloon | Epic | Premium Skin Crate, Skin Crate jackpot, VIP road 45, Skin Tickets, Robux | balloon brights | Body, turret, and cannon made from twisted balloons. Extra: wobbly balloon parts and a confetti muzzle burst |
| Pixel | Epic | Premium Skin Crate, Skin Crate jackpot, VIP road 95, Skin Tickets, Robux | voxel brights, glowing accents | Chunky voxel body with stepped treads and a pixel cannon. Extra: animated pixel accents and square smoke particles |
| Arcade | Legendary | Premium Skin Crate, Skin Crate jackpot, Skin Tickets, Robux | dark cabinet, neon pink and cyan | Retro arcade-machine body, joystick antenna, and neon cannon. Extra: animated turret screen and glowing tread strips |
| Dragon | Legendary | Premium Skin Crate, Skin Crate jackpot, Skin Tickets, Robux | deep red, gold, ember glow | Armored dragon body, a head-shaped cannon, folded wings, and a tail. Extra: moving jaw when firing and glowing ember vents |

| Explosion id | Tier | Comes from | Look now | Art-pass description |
|---|---|---|---|---|
| ClassicKaboom | Common | Free from the start | weapon colours, yellow star glyphs | Orange blast, chunky smoke, yellow stars |
| BubbleBurst | Common | Free at level 4, Blast Crate | blue, rainbow ring glyphs | Blue bubble, rainbow bubbles |
| SlimeSplash | Rare | Free at level 34, Blast Crate | lime green dot glyphs | Lime green blobs |
| FrostyFizzle | Rare | Free at level 14, Blast Crate | ice blue, snowflake and sparkle glyphs | Ice shell, snowflakes, blue sparkles |
| PetalPop | Epic | Blast Crate, VIP road 4 | pink, flower glyphs | Flower, colorful petals |
| PartyPoof | Legendary | Blast Crate, VIP road 46 | confetti colours, party glyphs | Confetti, balloons |
| GalaxyGulp | Rare | Premium Blast Crate, Blast Crate jackpot, VIP road 58, Purple Pack, Robux | purple, sparkle and star glyphs | Purple portal, galaxy |
| DragonHiccup | Epic | Premium Blast Crate, Blast Crate jackpot, Robux | fire and gold, sparkle glyphs | Rainbow fireball, golden sparks (authored `Assets/ExplosionFx/DragonHiccup`) |
| JackpotJamboree | Epic | Premium Blast Crate, Blast Crate jackpot, VIP road 88, Robux | gold, coin and star glyphs | Gold coins, stars, confetti |
| RoyalCatastrophe | Legendary | Premium Blast Crate, Blast Crate jackpot, Robux | pink and gold, crown and paw glyphs | Pink-and-gold, paw prints, crowns |

The Effect Crate (free road level 27) rolls the Blast Crate's odds. Every Skin Crate skin and Blast Crate explosion
also drops from the Universal, Rare, Epic and Legendary Crates. "Robux" means a direct buy, offered only to accounts
that can't open crates. A jackpot is a premium drop at a tiny chance in the Medal crate ([ECONOMY.md](ECONOMY.md#crates)).
The ODDS list and the reward reveal colour each item by its tier (`Shared/Util/Data/ItemRarity`).

## Equip flow

1. `CosmeticService` (server) runs on profile load (`PlayerProfile.OnLoaded`). It checks both equipped ids: an unknown
   or unowned id is saved back as the default. Then it sets the Player attributes `SkinId` and `ExplosionId` and sends
   `CosmeticsSnapshot`.
2. Server-set attributes replicate to every client, so each client knows how to draw every other player's tank and
   blasts. Tank rows also carry `skinId` and `explosionId`, which bots need.
3. The Weapons panel's TANKS tab (every skin, shown on your tank on the weapon range) and EXPLOSIONS tab send
   `RequestCosmetics` on open and `EquipLoadout { kind = "Skin" | "Explosion", id }` on EQUIP. Selecting a skin
   previews it without equipping it.
4. The server checks the kind, the id's type and length, that it exists, that the player owns it, and that the player
   is not in a round. It also rate-limits equips to one per 0.25 s. A refused equip gets a `Notify` toast and a fresh
   snapshot.
5. `CosmeticService` listens to `DataManager.Changed` for `OwnedSkins`, `OwnedExplosions`, `EquippedSkin`,
   `EquippedExplosion` and `Xp`. A purchase, crate drop, level-up or admin change re-validates, refreshes the
   attributes and pushes a snapshot, batched to one per frame.

`CosmeticsSnapshot`: `{ skins = { { id, owned, equipped } }, explosions = { ... }, equippedSkin, equippedExplosion }`,
in config order.

**Locked during a match:** equips are refused while `RoundService:IsInRound(player)`. The tank is built once when the
arena spawns, and a look that changes mid-match would make opponents lose track of who is who. The lobby UI is hidden
in a match anyway, so this only stops a modified client.

## Client display

- `TankModel.Build(skinId, parent, name, trackStuds?)` clones `Assets/TankModels/<skinId>`, scales it so its track is
  `trackStuds` long (the arena default is `TankConfig.BodySize.X` x 1.1) and rigs it.
- `TankModel.Pose` stands it on the ground: the body tilts with the slope, bobs and leans when driving, turns to face
  the aim, the small wheels spin with distance, and the cannon pitches about its `HeadCannon` joint and recoils along
  its axis. `TankModel.SetSkin` swaps the mesh on a built tank.
- The skin's `scheme` colours are not drawn; the models carry their own colours.
- Team readability: the name tag, health bar, turn marker, edge arrow and outline keep the side colour (yellow you,
  green teammate, red enemy, `TankViews`), whatever the skin.
- Wrecks char: every part blends to soot, neon stops glowing, the cannon droops, the body slumps and smoke rises. A tank
  killed on screen first shudders and flashes white (a `Highlight`, since the skins' colour comes from the mesh art)
  until the kill boom (`SceneryConfig.Fx.Kill.BoomDelay`). Then it chars, the hull jolts up, and the turret (`Head` and
  the cannon) is blown off in a backflip and lands askew on the wreck with a small bounce. The wreck burns for a few
  seconds while the smoke keeps rising. A tank that is already a wreck when it is first drawn (a resync, the victory
  scene) shows the settled wreck straight away.
- `TankViews` reads `SkinId` from each player when it builds the tanks. It re-checks once a second so a late attribute
  still lands. A player who left keeps their last look.

### Skin extras

`TankModel` rigs each skin's moving and glowing parts by name (`SkinFlairConfig`) and animates them every pose,
wherever the tank is drawn (arena, lobby, weapon range, Versus, victory stage); a wreck puts them back as authored. A
shot is a jump in the tank's recoil; on it, a tank in the arena's world throws its skin's barrel burst from the
weapons' own effect kits (`FxBursts`, `FxBits`, `FxLabels`), on top of the weapon's muzzle flash.

| Skin | Moves and glows | Shot burst |
|---|---|---|
| Pirate | The flag (`Bodyacc2`) sways about its pole | A big grey cannon-smoke puff with a smoke ring |
| Balloon | The hull, turret, cannon and both balloon tracks wobble, each at its own pace | Confetti |
| Pixel | The neon `Accent` pixel tiles on the hull sides blink in a chase | Square smoke (grey cubes drifting up) |
| Arcade | The tread chevrons chase, the neon strips (`*Neon`) breathe, and the turret `Screen`s cycle pink, cyan, yellow and green | None |
| Dragon | The wings flap, the `Tail` wags and the `Ember` vents flicker; the jaws (`MouthLower`, `MouthUpper`) snap open on a shot; on Dragon Sneeze it gapes while inhaling, then sneezes | Embers |

### Explosion styles

- `FxBlasts.KillBoom` plays the style, `ExplosionConfig.DeathRadius` big, when a shot destroys a tank, in the killer's
  style (`FxExplosionStyle.For`, the killer being `FxArena.lastShooter` when the lethal blast lands).
- Ordinary shell blasts all use the default style (`FxExplosionStyle.Default`) in the weapon's colours; a blast that
  kills shrinks to an accent (`Fx.Blast.OwnFxAccent`) so it never hides the death explosion that follows on the same
  spot.
- An authored `Assets/ExplosionFx/<id>` plays leaning `ExplosionConfig.CameraTilt` degrees toward the side-on camera (a
  `CameraTilt` attribute on the model overrides it). Without one, the palette tints the fireball, rings, embers and
  smoke, and the glyphs fly.
- The Weapons panel's EXPLOSIONS tab fires the default weapon at the range dummy and blows it up in the chosen style.

## Add a skin

1. Append an entry to `SkinConfig.Skins` with a unique `id` and a full `scheme`. Set `free`, `tier` and any
   `unlockLevel`.
2. Add its model as `ReplicatedStorage.Assets.TankModels.<id>`, set up as [WORLD.md](WORLD.md#tank-models) describes.
   Without one the tank falls back to the default skin's model.
3. If it is not free, have the economy sell or drop it by writing `OwnedSkins.<id> = true`.
4. Nothing else is needed: the TANKS tab, server validation and tanks pick it up from the config.

## Add an explosion style

1. Append an entry to `ExplosionConfig.Explosions` with a unique `id`, a `palette` (or nil to keep weapon colours), at
   least one glyph and one glyph colour.
2. Styles that are not free are granted through `OwnedExplosions.<id> = true`.

A removed id falls back to the default at the next load, but the player loses what they paid for.

## Art-pass notes

- The Pixel accents, the Arcade screens, the Dragon's ember vents and tail are plain parts (neon tiles, a union for the
  tail); the art pass may replace them with meshes of the same names.
- Explosions: bespoke multi-stage effects (portal swallow, bubble shell, coin fountain) belong in `FxExplosionStyle`,
  keyed by `explosion.id`. The palette stays the fallback for low graphics.
- Emoji glyphs render in their own colours; `glyphColors` only tints plain symbols.

## Open questions

- The designer brief says "5 free" explosion styles but lists 6 (ClassicKaboom, BubbleBurst, SlimeSplash,
  FrostyFizzle, PetalPop, PartyPoof). Four are free (ClassicKaboom from the start, the others by level); Petal Pop and
  Party Poof come from the Blast Crate and the VIP road. Confirm.
- The brief says "5 paid" but lists 4. Item #14 is missing, so a fifth paid style still needs a design.
- Should the name tag or health bar show the skin? Right now it stays team-coloured for readability.
- Paid tiers are display labels and Medal-price tiers only. Prices and crate odds belong to the economy lane.
