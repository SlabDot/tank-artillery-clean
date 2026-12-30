# Icons

The art that is uploaded, the art still to make, and how to make and upload it. Tick a row once its asset id is in
`Shared/Config/Ui/ImagesConfig.luau` (or in the authored attribute that uses it).

## Art rules

- All art is a 512 x 512 PNG on a transparent background, cartoon style to match the LuckiestGuy UI.
- **Tintable bases** (card backgrounds, buttons): plain white fill, no baked-in outline or colour. Code or Studio sets
  `ImageColor3`, so one image covers every colour.
- **Icons** (items, weapons, currency): full colour; a thick dark outline is fine; readable at 48 px.
- Name each upload after its config id (`WeaponCrate`, `PopShot`) so it maps straight onto the config.

## Making art tintable and uploading it

1. `python tools/scripts/tintable_image.py grey in.png out.png` keeps the shading (bevels, dots, shine) in greyscale;
   `white` keeps only the shape and fade. Code or Studio then colours the image with `ImageColor3`.
2. Upload it to the group that owns the game (Studio, or the Open Cloud Assets API), so it loads live with no extra
   permission. An image on a personal account has to be shared with the experience first.

## Uploaded

All to the group.

| Asset | Id | Used by |
|---|---|---|
| RewardCardGrey | 108535605149692 | Time reward gift cards; fits the daily day cards too |
| CrateToyBox | 75760783927233 | `ImagesConfig.Crates.Weapon`, `Rewards.WeaponCrate` and `VictoryCrate`; the Weapons panel's `crate_button/crate_icon` (authored) |
| CrateWarthog | 76527536159990 | `Crates.War` |
| CrateGreenTank | 71420990809728 | `Crates.FreeSkin`, `Rewards.LevelUpCrate` |
| CrateOrangeTank | 93108744378713 | `Crates.Skin` |
| CrateDynamite | 116648859686465 | `Crates.FreeExplosion`, `Rewards.ExplosionCrate` |
| CrateRocket | 91391278735090 | `Crates.Explosion` |
| CrateGreenPlain | 72065407991858 | `Rewards.UniversalCrate`, `Rewards.CardboardCrate` |
| StatusCross / StatusWait | 97904864318242 / 137650929624580 | Play-again player rows and map-vote strip: `status` `OutImage` / `WaitImage` attributes (round badges matching the green check 126899922252253) |
| HudBarFillWhite | 76668463399736 | The top HUD's health fill, rebuilt white (with its lighter top edge) from the green `99338737099708` so code can tint it by side |
| Variety_Red / _Yellow / _Pink / _Blue | 71599170959511 / 106704244516023 / 72319401135687 / 130296927137309 | Renders of the Variety balls, uploaded for later use (not referenced yet) |
| Variety | 126586857847569 | The Variety weapon's icon (`ImagesConfig.Weapons.Variety`): its four balls rendered from `Assets/WeaponModels/Variety_*` in a ViewportFrame, keyed off green, Ink outline. Its own image, as both weapon sheets are full |
| PowerBubbleLabel_x2, PowerBubbleLabel_x3 | 138341055889451, 92297130985036 | The `text` particle on `Assets.FieldFx.PowerBubble2` / `PowerBubble3`: "x2" / "x3" in white Arial Black with a dark outline (256 px). They replace 71075223022046 and 135177777127126, which belonged to another account and never loaded in the game |
| ArmorBarFillBlue | 72972672062929 | The match header's armor bar fill (`ArmorBar/Fill`): the red bar art 91680558615060 with red and blue swapped, so armor reads blue like the bottom HUD's |
| TimerTabWhite | 96360368159687 | Gift `time_label` |
| RewardCardBigGrey | 119759947196812 | Big day 7 card (not placed yet) |
| RewardWheel | 91338435221405 | Eight-slice prize wheel on the `LobbyReveal` screen (Wheel Spin) |
| RevealRays | 124031806468758 | Sunburst behind the reward reveal (white, tinted per tier) |
| TerrainCardClassic, TerrainCardHilly, TerrainCardSpiky | 79654344117110, 127135407549696, 127124027040425 | Terrain vote cards (`ImagesConfig.Terrain`), drawn from the styles' ground shapes |
| TerrainVoteBackdrop | 107234804590587 | `MatchVote` backdrop behind the panel |
| RevealGlow | 128884966979412 | Soft radial glow behind items and cards |
| RevealSparkle | 130096419983049 | Four-point sparkle particle |
| RevealWheelWin | 75894402271626 | Glowing wedge over the winning wheel slice |
| RevealHub | 83745674096460 | Glossy round SPIN button in the wheel's middle (greyscale, tinted gold) |
| RevealPointer | 92424813033139 | Pin pointer above the wheel (greyscale, tinted gold) |
| RevealRing | 79556143898887 | Shockwave ring |
| PartyStar | 105080509100418 | Level star on party player cards (white, tinted per level tier; circumcentred so the number sits in the middle) |
| PartyPlus | 137845014768865 | Chunky outlined `+` on empty party seats |
| WindChevron | 126247664992633 | Wind gauge chevrons (white with a dark outline, tinted by wind strength) |
| ModeCardRedLit / BlueLit / FfaLit | 125030288939527 / 121219700013780 / 118972160326991 | Lightened game-mode card backgrounds (hover state), from the cached originals |
| Shop greyscale: ShopCardSquareGrey 119328362198507, ShopOfferCardGrey 95980345846978, ShopBundleCardGrey 76447680760465, ShopCrateRowGrey 97535635600676, ShopDropCardGrey 86576911815125, ShopTabGrey 110109215336889, ShopBuyPillGrey 97438463078531; ShopRobuxIcon 91325482617223 (white on a dark backing, from Studio's `robux@3x.png`) | | Shop cards, crate rows, tabs and buy buttons, tinted in Studio. Made from the cached originals by brightest channel (not `tintable_image.py`'s luminance curve, which washes out the dark card tops) |
| Explosion icons (`ImagesConfig.Explosions`): ClassicKaboom 112743159314299, BubbleBurst 140175014302615, SlimeSplash 94059850787388, PetalPop 82555774306616, GalaxyGulp 122328701299604, DragonHiccup 84322754773553, JackpotJamboree 114623674652160, RoyalCatastrophe 83306809270141 (512 px) | | Shop explosion cards, crate drops, the Weapons panel's EXPLOSIONS tab |
| HUD menu icons (`menu_icon` on the left HUD buttons): Leaderboard 130714661570328, Profile 118027439259226, Quest 117287856138425, Rewards 87230805366854, Training 71074030515723. Item icons: PickCard 114831269150086, SkinTicket 95305952326098, WheelSpin 84749144477143 | | Authored in Studio: the HUD buttons, and the `Icon_<item>` attributes on `LobbyInventory` `item_card`, `LobbyReveal/Reveal` and every time-reward `reward_icon` |
| UI art: RarityGlowStrong 108607534084670, StatDamage 138347138306759, StatRadius 71807061270186, StatAmmo 126489361697471, WhitePill 83458778075438, WhiteBar 131509669580597 (all white, tinted in Studio or code) | | The weapon screens' rarity glow, stat icons, level pills and XP bar fill |
| RangeBackdrop 102654967381325 (1024 x 576, drawn to the range window's place on screen: x 0.37..0.975, y 0.13..0.62) | | The Weapons panel's backdrop around the LIVE PREVIEW window; redraw it if the window moves |
| Reward and crate art (`ImagesConfig.Rewards` by item id or grant kind, `ImagesConfig.Crates` by shop crate id) | | Every reward list (time gifts, shop daily, level road, reveal, inventory, campaign prize, offers) and the shop crate rows. A screen's own `Icon_<key>` attribute is only a fallback; change art here, not per screen |
| Weapon renders (all 35) and tank skin renders (all 15) | | `ImagesConfig.Weapons`, `ImagesConfig.Skins` (read through `ImagesConfig.Skin(id)`): weapon and skin cards, the weapon hand, the match weapon grid. Cards fall back to the 3D model only when a render is missing |
| The loading screen's tank, 124843858429488 | | `ReplicatedFirst.Loading.content.Bar.Tank` (authored in the place): its own side-on tank render, not a skin icon |

## Sprite sheets

Weapon, tank-skin, tank-class, sticker and HUD menu icons live on five 1024 x 1024 sheets in the Tank Trouble group:
a 4 x 4 grid of 256px cells, each icon the 240px square inside its cell with a clear 8px border (no bleeding). The
originals, the sheets and `layout.json` (every icon's sheet, x, y) are in `~/Downloads/TankGame_Icons_256/`.

| Sheet | Id | Icons |
|---|---|---|
| WeaponsA | 88051299638830 | 16 weapons |
| WeaponsB | 127406966525122 | 16 weapons |
| Skins | 117253721230000 | 15 tank skins (1 free cell) |
| Extra | 77389307047106 | YoYo, ZapBug, ZippyZipper, the 5 tank classes, 8 menu icons (Leaderboard, Pick Card, Profile, Quest, Rewards, Ticket, Training, Wheel) |
| Stickers | 110889130932411 | 10 stickers (6 free cells) |

- `ImagesConfig.Weapons`, `.Skins`, `.Tanks` and `StickerConfig` images read `"<sheet>#<x>,<y>"`
  (`ImagesConfig.Sheets`, `ImagesConfig.SpriteSize` = 240). Show any of them with
  `Shared/Util/Ui/IconArt.Apply(label, art)`: it sets `Image` plus the crop, and clears the crop for a plain image.
  Setting a sheet string straight into `.Image` shows nothing (and `ErrorReporterController` logs the failed asset).
- The HUD's `menu_icon` images point at the Extra sheet with their crop set in Studio.
- Particles can't crop a sheet, so the floating emoji textures (`Assets.Emojis.*.Attachment.em`) use 256px singles,
  re-uploaded to the group (`Emoji256_Sticker1`..`10`): 82823696542847, 99796596831379, 115746484116298,
  137832975149553, 70639897542489, 70544008179359, 138894755490017, 86830447922592, 74612114924578, 119482025644030
  (Sticker1-9, then 10). The old sticker ids were owned by other accounts and may not load live.
- Studio guis that had a weapon or skin id set directly (116 places) use the 256px singles `Icon256_Weapon_*` /
  `Icon256_Skin_*` in the group; code overwrites most of them at runtime through IconArt.
- Adding an icon: put its 512px original in `originals/<group>/`, add it to a free cell (or a new sheet) with the
  packer, upload the sheet, and update `ImagesConfig.Sheets` plus the icon's `sprite(...)` entry.

## Still needed

### Daily reward bases

The day cards (`LobbyShop/Shop/Background/shop_scrolling/days`) use baked art with an outline. These would replace
them so the card colour can change in code (claimed, today, locked).

- [ ] `DayCard`: white rounded card, small day (`day_1`..`day_6`)
- [ ] `DayCardBig`: white rounded card, big day 7
- [ ] `ClaimButton`: white pill button with a soft bottom shade, no outline
- [ ] `CheckMark`: claimed tick shown over a claimed day
- [x] `LockIcon`: the Creator Store padlock image 15117261700 on the time reward cards (`lock_icon`); reuse it for
  daily days not reached yet

### Reward item icons

The day cards read `Icon_Medals` for Medal days (days 1 and 6) and an item's own icon otherwise. Still missing their
own icon (they fall back to crate art: the reveal has no `Icon_CardboardCrate` or `Icon_PurplePack`):

- [ ] `CardboardCrate`: Cardboard Crate (daily day 2)
- [ ] `PurplePack`: Purple Pack (borrows the Epic crate art)
- [ ] `UniversalCrate`, `RareCrate`, `EpicCrate`, `LegendaryCrate`: the universal crate tiers. For now they borrow the gold, blue,
  purple and gold (War) crate art, so the normal and Legendary tiers look alike; Legendary needs its own art

### Chest opening (reward reveal)

The reveal shakes and bursts one flat image. A real lid-pop needs each chest as two aligned layers, same canvas size,
transparent background:

- [ ] `<Chest>Body`: the chest with no lid
- [ ] `<Chest>Lid`: the lid alone, in its closed position
- [ ] Optional `<Chest>Glow`: light spilling out of the open chest

For: Weapon Crate, Effect Crate, Cardboard Crate, Purple Pack, and the shop's six crates.

### Dev product icons

The icon each developer product shows in the purchase prompt (`DevProducts.luau`; set through Open Cloud, see
[MONETIZATION.md](MONETIZATION.md#dev-products)). Done on 2026-10-11 from the game's own art (originals recovered from
the Roblox cache): the five skins (their skin renders), the Medal bundles (one medal for the smallest, three for the
next, the medal pile above), the four Medal Boosts (the medal pile, the gift cards' CoinBoost art) and the three
Premium Blast Crate packs (the Blast Crate art).

Every product has an icon. The rest were set on 2026-10-15 from the same art (crate, explosion and UI originals
matched out of the Roblox cache by a Studio `EditableImage` fingerprint, weapon renders from
`~/Downloads/TankGame_Icons_256/originals`):

| Products | Art |
|---|---|
| Skin Crate, 10 and 100 Skin Crates | `Crates.Skin` |
| War Crate, 10 and 100 War Crates | `Crates.War` |
| The five War weapons, the four paid explosions | Their own weapon renders and explosion icons |
| 2x..8x XP Boost, Weapon Upgrade (Level 2, 3, 4) | `Ui.XpUp` |
| Streak Save and its four steps | `Ui.Streak` |
| Double Match Medals | `Rewards.CoinBoost` |
| All Weapons, Weapon Reroll | Pick Card, Wheel Spin menu icons |
| Daily Challenge Skip, Stage Respawn, Bot Takeover | Quest, Training, Profile menu icons |
| Supply Drop Skip | `Crates.Weapon` |
| Starter Pack | Rewards gift menu icon |

Stand-ins that would read better with their own art: Starter Pack, Weapon Upgrade (shares the XP Boost arrow) and
Bot Takeover.

### Items and currency

- [ ] `XpBoost`: 2x XP boost
- [x] Medal bundles: the existing medal art (one medal, three medals, the medal pile) covers them for now; a bigger
  pile per tier would still read better
- [ ] `VIP` gamepass badge
- [ ] `StarterPack`

Art that already exists: the medal (`Currency`), Robux, and on the gift cards' `reward_icon` attributes Keys,
CoinGacha, ExplosionCrate, WeaponCrate, CoinBoost, PickCard, SkinTicket and WheelSpin. Reuse those for the daily cards.

### Explosion icons

- [ ] FrostyFizzle and PartyPoof have no icon in `ImagesConfig.Explosions`; their cards show their glyphs.
