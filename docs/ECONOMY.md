# Economy

Medals, crates, reward items, free rewards and account XP. Robux rules live in [MONETIZATION.md](MONETIZATION.md),
numbers in [BALANCE.md](BALANCE.md#rewards-and-economy), design intent in [GAME_PLAN.md](GAME_PLAN.md).

## Currencies and stores of value

Medals are the only currency (designer spec). A match pays 3 to 8 Medals, plus 4 for a win.

| Save key | Name in UI | Earned from | Spent on | Owner |
|---|---|---|---|---|
| `Medals` | Medals | Match payouts, the level road (free and VIP rows), quests, playtime gifts, daily rewards, Pick Any Card, Medal Ball Gacha, win-streak milestones, campaign and daily stages, collection levels, mastery stars, crate duplicates, Robux bundles and refunds | Medal crates, hand rerolls, quest skips and resets, Streak Saves, Medal-store buys (accounts that can't open crates) | `CurrencyService` (WalletKit) |
| `Keys` | Keys | Collection levels, mastery star 3, the `/keys` admin command | Nothing: no item sets a `keyCost` | `InventoryService` |
| `Items` | Reward items | Daily rewards, playtime gifts, the level road, collection levels, mastery stars, the Starter Pack, Daily Challenge prizes | Opened by themselves in the lobby ([Items](#items-crateconfigitems)) | `InventoryService`, `CrateService` |
| `Xp` | XP / Level | Match payouts | Nothing; the level unlocks weapons and fuel, and each level has a road reward | `RewardService` |
| `WeaponXp`, `WeaponLevels` | Weapon XP / level | Damage dealt with the weapon, Universal Crate items, duplicate Weapons Crate drops | Upgrades on the Weapons panel | `WeaponUpgradeService` |
| `OwnedSkins`, `OwnedExplosions` | Skins, explosions | Crates, Skin Tickets, the VIP road, the Level Up Crate, direct buys (level unlocks need no entry) | Equipped in the Weapons panel | Granted by `InventoryService` |
| `OwnedWeapons` | Owned weapons | The Weapons Crate, War Crate, Victory Crate, Starter Pack, VIP road, direct buys and the Medal store | Dealt into hands like any weapon | Granted by `InventoryService` |
| `CoinBoostUntil` | 2x Medals timer | Playtime gifts, collection levels, mastery star 2 | Read at match payout | `InventoryService` |
| `XpBoostUntil` | 2x account XP timer | Crate duplicates that pay Medals (`CrateConfig.DuplicateXpBoost`) | Read at match payout | `InventoryService` |

- Every grant is decided on the server. The client only names an offer (`{ kind = "crate", crateId, count }`), an item
  to open, or a claim; it never names a reward.
- `CurrencyService` keeps the wallet over `Medals` (currency id `"Medals"`); `InventoryService:AddMedals` and
  `TakeMedals` go through it, so every Medal grant fires `GameEvents.CurrencyEarned`. Its add and remove return false
  when the profile is not loaded or the save write fails, so a caller never counts a failed grant or spend as done.
- **Coins.** A save that still holds the old `Currency` (Coins) is converted once on load by `DataManager`:
  `Medals += floor(Currency / GameConfig.CoinsPerMedal)` (100), `Stats.CurrencyEarned` becomes `Stats.MedalsEarned` at
  the same rate, and `Currency` and `TotalCurrency` are removed.

## Crates

`CrateConfig.Crates` holds six crates. Skins, blasts and weapons each have a crate sold for Medals and one sold for
Robux; the designer's odds are from the designer's lists.

- A crate has Robux packs (opened inside the receipt) or Medal packs (opened in game with
  `OpenCrate { crateId, count, medals = true }`). The client gets a `CrateResult` with the combined rewards and shows
  them in the reward reveal. Robux rolls happen inside the receipt, so the rewards and the purchase id are saved together
  ([Receipts](#receipts)).
- **Odds.** Weights do not need to sum to 100. Every roll and every label uses weight / total, so the shown odds are
  exactly the rolled odds.
- **Jackpots.** Each Medal crate also holds its Robux crate's premium items at a tiny chance (the Weapons Crate the
  War weapons, the Skin Crate the premium skins, the Blast Crate the premium explosions; about 1 in 340 to 1 in 490
  crates for any of them, see [BALANCE.md](BALANCE.md)), so a player who only grinds Medals can still land one. They
  are marked `jackpot`, show in the ODDS list like any drop, and pay the premium crate's `duplicateMedals` when owned.
  A full dupe meter never offers them.
- **Disclosure.** Every crate row in the shop shows its drops with their percentages, next to the buy buttons (a row
  with more drops than cards rotates them; an owned drop shows OWNED instead of its percentage), and its ODDS button
  lists every outcome with its chance (`LobbyOdds`; held items and the Starter Pack's Skin Ticket have one too, see
  [MONETIZATION.md](MONETIZATION.md#policy-compliance-randomness)).
- **Policy.** `Modules/Economy/RandomItemPolicy` asks `PolicyService:GetPolicyInfoForPlayerAsync`; only an explicit
  `ArePaidRandomItemsRestricted == false` allows crates. Medal crates are gated too, because Medals are sold for Robux. A
  restricted player sees no crates and the server refuses both kinds (a Medal open logs a warning); a Robux receipt
  that still arrives is refunded as Medals ("Crates are not available for your account"). Paid products that hold a random item pay its fixed prize instead
  ([MONETIZATION.md](MONETIZATION.md#fixed-prizes)).
  Such accounts buy the drops outright instead ([MONETIZATION.md](MONETIZATION.md#policy-compliance-randomness)).
- **Duplicates.** A skin, explosion or weapon the player already has (by level or owned) turns into that drop's
  `duplicateMedals`, except a free weapon, which gives that weapon `duplicateXp` weapon XP (250 for a Common, up to
  4,000 for a Mythic). Any duplicate that pays Medals (skins, explosions, stickers, War and jackpot weapons) pays a
  timed 2x account XP boost instead 35% of the time (`CrateConfig.DuplicateXpBoost`: 12 s per Medal, 5 to 30
  minutes); a fixed prize never does. Nothing is re-rolled. The reveal lands the item first, stamps it DUPLICATE,
  then spins it away into its Medals (counting up) or its 2X XP BOOST minutes.
- **Dupe meter (off: `DupeMeter` is empty, so no meter shows and nothing fills).** Each duplicate from a skin or blast crate (Medal or Robux) also adds one to that crate's meter
  (`CrateConfig.DupeMeter`, saved in `CrateDupeMeter`). The meter shows on the crate's row in the shop before anything
  is bought. When it is full, the player picks any item from that crate they don't own (`ClaimDupeMeter { crateId, id }`)
  and the meter empties. The odds never change, so the shown percentages stay exact.
- **Weapons ahead of their level.** A free weapon won from the Weapons Crate is saved in `OwnedWeapons` and can be
  dealt from then on, whatever the player's level (`Arsenal.Has`).
- **Refunds.** A Medal open whose every roll fails gives the Medals back (`CrateRefund`); an item open whose every roll
  fails gives the item (and any Keys) back. A Robux crate whose every roll fails is refunded as Medals; a Medal pack refunds the failed rolls' share of
  its price (all of it when every roll fails).
- A crate sells only when `enabled` is true and every drop is a grantable kind (`Skin`, `Explosion`, `Weapon`,
  `WeaponXp`, `Medals`, `Keys`).

Crates in shop order (weights; the shown odds are weight / the crate's total):

| Crate | Medal packs | Robux packs | Drops |
|---|---|---|---|
| Weapons Crate (`Weapon`) | 1 = 100, 10 = 900 | none | The 31 free weapons, each by rarity: Common 13, Uncommon 6.5, Rare 0.8, Epic 0.4 (Variety is one), Legendary 0.15 (Kitty Litter is one), Mythic 0.05, plus the War jackpot (0.155 together; total 76.0: a Common weapon shows 17.1%, a Mythic 0.07%) |
| War Crate (`War`) | none | 1 = 499, 10 = 4,499, 100 = 39,999 | Steel Stampede 58, Warthog Run 25, Bunker Buster 10, Doomsday 5, Skybreaker 0.5 (rarest last, by weapon rarity) |
| Skin Crate (`FreeSkin`) | 1 = 150, 10 = 1,350 | none | Cardboard 30, Scrapyard 22, Wooden 16, Brick 11, Pencil 8, Garden 5, Snow 3.5, Burger 2.5, Roadwork 1.5, Bumper 1, plus the premium-skin jackpot (0.295 together; total 100.8) |
| Premium Skin Crate (`Skin`) | none | 1 = 99, 10 = 899, 100 = 7,999 | Pirate 58, Balloon 25, Pixel 10, Arcade 5, Dragon 0.5 |
| Blast Crate (`FreeExplosion`) | 1 = 150, 10 = 1,350 | none | Classic Kaboom 45, Bubble Burst 28, Slime Splash 15, Frosty Fizzle 7, Petal Pop 3, Party Poof 0.5, plus the premium-blast jackpot (0.275 together; total 98.8) |
| Premium Blast Crate (`Explosion`) | none | 1 = 99, 10 = 899, 100 = 7,999 | Galaxy Gulp 58, Dragon Hiccup 30, Jackpot Jamboree 10, Royal Catastrophe 0.5 |

**Starter rolls.** The first time a profile loads (`StarterRolled` false), `CrateService` shows "Starter Crates" with the
five level-0 weapons (Pop Shot, Triple Scoop, Tick-Tock, Yo-Yo, Donut Dash) as rolled rewards: in a new player's
first match once the Versus intro is over ([GAME_PLAN.md](GAME_PLAN.md#first-match)), or in the lobby if that match
never starts. They play as five stacked crate rolls, each strip spinning onto one weapon. It is rigged on purpose so
everyone starts with the same five; those weapons are already unlocked, so the reveal only presents them. Admins replay
it with `/starter`, which clears `StarterRolled` and shows it again.

## Direct purchases

- **Medal bundles** (`PremiumShopConfig.MedalBundles`): 59, 199, 385, 1,649 and 3,749 R$ give 125, 450, 1,000, 4,500
  and 11,000 Medals (2.1 to 2.9 per Robux, better the bigger).
- **Crate drops for accounts that can't open crates.** These accounts buy every crate drop outright: a paid skin
  (`SkinProducts`, tiered by `SkinTiers`), a War weapon (`WeaponProducts`) or a paid explosion (`ExplosionProducts`) for
  Robux, and every other drop for Medals at its `MedalPriceConfig` price (`MedalStoreService`). Accounts that can open
  crates are refused these prompts ("Win it from the crates in the shop."). A Robux receipt for something already owned
  (two servers racing) pays Medals: a skin its tier's `DuplicateMedals`, a War weapon or explosion its Robux price.
- **Weapon upgrades, Streak Save, the Starter Pack, VIP and Tank Club:** see [MONETIZATION.md](MONETIZATION.md).

## Receipts

`MonetizationService` routes every receipt through `Modules/Economy/ReceiptLedger`, the ProfileService purchase-id
pattern:

1. If the purchase id is not in the profile's `ProcessedPurchaseIds` meta tag, grant (the grant must not yield), then
   record the id and request a save.
2. Return `PurchaseGranted` only once `MetaTagsLatest` (the confirmed save) contains the id. Otherwise return
   `NotProcessedYet` after 60 s or when the profile is released.

A re-delivered receipt finds its id and does not grant again. A crash before the save loses both the grant and the id,
so the redelivery grants once. The last 50 ids are kept.

## Items (`CrateConfig.Items`)

Items live in `Items` as `{ [itemId] = count }` only until they open. Nobody opens them by hand: the HUD's INVENTORY
button is hidden, and `AutoOpenController` (client) opens each one by itself through
`OpenCrate { crateId = itemId, count }` (at most `MaxOpenPerRequest`, so the server still checks ownership).

- Items open one at a time in `CrateConfig` order, each in the usual reveal, and only in the lobby: never over a match,
  its results, the doors back, another reveal or a popup (an open lobby menu is fine: the reveal hides it and brings it back), so anything won in a match opens once the player is
  back. Pick Any Card first deals its cards for the player to choose.
- An item the player just claimed (a gift, quest, level, mastery or VIP reward) opens at once, over the panel they
  claimed it in; one already waiting (won in a match, or from before a rejoin) takes its turn in the lobby pace.
- Nothing auto-opens while the lobby guide runs (the `LobbyGuide` attribute is set): the guide opens its own crates
  (Level Up Crate; the Victory Crate through the Supply Drop) at its steps, and everything else waits for it to finish.
- An item with `opener = "Drops"` and a `drops` table opens by rolling those drops.

| Item | From | Opens into |
|---|---|---|
| Skin Ticket | Daily day 7, the Starter Pack, collection level 10, the VIP road, the 3rd Supply Drop prize | A `SkinTicketChance` (20%) chance of one Premium Skin Crate skin the player does not own, rolled with that crate's weights over the skins still missing; otherwise one Skin Crate (`SkinTicketConsolationCrate`). With every paid skin owned the lucky roll pays `SkinTicketFallbackMedals` |
| Pick Any Card | Free road level 5, the VIP road, collection levels, mastery star 3, Daily Challenge prizes | Three face-down cards. The server rolls all three from `RewardsConfig.PickCard`, at least one (`BigCards`) from the upper half of its amounts; the tapped card shows the granted Medals, the others show what they held |
| Medal Ball Gacha | Playtime 1 h 15, the VIP road | One weighted Medal amount from `RewardsConfig.CoinGacha` |
| Universal Crate | Daily day 3, playtime 20 min, 50 free road levels (level 20 among them), collection levels, Daily Challenge prizes, quests | The normal tier. Anything: Medals (10 to 100), weapon XP to a random owned weapon (250 to 1,000), or a free skin, blast, sticker or weapon (18% together). Replaced the Weapon Crate (weapon XP only), which saved profiles can still open |
| Rare Crate | Daily day 5, playtime 40 min, nine free road levels, the VIP item cycle, collection level 9, mastery star 2, Daily Challenge prizes, quests | Universal, a tier up: 25-250 Medals, 500-2,500 weapon XP, an item 31% of the time, leaning rarer |
| Epic Crate | Free road levels 50, 55, 75 and 97, VIP levels 5, 18 and 22, the VIP item cycle, the collection Repeat cycle, mastery star 3, the last beginner quest, playtime 3 h | 60-600 Medals, 1,000-5,000 weapon XP, an item 45% of the time, leaning rarer still |
| Legendary Crate | Free road level 99, VIP levels 10, 40, 65, 80 and 99 (two), the 3rd Supply Drop prize (5%) | 150-1,500 Medals, 2,500-10,000 weapon XP, an item 60% of the time, with the rarest free items about 20x likelier than in the normal tier |
| Effect Crate (`ExplosionCrate`) | Free road level 27 | One Blast Crate roll |
| Level Up Crate | Level 2 | The Scrapyard skin (10 Medals if already owned). The lobby guide opens it for a new player |
| Victory Crate | Winning the first match; the lobby guide puts it in the Supply Drop as its next prize and has the player claim it there | Popcorn Party, owned from then on whatever the level (250 weapon XP if already had). The guide then fills its weapon XP to the first upgrade |
| Training Chest (`MedalBag`) | Nothing grants it any more (the guide's Medals come from the first Beginner quests); kept so a saved one still opens | 150 Medals, the price of one Skin Crate, which the guide then has them buy. Revealed as Legendary |
| Cardboard Crate | Daily day 2 | 5-20 Medals or 250 weapon XP |
| Wheel Spin | Daily day 4, free road level 7, the VIP road, collection levels, mastery star 1, Daily Challenge prizes | The wheel: 5-125 Medals or 250 weapon XP |
| Lucky Wheel | Playtime 5 min | The same wheel with `LuckyWheel` odds: 5-10 Medals, 250 weapon XP, a weapon now and then, and Unicorn Dart at 0.01% |
| Pick Any Card (mini) | Playtime 10 min | Pick Any Card rolled from `RewardsConfig.PickCardMini` (3-25 Medals) |
| Purple Pack | Nothing grants it now (the Rare Crate took its places); saved ones still open | 15-50 Medals, 500 weapon XP, or the Galaxy Gulp effect at 5% (25 Medals if owned) |

## Daily rewards (`RewardsConfig.Daily`)

Claimed from the strip in the Shop panel, so the daily visit lands in the shop.

- The first claim is available immediately. After a claim the next one unlocks 24 h later (`ClaimCooldownSeconds`).
- The claim is saved before anything is paid, so a claim that can't be recorded pays nothing and stays claimable.
- The claim is a streak. Day N is `streak mod 7 + 1`, so after day 7 the cycle starts again at day 1 with the same
  rewards.
- **Missed day.** If 48 h (`StreakResetSeconds`) pass since the last claim, the streak restarts at day 1. Claiming late
  but within 48 h keeps the streak, and the 24 h cooldown restarts from that claim.
- State is `DailyRewards.Streak` (claims in the current unbroken streak) and `DailyRewards.LastClaimed` (`os.time()`).
- On join, a player with a claim ready gets a toast pointing at the shop. A Tank Club member also gets
  `SubscriptionConfig.DailyMedals` on every claim.

| Day | Reward |
|---|---|
| 1 | 25 Medals |
| 2 | Cardboard Crate |
| 3 | Universal Crate |
| 4 | Wheel Spin |
| 5 | Rare Crate |
| 6 | 100 Medals |
| 7 | Skin Ticket |

## Supply Drop (`SupplyDropConfig`)

- Match Medals fill a bar toward a **set of 3 prizes**, rolled when the set starts and shown in advance, each better
  than the last: 20, 30 and 50 Medals of bar (about 2, 3 and 5 matches, so about 10 for the set). Only match payouts
  count (`CurrencyEarned` source `Round`), and a boost's extra Medals count at 20%, so a 2x boost is about 17% less
  play, not half.
- A new set's bar starts 10% into its first prize (a head start, so it feels begun).
- Filled prizes open one at a time with the crate reveal. Opening the 3rd rolls the next set and starts a **3 h
  recharge**: play keeps filling the next set, but nothing opens until it ends. With the whole set filled, play banks
  up to one first prize's worth toward the set after, and a full bank fills the new set's first prize as it rolls
  (`SupplyDropService` settles points into prizes on every change and on load, so a bar never sits full and unclaimable).
- **Skip** (`SupplySkip`, 9 R$): ends the recharge. Offered only while at least one prize of the locked set is filled,
  and never to accounts that can't buy paid random items (`RandomItemPolicy`), since the prizes are crates. A receipt
  that can no longer skip refunds 9 Medals ("The recharge already ended", or "Not available for your account" where
  the cached policy restricts the account).
- Where paid random items are restricted, the bar counts only base Medals: no boost, VIP or Premium share, since those
  are bought with Robux.
- Prize tiers: 1st Wheel Spin, Universal Crate, Pick Any Card or Medal Ball Gacha; 2nd Universal or Rare Crate, Wheel
  Spin or Pick Any Card; 3rd Rare or Epic Crate, Skin Ticket or a Legendary Crate (5%).
- `SupplyDropService` saves `SupplyDrop` { `Prizes`, `Earned`, `Opened`, `Points`, `LockedUntil`, `ShownEarned`,
  `ShownPoints` (where it stood at the last load, for the lobby's gain animation) } and publishes the
  `SupplyPrizes`, `SupplyEarned`, `SupplyOpened`, `SupplyPoints`, `SupplyGoal` and `SupplyLockedUntil` attributes. The
  client opens through `OpenCrate` { `crateId = "SupplyDrop"` }. A saved prize id no longer in `CrateConfig.Items`
  rolls the set again; a prize that can't be opened on the spot stays in the inventory.
- The lobby guide's Victory Crate goes in as the next prize to open, already filled
  (`SupplyDropService:GuidePrize`), so a new player's first crates come from the drop and teach it; a rolled prize
  already waiting moves one place back. With every prize already filled, the crate opens at once instead.

## Playtime gifts (`RewardsConfig.Playtime`)

- Gifts count play time per UTC day (the daily quests' day): going to a match server and back, or leaving and
  rejoining the same day, keeps the gifts claimed and the time played; the list restarts at gift 1 on the first join
  of a new day. Time offline doesn't count; a return within 300 s (a teleport) counts the trip and carries the list
  over midnight. The time played is written as the profile is released (`DataManager.Releasing`) and every 30 s.
- Gifts are claimed in order from the Time Rewards panel: pressing a later earned gift also claims the earned ones before it. The gift index is saved before the gift pays, so a claim
  that can't be saved pays nothing. The server pushes an update on join, on claim, and once when
  the next gift becomes ready; the client counts down between pushes.
- Nothing checks for idling, but rejoining no longer restarts the list, so the early gifts can't be farmed by
  rejoining ([BALANCE.md](BALANCE.md#free-rewards-rewardsconfig)).

| Time | Gift |
|---|---|
| 1 min | 3 Medals |
| 5 min | Lucky Wheel |
| 10 min | Pick Any Card (small amounts, `PickCardMini`) |
| 15 min | 2x Medals for 15 minutes |
| 20 min | Universal Crate |
| 30 min | Wheel Spin |
| 40 min | Rare Crate |
| 1 h | Effect Crate |
| 1 h 15 | Medal Ball Gacha |
| 1 h 30 | 100 Medals |
| 1 h 45 | 2x Medals for 30 minutes |
| 3 h | Epic Crate |

## Medal boosts and payout multipliers

`RewardService` computes the match payout from turns played (`GameConfig.Payouts.ByTurns`: 1 turn = 3, 3 = 5, 5 = 8
Medals) plus `WinBonus` (4) for a win, plus one Medal per `DamagePerMedal` (50) damage to enemies and one per kill
(at most `PerformanceCap`, 6), cuts it to a quarter for a player who left, then multiplies once at banking:

`medals = floor(base x max(boost tier, VIP pass, timed 2x gift) x Premium x friend boost)`

- Only the biggest of the boost tier, VIP and the gift boost counts; multiplied together they reached 32x. Roblox
  Premium adds `Payouts.PremiumMultiplier` (1.1), and each friend in the server adds 5% (`FriendBoostService`).
- The timed gift boost sets `CoinBoostUntil`. A new gift boost extends the running one (10 + 10 = 20 minutes) up to
  `CoinBoost.MaxSeconds` of time left. It runs on the wall clock, including between matches and offline.
- Only match payouts are multiplied. Gifts, crates and the daily rewards are not.
- Account XP has no purchased multiplier, because the account level unlocks weapons. The boost tiers
  (`BoostConfig`) are described in [MONETIZATION.md](MONETIZATION.md#what-is-sold).

## Account XP and the level road

- `RewardService` pays account XP at the end of every match that was not abandoned (`GameConfig.AccountXp`):
  participation, damage dealt (capped), kills and a win bonus, and a quarter of it for a player who left.
  `Shared/Util/Data/PlayerLevel` turns `Xp` into a level over `LevelConfig.TotalXp`. A level-up gets a toast.
- Weapons and fuel unlock from the level itself, so they also reach accounts already past that level.
- Each level's free reward (`RewardsConfig.LevelRewards[level]`) waits on the Level Rewards road until the player claims
  it (`ClaimLevelReward { level }` or `ClaimAllLevelRewards {}`). `RewardService` pays it once, recorded in
  `ClaimedLevelRewards` (`{ [tostring(level)] = true }`, mirrored to `PlayerData`). A Tank Club member's free rewards
  pay twice, and every tenth level also opens a Club crate.
- VIP owners also claim the gold VIP row (`VipTrackConfig`, `VipTrackService`, `ClaimedVipRewards`) for every level
  they have reached ([MONETIZATION.md](MONETIZATION.md#vip)).
- Saves from before schema 3 count every level they had reached as claimed, because those rewards were paid
  automatically.

## Economy analytics

Every Medal that comes in or goes out is logged once as a Roblox economy event, with the balance after it.

- **Medals:** `CurrencyService`'s wallet logs every grant and spend (its `onChanged` hook). The quest board's own
  wallet logs its spends (QuestRefresh, QuestReset); its grants go through `CurrencyService`. No other
  place logs Medals, so nothing is counted twice.
- **Keys:** logged where they move: `InventoryService:GrantOne` for grants and `InventoryService:TakeKeys` for spends.

Each event's SKU is the reason the code passes:

| | SKUs |
|---|---|
| Sources | Round, DoubleMedals, Quest, Daily, ClubDaily, Playtime, `Level:{n}`, `ClubRoad:{n}`, `Vip:{n}` (and `:Duplicate`), WinStreak, `Collection:{n}`, `Mastery:{weapon}:{n}`, `Stage:`, `StageChest:`, `Daily:{stage}`, DailyPrize, CrateDuplicate, `Crate:` / `MedalCrate:` / `Item:{id}`, PickCard, PickCardMini, CoinGacha, `RobuxPack:{key}`, SkinDuplicate, WeaponDuplicate, ExplosionDuplicate, `RobuxRefund:{product}` (StarterPack, WeaponUpgrade, DoubleMedals,
  BotTakeover, SpectatorAirdrop, StageRespawn, SupplySkip, DailySkip, Draft, StreakSave, Crate, Boost), StreakSaveRefund,
  CrateRefund, BotTakeoverRefund, SpectatorAirdropRefund, ShopRefund, `MedalStore:...:Refund`, Refund, Admin |
| Sinks | `Shop:{id}`, `CrateOpen:{id}` (Medals or Keys), DraftReroll, BotTakeover, SpectatorAirdrop, QuestRefresh, QuestReset, StreakSave, `MedalStore:{kind}:{id}` |

- Only Shop, RobuxPack, RobuxRefund, CrateOpen, Crate, MedalCrate and Item keep the detail after the `:`. Every other SKU is cut to
  the part before it (`Level:12` is logged as `Level`), because Roblox silently drops SKUs past 100.
- Each SKU maps to a built-in transaction type in `AnalyticsService` (`SKU_TX`): RobuxPack, RobuxRefund
  (Medals paid back for an undeliverable Robux purchase) and SkinDuplicate are IAP; Shop, ShopRefund, CrateRefund,
  StreakSaveRefund, BotTakeoverRefund, SpectatorAirdropRefund (Medal refunds), CrateOpen, DraftReroll and QuestReset are Shop; timed
  rewards (Daily, Playtime) are TimedReward; everything else falls back to Gameplay, including the QuestRefresh, StreakSave, BotTakeover, SpectatorAirdrop and MedalStore spends. Admin grants keep their own SKU so tuning can leave them out.

## Designer inputs still needed

| Config | Key | Now |
|---|---|---|
| `PremiumShopConfig.SkinProducts` | `Tier` per skin | Assumed: Pirate, Balloon Low; Pixel, Arcade Mid; Dragon High |
| `PremiumShopConfig.SkinTiers` | `DuplicateMedals` | 600 / 2,000 / 3,500, about the bundle rate |
| `CrateConfig.Crates.*.drops` | `duplicateMedals` | Placeholders, 10 to 800 |
| `CrateConfig.Items` | `drops` for Cardboard Crate, Wheel Spin, Purple Pack | Our values, Medals and weapon XP only |
| `RewardsConfig.PickCard`, `CoinGacha` | Amounts and weights | Placeholders |
| `ShopConfig`, `ClassesConfig` | Medal prices | Old Coin prices / 100 |

## Open questions

1. **War Crate.** The spec's drops are animals (Zebra twice, Elephant, Rhino, Secret). They are read as the five paid
   weapons in order of strength. Confirm.
2. **Blast Crate odds.** The spec pasted the Skin Crate odds (five tiers) but there are four paid explosions. The first
   four tiers are used. Is a fifth explosion missing?
3. **Crate odds don't sum to 100.** The Skin Crate's weights total 100.5 and the 0.5 drops bring the other cosmetic and
   War crates to 98.5; every crate is normalised. Confirm the weights.
4. **Duplicate rule.** Duplicates turn into Medals at placeholder values. With five skins and four explosions, a
   100-crate pack is almost all duplicates.
5. **Skin tiers.** Which paid skins are Low, Mid and High?
6. **Medal crate prices.** Skin and Blast crates cost 150 Medals and the Weapons Crate 100, against match pay of 3, 5
   or 8 (+4 for a win). Confirm.
7. **Weapons Crate.** It drops free weapons ahead of their unlock level (duplicates give weapon XP), while the value
   list says free weapon rolls must keep the unlock levels. Confirm, or name its drops.
8. **Keys.** Collection levels and mastery star 3 grant Keys, but nothing spends them. Give them a use, or stop
   granting them?
9. **Cardboard Crate, Wheel Spin, Purple Pack** contents are ours (see BALANCE.md). Confirm.
10. **Skin ticket pool.** One random *paid* skin the player lacks. Should it be a pick instead of a roll?
11. **Prices in Medals.** Tank class and earned-shop prices are the old Coin prices / 100 (Heavy 12, Marksman 36). Set
    real Medal prices once those screens exist.
12. **Daily streak after day 7** loops to day 1. Should a longer streak give more?
13. ~~Playtime gifts per session~~ Decided 2026-10-14: once per day, kept across matches and rejoins.
14. **Boost stacking.** Only the biggest of the boost tier, VIP and the gift boost counts; Premium and friends multiply
    on top. Is that the intent?
15. **Starter Pack** contents are blank in the spec; it grants 300 Medals, a Skin Ticket and Variety.
16. **Paid random items and policy.** Crates with gameplay weapons are sold for Robux and for Medals. Confirm, and
    whether crates should also be gated by age.
17. **Group reward.** The `GroupRewardCheck` / `GroupRewardResult` packets and the `GroupRewardClaimed` save key exist,
    but no service answers them. Build it, or retire them?
18. **Duplicate XP boost.** 35% of Medal-paying duplicates pay a 2x XP boost; the ODDS footer states the chance
    (`CrateConfig.DuplicateXpBoost.Chance`). Robux-reached open issues are in
    [MONETIZATION.md](MONETIZATION.md#open-issues).
