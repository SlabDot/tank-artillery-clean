# Maps

The six battlefield looks: how a map is picked, how its layered backdrop and ground are built, and how to add one. A
map is purely cosmetic: the terrain heights come from the server's seed and `ArenaConfig` and are the same for every
map. A map changes only colours, the backdrop, decoration and the name shown at match start.

Related: [TERRAIN.md](TERRAIN.md) (the ground's shape), [BALANCE.md](BALANCE.md#scenery-and-effects-sceneryconfig)
(scenery rows), [WORLD.md](WORLD.md).

## How a map is picked

- The server sends `seed` in `ArenaState`. Every client calls `SceneryConfig.MapForSeed(seed)`, which picks
  `rotation[floor(seed) % #rotation + 1]` from the themes named in `SceneryConfig.Rotation`, in that order.
- The seed is uniform, so every map in the rotation has the same chance: today all six maps, 1 in 6 each.
- A campaign or daily stage names its own map, and `ArenaService` steers the seed until it lands on it.
- The ground (`Arena/View/GroundView`), the scenery (`ArenaSceneryController`) and the blast debris colour
  (`ProjectileFxController`) all use this one helper, so they always agree. Never index `SceneryConfig.Themes`
  directly.
- To playtest one map, set `SceneryConfig.TestMap` to its theme name: every match then uses it. Set it back to `nil`
  before publishing.
- Admins switch maps without editing code, from chat or the admin panel:
  - `/maps` lists the rotation and shows any pinned map.
  - `/map <name or number>` switches to that map at once, mid-round included, and keeps it for every later round.
    `ArenaService:PinMap` nudges the seed until it lands on the map and resends `ArenaState`; the ground and its craters
    are kept, because the seed only picks the look mid-round.
  - `/map random` unpins it. The pin is per server and is lost when the server shuts down.

## The six maps

Every map is a `"layers"` backdrop: layered parallax art over the 3D destructible ground.

| # | Map | Sky | Layers, far to near | Extras | Ground and underground |
|---|---|---|---|---|---|
| 1 | Moon Pop | Gradient, plus the starfield with ringed planet and moon as a full-resolution layer (1100) | Purple alien hills (950), blue alien terrain (700) | | Light blue edge over blue ground, purple rock; mineral streaks and crystals |
| 2 | Tropical Tumble | Cyan gradient (generated image) | Sea with two islands (950), orange dunes (700) | Palm cutouts at both edges | Lime edge over green grass, yellow and orange sand; shells and glowing pockets |
| 3 | Candy Canyon | Pastel blue to pink gradient (generated image) | Lilac mesas (950), pink cake cliffs (700) | Candy cane and lollipop cutouts at both edges | Pink frosting over chocolate; candy pieces |
| 4 | Frosty Fizz | Flat blue, plus the sky with sun as a full-resolution layer (1100) | Snowy mountains (950), pine snowdrifts (700) | Drifting cloud images | White snow over pale ice and cobalt; frozen bubbles and crystals |
| 5 | Dino Dig | Gradient, plus the sky with sun as a full-resolution layer (1100) | Red canyon with a volcano (950) | Cactus cutouts at both edges, drifting cloud images | Sand edge over orange sand and brown earth; fossils, amber and stones |
| 6 | Sunny Meadow | Bright blue sky (image) | Blue far hills, green rolling hills with bushes; image trees at both map edges | Four drifting cloud images, image trees (`Props`) | Warm brown soil; stones and roots |

- The art for maps 1 to 5 is 1672 x 941, upscaled to a 3344 x 1882 frame like Sunny Meadow's.
- Each set's `Offset` (Moon Pop 30, Tropical Tumble 20, Candy Canyon 40, Frosty Fizz 16, Dino Dig 40, Sunny Meadow
  30) lifts it so its hills show above the usual ground height (80 to 170). Their drifting clouds fly at 156 to 196
  studs, so they show at the widest zoom (its top is about y = 210).
