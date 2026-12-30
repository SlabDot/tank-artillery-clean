# UI Style

How screens look: colours, text, cards, buttons and motion. Follow it for every new or reworked screen so the game
reads as one. What each screen does is in [UI.md](UI.md); authored instance names are in [WORLD.md](WORLD.md).

## Colours

| Token | Value | Use |
|---|---|---|
| Ink | `21, 23, 28` | Every outline and drop shadow. Never a coloured outline: a purple outline on a purple card melts into it |
| White | `255, 255, 255` | Default text |
| Gold | `255, 196, 30` | Premium names and the few headlines that already use it (see [No yellow text](#no-yellow-text)) |
| Normal card | `30, 130, 235` blue | Free and Medal offers |
| Premium card | `122, 38, 214` purple | Robux offers |
| Robux button | `255, 17, 1` red | Anything that costs Robux |
| Medal button | `29, 255, 93` green | Anything that costs Medals, and CLAIM |
| Disabled button | `90, 96, 112` grey | LOCKED, CLAIMED, OWNED |
| Rarity | `WeaponConfig.Rarities`, `SkinConfig.TierColors` | Cards and names of items with a rarity: grey Common, green Uncommon, blue Rare, purple Epic, gold Legendary, pink Mythic |
| Team | `UiTheme` | Team 1 blue, team 2 red; free-for-all uses the per-seat palette `UiTheme.SeatColors` |

Owned items keep their card colour darkened 55% toward black, never a flat grey.

## Text

### Headline style

Use it for names, titles, prices and timers: anything a player should read at a glance.

- One solid fill: White, or Gold on premium cards. No gradient.
- The font is LuckiestGuy. A font with small holes in O, P, R, B and 8 (like the old custom headline font) fills
  them in under the Ink outline, so the letters turn into blobs.
- LuckiestGuy draws its letters high in the line (their middle sits at about 38% of the line, not 50%). Every label
  carries a `UIPadding` that nudges the text down by 12.5% of its line height: `PaddingTop` +n, `PaddingBottom` -n,
  so the text box keeps its size. Give a new label the same nudge, or its text sits high on the button.
- A `UIStroke` in Ink, `Thickness` 3 (2 on small text such as odds, counts and button labels), `LineJoinMode` Round.
- A hard drop shadow: a copy of the label named `<label>_shadow` (for example `title_shadow`, `name_shadow`,
  `timer_shadow`), Ink fill and Ink stroke, 3 to 4 px down, one `ZIndex` below. Code that sets a label's text sets
  its shadow's too.
- No background behind text: no pills, no dark plates. The outline and shadow carry it.

### No yellow text

- Never a flat yellow `TextColor3`.
- Never the plain top-to-bottom light-yellow to orange gradient (the `Gold` and `Legendary` look) as a default.
- Timers, prices and info lines use `White` (on a dark chip when the card behind is bright) or another non-yellow
  preset.
- Gold stays only on the few headlines that already use it.

### Gradient text (`TextStyle`)

Gradient text goes through presets: `TextStyle.Apply(label, style)` (`Shared/Util/Ui/TextStyle`) paints a label from
`Shared/Config/Ui/TextStyleConfig`. Never hand-make a `UIGradient` on text.

- A preset is a light top, a saturated middle and a deep bottom over white text, outlined in a very dark shade of
  the same hue instead of black. A preset with `stops` uses them instead (a "comic" style is a hard split at the
  middle).
- `TextStyle.ForName` maps a rarity word to its preset; `TextStyle.Nearest` picks the preset closest to a tint.
- Rarity names (EPIC, LEGENDARY...) are gradient text only, straight on the card, never on a pill or chip.
- Soft gradients are allowed on secondary text only (the daily reward names: white to `196, 222, 255`), never on
  headlines.

| Preset | Used for |
|---|---|
| `Common`, `Uncommon`, `Rare`, `Epic`, `Legendary`, `Mythic` | Rarity names (same keys as `WeaponConfig.Rarities` and the skin tiers), e.g. the Weapons panel's `tier_text`; Time Rewards gift names by their `RewardsConfig` `tier` (grey `Common` once claimed) |
| `Gold`, `Green`, `Red`, `Blue` | General colours; `Blue` for XP and page counters |
| `TitleGold`, `TitleGreen`, `TitleRoyal` | Shop offer titles: no pale top, so they stay rich on bright cards; Ink outline |
| `ComicGold`, `ComicSilver`, `ComicBlue`, `ComicPurple`, `Fire` | The reward reveal: amounts and prompts in `ComicGold`, the title and Legendary in `Fire`, tier names in their hue. The kill splash: K.O.! in `Fire`, OOPS! in `ComicPurple` (FRIENDLY FIRE! in `Red`) |
| `White` | Names and plain labels: solid white with only the dark outline |

The map title and the combo counter are tinted by code, and PERFECT SHOT! keeps its rainbow; every other authored
gradient text uses the nearest preset.

### Long names

Long names wrap onto two lines (`TextWrapped`, `LineHeight` 0.85) under a `UITextSizeConstraint`, so short and long
names read about the same size instead of long ones shrinking.

## Cards

- Art is the shop card (`explosion_card`'s image), **9-sliced** (`SliceCenter` 80, 80, 432, 400) and tinted by
  `ImageColor3`. Set its `ArtWidth` attribute (512); `LobbyShopController` keeps `SliceScale` right at any size.
  Never stretch card art. A wide stone plate (the match wind gauge) is 9-sliced the same way, its `ArtHeight`
  attribute keeping the edges' thickness at any height (`HudWind`).
- A rarity-coloured item card (the ODDS cards, the reward reveal's reel tiles) takes the item's own rarity colour
  from `Shared/Util/Data/ItemRarity`, so one item is the same colour everywhere.
- Layout, top to bottom: name, rarity, a big picture (the render, else the 3D model), the button. The title sits
  about 12-16% down; the button about 82-87% down, 55-75% of the card's width, never touching the edges.
- Item cards keep a soft white glow (`card_glow`, 35% transparent). Daily rewards have no swirl or glow behind them.
- Owned: card darkened, picture faded 50%, the green check (`owned_check`, art `Shop_OwnedCheck`) over the picture,
  and the button dimmed and reading OWNED.

## Buttons

- The frameless shop pill (`ShopBuyPillGrey`), tinted by kind (see [Colours](#colours)).
- Robux and Medal buttons show the icon on the left and the bare number centred in the rest
  (`ShopText.RobuxAmount`), never "R$" next to the icon.
- Buy buttons carry no ribbons or deal badges, and rows carry no FREE or PREMIUM labels.
- Button art is drawn at one shape; a button using it keeps that shape (`UIAspectRatioConstraint`), or the art
  stretches. The chunky pills are 3.556:1 (512x144): red `123987162329582`, blue `140346875373756`. The older blue
  `75701440690648` is 2.2:1 and only fits a 2.2:1 box. To check an art's shape, draw it with `ScaleType.Fit` in a wide
  box and measure, or find its PNG in the Roblox cache.

## List rows

A list of tasks (the Quests boards) is one wide row per entry, not a grid of small cards, so it reads and taps well
on a phone:

- The row is the card art at about 5.6:1, cell size set in pixels from the list's window by code (`QuestController`'s
  `fitCards`): sizes in scale are shares of the canvas, which then never grows and the list cannot scroll. The list
  shows about two and a half rows so the next one peeks out, with a 10 px white scroll bar.
- Left to right: the icon (about 12% of the width), the title left-aligned on top with the progress bar and reward
  under it, and the button column on the right.
- Every button in the column is the shop pill (`97438463078531`, `Stretch`, about 2.6:1) at the same height and
  centre line. Two side by side (SWAP and GO!) share the column; one alone (GO! with no SWAP, CLAIM) is one wider
  pill centred in it. A small caption (SWAP) may sit above a price pill; nothing else floats.
- States: open shows GO! (blue) and any price pill (green for Medals); finished shows CLAIM (green); locked shows a
  grey `90, 96, 112` LOCKED pill with a padlock; claimed stays in the list, sorted to the bottom, the whole row
  greyed (card tinted, icon, reward and bar 50% faded, text `175, 178, 188`) with a grey COMPLETED pill. No ticks.
- A board-wide action (NEW DAILY QUESTS) is a bar under the list, about 13% of the panel's height: a big icon, a
  White title with a grey line under it, and the same price pill as the rows on the right.
- A board without the bottom bar lets the list grow into its space (`TallPosition`/`TallAspect` attributes).

## Menus

The Play menu, Campaign and Quests share one look:

- A red and blue checker title band with the title on the left, the tabs as blue pills (the open one at full
  colour, the rest dimmed) and the red X.
- A dark slate body with rounded cards, Ink outlines and LuckiestGuy capitals.
- A short white section title, with any timer in `Blue` on the right.
- The action as a chunky button: green to play or claim, blue for GO! and replays, purple for Club and bots.

## Motion

Keep it subtle: cards cascade in when a page opens, a CLAIM label swells, the lit tab pops. Hover is a small grow
(1.04 to 1.06) with no tilt on bottom-row buttons. Nothing near the middle of the screen moves on its own all the
time. The motion each screen uses is described in [UI.md](UI.md#shared-behaviour).

## Working on a screen

- Read this doc first. Build in Studio, never in code: code only binds, fills and animates authored instances.
- Open the panel in Edit mode, fill it with real sample rows in every state (open, claimable, locked, claimed, and
  each tab), check it with a screen capture at phone and desktop sizes in mind (tap targets about 44 px or more), and compare screenshots.
- Keep layout in scale with aspect constraints; give an aspect-constrained part a real height, since
  `FitWithinMaxSize` inside a zero height shrinks it to nothing.
- When done, remove the preview samples, put tabs and labels back to their authored state, and leave the panel
  `Visible = false`. Save the place.