- Every map has its own `SceneryConfig.VectorGrounds` entry (`vector`), so its ground is the mesh ground with colours
  picked from the art ([Mesh ground](#mesh-ground)). Only Frosty Fizz lays its foreground ground art on the dirt
  (`Texture`, for its icicles): the art straightened along its surface line, 30 studs deep and repeating every 80, so
  a crater cuts into its layers; below the strip the dirt is one flat colour read from the strip's last row
  (stretching that row down drew streaks). The other five maps have flat-coloured mesh ground in their art's colours,
  pulled back to the palette rule: their art was a flat colour anyway (Moon Pop, Candy Canyon), too loud (Tropical
  Tumble's yellow sand), or ended in a near-black row that filled half the screen (Dino Dig).
- Where the sky art has detail (Moon Pop's planet and stars, the suns on Frosty Fizz and Dino Dig), the sky sheet is
  only a smooth gradient and the full picture is a tiled layer at depth 1100 (`<Map>SkyArtT1..8`), because the sky
  sheet is stretched over 2048 x 1500 studs and would blur and squash it. Those tiles' rows are shifted down by the
  set's `Offset` in source pixels (5.97 per stud), so raising the land does not push the planet or sun off the top.
- Art maps have no edge posts (`SceneryBounds`): the camera stops at the map edges, so a post would only show as a
  strip down the screen edge.
- The art not used as a backdrop layer (each set's foreground ground, and Frosty Fizz's ocean waves and alpine valley
  composite) only served as a colour reference.

## Theme fields (`SceneryConfig.Theme`)

| Field | Used for |
|---|---|
| `name` | The map title at match start |
| `skyTop`, `skyMid`, `skyBottom` | Sky gradient, top to horizon |
| `orb` | `"sun"` (disc, glow, rays), `"moon"` (disc with craters) or `"none"` (every current map) |
| `sun` | Orb colour and the sky's glow near the horizon |
| `stars`, `clouds`, `critters` | Twinkling stars and part clouds (off on every current map); birds and the hot-air balloon (`critters`, on every map but Moon Pop) |
| `backdrop` | `"layers"` (layered image art, every current map), `"hills"` (ridges only), `"space"` (planet), `"ocean"` (sea at the horizon), `"islands"` (floating islands), `"sprites"` (uploaded flat art) |
| `layers` | The `SceneryConfig.LayerSets` entry a `"layers"` map draws |
| `vector` | The `SceneryConfig.VectorGrounds` entry for the mesh ground |
| `ridges`, `ridgeLayers`, `ridgeScale` | Ridge colours far to near; which of the three ridge layers to build (none on current maps); height scale |
| `accent`, `accentLight` | Planet body and highlight, sea deep and shallow colours, floating island rock and grass |
| `grassEdge`, `grass` | The surface edge line and grass band; `grass` also colours tufts, blast grass chunks and the title outline |
| `soil` | Up to three `{ color, thickness }` stripes under the grass; the last reaches down to y = 0 |
| `rock` | Flat `{ color, thickness }` strata below y = 0; the last reaches the bottom of the world |
| `dug`, `dugEdge` | The single dirt colour a crater cuts through, and its thin outline |
| `cap`, `dirt`, `fringe` | Painted grass, painted dirt and grass scallops for the part ground ([Part ground](#part-ground)) |
| `buried`, `buriedColors`, `glow` | Buried piece kinds (repeat a kind to make it more common), their palette, and the colour of glowing pieces |
| `decor`, `leaf`, `trunk`, `boulder`, `flowers` | Back decoration kinds (none on current maps) and their colours; front tuft flowers (empty list for none) |
| `post`, `lamp` | Map edge posts and lamps |
| `ambient`, `tint` | Lighting ambient and the colour grade tint |
| `haze` | Transparency of the backdrop's haze veil (default `Layered.Haze.Transparency`); lower is hazier |

- Surface decor kinds (`Arena/Fx/SceneryPlants`): `tree`, `pine`, `rock`, `palm`, `plant`, `coral`, `lollipop`,
  `gumdrop`, `crystal`, `bloom`.
- Buried kinds (`Arena/Fx/SceneryBuried`): `stone`, `root`, `streak`, `crystal`, `shell`, `spiral`, `pocket`, `fossil`,
  `amber`, `bubble`, `candy`, `fleck`, `pod`, `fossilcoral`. `crystal`, `pocket`, `amber`, `fleck` and `pod` glow and
  pulse.

## Layered image backdrops (`"layers"`)

A `"layers"` map names a set in `SceneryConfig.LayerSets` through its `layers` field. A set has a `Sky` image
(stretched over the sky sheet, which follows the camera), an optional `Source` (the art's frame size, default 1920 x
1080), `Layers` listed far to near, and optional `Clouds`, `Cutouts` and `Props`.

- **Frame.** At the widest zoom every layer lines up as the original picture: a layer `Depth` studs back is scaled by
  `(EyeDistance + Depth) / EyeDistance` about `PivotY` (`Scenery.Layered`). Closer in, nearer layers slide faster
  than far ones, which gives the parallax.
- **Lens.** Every depth here is authored for the match camera's 20-degree lens (`Fx.Camera.Fov`). A wide lens was
  tried to keep the map inside low graphics levels' draw distance, but the playfield's few-stud layer offsets (ground
  mesh, rock, decor) and the ground's thickness then show in perspective as seams and side walls; the arena is drawn
  shrunk instead ([Drawn scale](#drawn-scale)).
- **Sky fallback.** At graphics level 1 even the nearer backdrop can pass Roblox's draw distance, so for the match
  `SceneryLighting` swaps the place's `Sky` for one whose six faces are the set's `Sky` art (a skybox is never cut by
  distance), and puts the place's own back after.
- **Depth.** Layers sit at 700, 950 and 1100 studs back (before the lens scale). A deep layer barely grows when the camera zooms in on a tank,
  so it stays sharp; a shallow one would show only a small blown-up slice. The sky sheet (`Scenery.Sky.Depth`, 1200)
  must stay behind the deepest layer.
- **Tiles.** Roblox shrinks any upload larger than 1024 pixels, so each layer is cut into tiles of at most 1024 x 1024
  at full resolution; each tile is its own row with its `Rect` in the source frame. A layer whose art stops short of
  the frame bottom should be filled down to the bottom in its own colour, or the sky shows through under it.
- **Offset.** A set's optional `Offset` moves its whole frame down (negative) or up in studs. Tune it with the widest
  view: the art's hill line should sit above the usual ground (80 to 170), or the ground hides it.
- **Map width.** `Scenery.Layered` is sized for the widest zoom of the current map (600 studs, camera about 958 studs
  back). When the map's width changes, scale `FrameWidth`, `FrameBottom`, `PivotY`, `EyeDistance`, every set's `Offset`
  and its clouds' heights and widths by the same factor, or the art stops short of the view's edges. Bigger matches
  play on wider maps (up to 1000 studs); for those `SceneryBackdrop` grows every layer evenly from its bottom edge by the
  extra width instead (the camera can zoom out further there), so the art stays tuned to the base map.
- **Soft focus.** The art is blurred and hazed so it reads as background behind the sharp playfield. Roblox has no
  image blur, so each tile is drawn again `Soften.Taps` times in a ring `Soften.Pixels` away (scaled by depth), each
  copy at 1 / (k + 1) opacity so every sample weighs the same. More than 4 copies on a 20-tile map overflows the
  SurfaceGui budget and whole tiles vanish. A sky-coloured veil (`Haze`) sits in front of the art and its clouds, its colour the theme's `skyBottom` (a pale,
  low-saturation version of the sky, never the saturated sky itself) and its strength the theme's `haze`;
  cutouts and props stand in front of it and stay sharp.
- **Low-resolution art.** Art under about 1920 pixels wide blurs when the camera zooms in. Upscale it before tiling,
  and push its layers deeper. Maps 1 to 5 are upscaled 4x with Real-ESRGAN (`realesrgan-ncnn-vulkan`, model
  `realesrgan-x4plus-anime`) and scaled down to the 2x frame, which keeps flat cartoon edges clean; plain Lanczos leaves
  soft, jagged edges. Sunny Meadow's source is 1672 wide, upscaled to 3344.
- **Clouds.** A set's optional `Clouds` lists cloud images that drift with the wind and wrap around, each at a random
  depth, height and size.
- **Cutouts and props.** `Cutouts` are image cards stood on the ground just behind the tanks (`Sprites.CutoutZ`,
  `CutoutSink`). `Props` scatters image trees (or any cutout) on the ground behind the tanks, at least `MinGap` apart,
  footed on the lowest ground under them; a crater under a prop removes it, and mirrored copies of each image double
  the variety.
- **Colour.** Image-backdrop maps use `Scenery.Lighting.Art`: even light, and the place's own colour correction,
  bloom, sun rays and depth of field switched off and its exposure compensation set to 0 for the match, because they
  wash out the unlit art. Each map has its own calming grade (`Art.Grades`: less saturation, a little darker), kept on
  at low graphics. Palette rule: big areas (sky, backdrop, ground) stay muted and mid-bright; full-strength colour is
  for tanks, shots and UI. No neon lime, pure white or lemon yellow on large surfaces: sand is tan, snow is pale
  blue-grey, grass is a mid green. Pick `grassEdge`, `grass`, `soil`, `rock` and `dug` from the art, then pull them
  back to that rule.
- **Craters on art maps.** A theme with `dug` turns everything a crater cuts through (grass and the upper soil stripes)
  into that one dirt colour, outlined by a thin `dugEdge`, so a crater reads as a clean bite out of the dirt. Put darker
  art layers in `rock` (flat strata below y = 0), not in `soil`, so they stay flat like the art instead of following
  the surface.

## Mesh ground

`Arena/View/GroundMesh` draws the ground when `Scenery.Ground.Mesh.Enabled` is on and the theme names a `vector`
ground; every current map does.

- It is five flat-coloured editable meshes: `Dirt`, `Crust` (the crater crust, its own mesh so a textured dirt never
  tints it), `Grass` (with its tufts), `Scallops` (under the grass) and `Rims` (the scallops' rims). The engine caps
  one editable mesh at 20,000 triangles, so the layers are split, stacked a hair apart toward the camera. On the widest
  maps the scallops and rims are drawn with fewer sides to stay under it.
- A `VectorGrounds` entry's optional `Texture` is laid on the dirt (Frosty Fizz).
- Grass thins out and the crater crust thins in over `Spill` studs past dug ground; ground must drop at least
  `DigDepth` in one blast to lose its grass.
- Every editable mesh is frozen to a fixed-size copy once built (`GroundMesh.Freeze`): the client's budget charges a
  growable mesh as a full 20,000-triangle one, so only about 8 fit, and rock chunks are rebuilt one at a time.
- The whole arena is drawn at `ArenaConfig.ViewScale` (1/32) of its size; see [Drawn scale](#drawn-scale).
- Editable meshes work in Studio, or in a published game with "Allow Mesh & Image APIs" on. If the engine refuses one,
  `GroundView` logs why and draws the [part ground](#part-ground) instead.

## Drawn scale

Low graphics levels (phones on Automatic drop to them) stop drawing anything whose nearest point is more than about
300 studs from the camera. A playtest at level 1 measured this, and 12,000 extra parts on screen did not shorten it.
The full-size arena has its camera up to about 1,900 studs back and the backdrop about 1,100 behind the playfield, so
phones lost the ground, the tanks and the background.

So the client draws the arena shrunk by `ArenaConfig.ViewScale` (1/32) about its origin, with the camera shrunk along
with it. The picture is the same, but the farthest backdrop sits about 100 studs from the camera. Gameplay, the
server, every config and all client maths stay full size:
- `Arena/Fx/ArenaScale` converts only where a value meets an instance:
  - `Out`/`OutFrame` for positions and frames, and `In`/`InFrame` for anything read back;
  - `Studs`/`Vector` (and `Unstuds`/`Unvector`) for lengths and sizes;
  - `Screen` to project a full-size point;
  - `Fit` to shrink an authored clone. `Model:ScaleTo` covers parts, attachments, particles, beams, trails, smoke,
    fire, billboards, sound roll-off and textures; `Fit` also does light ranges and file-mesh scale.
- The shared builders take full-size values and draw shrunk: `SceneryParts`, `FxPartPool.Take`, `FxMover.Queue`,
  `ArenaContext.MakePart` and `FxArena.Tween` goals.
- A tank is drawn shrunk once it is marked with `TankModel.InArena`. Its `Muzzle` still answers in full size.
- `ArenaController`, `ArenaSceneryController` and `ProjectileFxController` set the scale for a match.
  `ProjectileFxController:BeginStage` sets it back to 1, so the lobby weapon range draws at full size. Viewport scenes (the Versus intro) are never shrunk.

## Part ground

The fallback ground, built from parts when the mesh ground is refused.

- Bands follow the surface line: grass edge, grass, then the map's `soil` stripes. When a crater lands, the ground
  reshapes and the stripes follow the crater's new outline.
- **Painted grass.** A theme with `cap` names a strip in `SceneryConfig.GrassCaps`: the art's grass cap, straightened
  along its surface line and crossfaded so it tiles. It is drawn as one Beam per drawn grass span between attachments
  shared with the neighbours, so the ribbon bends smoothly along the ground (the Beam image is the strip turned on its
  side, since a Beam lays an image's rows along its length). Each beam's texture offset comes from its x and its repeat
  length is stretched by its slope, so the pattern lines up across spans and after digs. Dug spans switch their beam
  off; where grass meets dug ground a rounded end piece (`Ends`) rolls it off the rim. Under painted grass the flat
  bands are dirt-coloured, and the theme's 3D tufts are skipped.
- **Painted dirt.** A theme with `dirt` names a tiling image in `SceneryConfig.DirtArts`, laid as a `Texture` on the
  ground's parts and on the wedges' triangle faces, offset so it is pinned to the world (repeats every `TileStuds.X`
  sideways, top row at `Top`). The dirt follows the real ground outline with no steps, its strata stay at fixed
  heights, and craters cut straight into it. A textured slab continues it below y = 0 to the bottom of the image.
  Sunny Meadow's tile is 1024 x 1024 over 120 x 140 studs.
- **Grass fringe.** A theme with `fringe` gets scalloped discs along the bottom of its grass; dug ground loses them. No
  current map sets it.
- Painted-grass themes also skip the blast scorch tiles.

## Image backdrops (`"sprites"`)

No map in the rotation uses this style; the builder and `Scenery.Sprites` stay for reuse. A `"sprites"` map draws its
background from uploaded images (`ImagesConfig.Backdrops`) instead of parts. Back to front:

1. **Sky**: the usual sky sheet; set `skyTop`, `skyMid` and `skyBottom` to the art's sky colour, with `orb = "none"`
   if the sun is in the art.
2. **Sea art** (`Scenery.Sprites.Sea`): the sea image as full-resolution `Tiles` at `Depth`, `Width` studs wide, placed
   so the art's horizon (`HorizonAt`, a fraction from the image top) lands on `Horizon`. A plain sheet of the theme's
   `accent` fills around it, so `accent` must equal the image's edge colour. Crop the art so its left and right edges
   are plain sea and sky.
3. **Cutouts** (`Scenery.Sprites.Cutouts`): image cards stood on the ground just behind the tanks at `CutoutZ`. A blast
   never removes them; after a crater they drop onto the new ground. Keep them outside the spawn slots
   (`ArenaConfig.SpawnInset`). A negative `X` counts back from the right edge.
4. **Front ground**: always the destructible ground. Ground art is only a colour reference, because the shape comes
   from the seed.

Image cards are unlit (`LightInfluence = 0`), so they show the art's exact colours. To change art, upload the cropped
PNG, put the new id in `ImagesConfig.Backdrops`, and update the tile `Rect`s or the cutout `Aspect` (width / height in
pixels).

## Underground layering rules

- **Above y = 0 the ground can be dug** (down to `ArenaConfig.MinHeight`). Never put decoration in the diggable bands:
  it would float or be cut off after a blast. Anything buried lives below y = 0.
- **Below y = 0 nothing is ever dug**, so it is built once: flat `rock` strata across the whole width, then the buried
  pieces in front of them (`Scenery.Underground`), kept at least `TopGap` plus their own size under y = 0.
- The camera never looks below about y = -140 or outside x = 0 to the map width (`Arena/View/ArenaCamera`). It opens on
  the whole map (`CAMERA_OPEN_ZOOM` 1); the wheel and pinch zoom in. `Underground.Bottom` stays above that.
- There is never water under the playfield. The sea on Tropical Tumble is a flat backdrop far behind the terrain.

## Performance budget

- Every scenery part is anchored, non-colliding, non-queryable, non-touchable and casts no shadow. Decorative counts
  scale down on touch screens and low graphics through `FxQuality`.
- The backdrop is image layers, cutouts and props (`ImagesConfig`), the ground is the mesh ground, and the animals are
  `Assets/Animals` models, so a map uses few parts. The part ground, when it is the fallback, is the biggest part cost
  (about 2,600 parts).
- Part counts for the six maps have not been measured. Keep every map at or under about 2,800 parts.

## Previews in Studio

There are no saved previews: the old `Workspace.MapPreviews` copies of earlier map designs were deleted because they
replicated to every player. Build a preview in edit mode with the real scenery modules when needed, and delete it (or
move it to `ServerStorage`) before publishing.

## Adding a map

1. Append a theme table to `SceneryConfig.Themes` with every field above, and its name to `SceneryConfig.Rotation`.
   Appending changes which seed shows which map, and keeps the pick uniform.
2. Add its `LayerSets` entry (sky, layers, clouds, cutouts, props) and its `VectorGrounds` entry.
3. Reuse existing decor and buried kinds where you can. A new kind is a builder function in `SceneryPlants` or
   `SceneryBuried`, added to its `Builders` table. Keep it to about six parts and inside `SceneryBuried.Reach` studs of
   its centre.
4. A new backdrop style goes in `Arena/Fx/SceneryBackdrop`.
5. Add the map to the tables above and check its part count against the budget.

## Open questions

- Dirt chunks thrown by blasts still use the fixed brown `Fx.Debris.Colors` (grass chunks already use the map's
  `grass`); they could use the map's `soil` colours (effects lane).
- Should the server choose normal matches' maps too (for example to show the map in the lobby or avoid repeats)? It
  already steers the seed for stages and admin pins; normal matches follow the seed, so repeats happen by chance.
