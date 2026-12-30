# Monetization

What is sold for Robux, what deliberately is not, where the ids live, the paid random item policy, and the checklist
before release. The Medal economy is in [ECONOMY.md](ECONOMY.md); values live in [BALANCE.md](BALANCE.md).

## The rule

> Nothing sold for Robux may change the outcome of a round.

Every player shoots at the same battlefield, shares the round clock, and shares the loss. That has two consequences
most Roblox economies do not have:

1. **A pay-to-win purchase is bought against the other players, not against the game.** A paid perk that makes a shot
   land is a loss for everyone else in the match, so nobody wants to queue against it.
2. **Skill is the pacing.** A paid extra turn, paid damage or a paid aim aid shortens the loop that generates currency
   and the reason to queue again.

So the line is drawn at the effect on the match. Convenience that operates **between** matches is sellable. Anything
that operates **inside** a match is not, except the designer exceptions below.

## Designer exceptions

At the designer's request these cross the line and are built. Keep them in check: every War weapon has a level weapon
of similar strength, weapon levels are also earnable by playing, and the playtest should watch for paid players
winning noticeably more.

- **War weapons**: from the War Crate (random, odds shown), the VIP road (Warthog Run at level 60, Steel Stampede at
  85), Tank Club's road crates, or bought outright by accounts that can't open crates.
- **Weapons Crate**: sold for Medals (which are sold for Robux), it drops the free weapons ahead of their unlock level.
  The Starter Pack gives Variety early (it unlocks at level 15 and drops from the free crates).
- **Weapon upgrades** for Robux instead of weapon XP (the SKIP on the Weapons panel).
- **All Weapons and rerolls in a match**: All Weapons for 15 R$, and a reroll for 5 R$ beside the Medal reroll.
- **Daily Challenge SKIP** (15 R$) counts a challenge as cleared.
- **Supply Drop SKIP** (9 R$) ends the 3 h recharge so prizes already filled by playing open now
  ([ECONOMY.md](ECONOMY.md#supply-drop-supplydropconfig)).
- **Bot Takeover** (9 R$, or 39 Medals): a destroyed player drives a living bot teammate's tank for the rest of the
  round, once per match, in any team match with a bot on their side. The Medal price (`RoundService`'s
  `TakeOverWithMedals`) is paid first and refunded if the bot is gone by then. It is a second life, so it is kept to bots: no real
  teammate's tank can be taken.
- **Spectator Airdrop** (5 R$, or 25 Medals): a destroyed player in a running match calls in an airdrop crate, which
  lands at a random spot at the start of the next round. As often as they like, one at a time (the next once the last
  has landed). Eligibility is checked before the prompt and again when the receipt arrives; the Medal price
  (`FieldService`'s `CallAirdrop`) is paid first and refunded if the call is refused by then, and a call that cannot
  land is paid back in Medals.
- **Stage Respawn** (15 R$): when your tank is destroyed in a Campaign or Daily Challenge stage, the stage pauses on a
  CONTINUE? countdown instead of handing the bots the win. RESPAWN brings your tank back at full health where it fell
  and the turns go on; NO THANKS or the countdown running out ends the stage as a loss, unless a bot teammate is
  still fighting: then the stage plays on with you spectating (TAKE OVER BOT, LEAVE) until a side wins. The spectate
  panel stays hidden while CONTINUE? is up. As many times as you like, each one paid. Stages are solo against bots, so it never tips a fight against another player.
- In a Beginner match, or any match with a player below level 10, every tank fights at weapon level 1, so new players
  never face bought upgrades.

## What is sold

| Kind | What | Why it is on this side of the line |
|---|---|---|
| Cosmetic crates | Premium Skin Crate and Premium Blast Crate: a random paid skin or explosion, odds shown | Cosmetic only; see [Policy compliance](#policy-compliance-randomness) |
| Direct cosmetics | Paid skins and explosions, sold outright only to accounts that can't open crates | Cosmetic only |
| War Crate and War weapons | A random War weapon, odds shown; or one outright for accounts that can't open crates | [Designer exception](#designer-exceptions) |
| Weapon upgrade skip | The next weapon level without the XP (399 / 899 / 1,499 R$) | Designer exception: the same level is earnable by playing |
| In-match buys | All Weapons (15 R$), a reroll (5 R$) | Designer exception |
| Daily SKIP | Counts a Daily Challenge as cleared (15 R$) | Designer exception |
| 2x Medals | Doubles the Medals the match just paid (5 R$), a button on the results screen | Pays out between matches |
| Bot Takeover | Drive a bot teammate's tank after being destroyed (9 R$, once per match) | Designer exception |
| Stage Respawn | Respawn after being destroyed in a Campaign or Daily stage (15 R$, unlimited) | Solo against bots only |
| Streak Save | Restores a just-lost win streak, at a per-day price ladder (29 to 149 R$, or Medals) | Affects a lobby stat and milestone Medals, not a shot |
| Medal bundles | Medals, the only currency | Speeds up content that is also reachable by playing |
| Starter Pack | A one-off pack at a low price: 300 Medals, a Skin Ticket and Variety | New-player conversion |
| VIP gamepass | 2x match Medals, the Pirate skin, a chat tag and the VIP road | A bundle of convenience and cosmetics |
| Tank Club | A monthly subscription: more of the free rewards | Sells no exclusive items, only more of what the game already gives |

`BoostConfig` also defines permanent Medal and class-XP boosts (2x, 4x, 6x and 8x tiers, each a dev product).
`MonetizationService` prompts the next tier (`PromptProduct { kind = "boost", boost }`) and `BoostService` grants it,
refunding an out-of-order tier as its display price in Medals, but no screen sends that prompt.

## What is explicitly not sold

| Never sold | Why |
|---|---|
| Extra damage, blast size, health, fuel or move speed | Directly makes a shot or a tank stronger. This is the whole prohibition |
| Extra ammo or aim aids (trajectory lines, wind hints) | Converts Robux into accuracy |
| Extra turn time, extra turns, extra lives, a second chance after being destroyed | Buys the loss condition away. Two [designer exceptions](#designer-exceptions) cross it: Bot Takeover (a bot teammate's tank, once per team match) and Stage Respawn (solo stages against bots only); never in a fight between players |
| Starting with a better tank than the equipped class gives | Tank strength comes from earned class levels only |
| Exclusive tank types, or class levels | Every tank is earnable with currency. A Robux-only class is a mandatory pick the moment it is good, and a dead SKU the moment it is not |
| A paid boost that is stronger inside a match than outside it | The line is where the effect lands, not what it is called |
| Priority matchmaking, queue skipping, private-match access ahead of others | Splits a small player base and pays to take a slot from someone else |
| Any other random-outcome purchase of gameplay items | See [Policy compliance](#policy-compliance-randomness) |

Two rules the shop must honour:

- **Medal bundles buy progress, not exclusives.** Everything Medals buy (crates, rerolls, Streak Saves, quest skips,
  Medal-store items) can also be earned by playing.
- **Multipliers apply at payout, not at earn.** `RewardService` computes the honest round payout, then applies boosts
  once at banking. This keeps every boost out of every in-match code path, which is what makes the rule auditable.

## One shop

The lobby has one Shop panel ([UI.md](UI.md#shop)): Medal crates and Robux crates side by side, the daily reward, the
offers and the Medal bundles, each priced in its real currency. There is no separate "Robux store" hiding the good
items. Robux buys currency; currency never buys Robux products, and no item requires both.

## Where things live

| What | File |
|---|---|
| Dev product ids (single source) | `src/ReplicatedStorage/Shared/Config/Economy/DevProducts.luau` |
| Gamepass, Starter Pack, direct skins, weapons and explosions, Medal bundles | `src/ReplicatedStorage/Shared/Config/Economy/PremiumShopConfig.luau` |
| Weapon upgrade products | `src/ReplicatedStorage/Shared/Config/Weapons/WeaponUpgradeConfig.luau` (`Levels[n].product`) |
| Streak Save products | `src/ReplicatedStorage/Shared/Config/Progression/WinStreakConfig.luau` (`Save`) |
| Draft products | `src/ReplicatedStorage/Shared/Config/Match/DraftConfig.luau` |
| Daily SKIP product | `src/ReplicatedStorage/Shared/Config/Match/StageConfig.luau` (`DailySkipProduct`) |
| Crates, their packs and odds | `src/ReplicatedStorage/Shared/Config/Economy/CrateConfig.luau` |
| Boost tiers | `src/ReplicatedStorage/Shared/Config/Economy/BoostConfig.luau` |
| Tank Club | `src/ReplicatedStorage/Shared/Config/Economy/SubscriptionConfig.luau` |
| VIP road | `src/ReplicatedStorage/Shared/Config/Progression/VipTrackConfig.luau` |
| Medal prices for accounts that can't open crates | `Shared/Config/Economy/MedalPriceConfig.luau`, `Shared/Util/Data/MedalPrice.luau`, `Services/Economy/MedalStoreService.luau` |
| Prompting, ownership, receipts | `Services/Economy/MonetizationService.luau` |
| Idempotent receipts | `ServerScriptService/Modules/Economy/ReceiptLedger.luau` |
| Paid random item policy check | `ServerScriptService/Modules/Economy/RandomItemPolicy.luau` |
| Crate rolls, item grants | `Services/Economy/CrateService.luau`, `Services/Economy/InventoryService.luau` |
| Boost grants | `Services/Economy/BoostService.luau` |

## Rules

- **An id of `0` means not configured.** The prompt shows "Coming soon" and receipts ignore it.
  `GameConfig.Monetization.FakePurchases` grants it in Studio. Shipping with placeholders is safe.
- Paste each id in **one** place (`DevProducts`). Other configs reference it and never copy it.
- `ProcessReceipt` must return `NotProcessedYet` if a grant fails, and must be idempotent. Every receipt goes through
  `ReceiptLedger`: the purchase id is saved with the grant, and `PurchaseGranted` is returned only after that save is
  confirmed. A grant must never yield.
- Every product id maps to exactly one grant. A shared id is granted to whichever entry `pairs()` reaches last, which is
  a bug waiting to happen.
- The client shows the Marketplace price. Set real prices on the Creator Dashboard; the config price is a target only.
- A Medal grant from a receipt goes through `CurrencyService` like any other, so it lands in `TotalMedals` and the
  Medals leaderboard alongside earned Medals.
- A receipt whose purchase can no longer be applied (a weapon already maxed, a streak offer that ran out, a hand that
  moved on) pays its Robux price back as Medals, because the Robux is already spent.
- A product that pays both items and Medals (the Starter Pack) grants the items first: they are the part that can
  fail, and a re-delivered receipt must not find the Medals already paid. `Purchased` is set only once everything is
  in. A receipt for a Starter Pack already bought pays its Robux price as Medals (`ShopRefund`).
- A struck-out "was" price (`OldRobux`) may be set only when the product really sold at that price.

## Gamepass

The only gamepass is `VIP` (id set, 499 R$; `PremiumShopConfig.GamePasses.VIP`):

- 2x match Medals (`CurrencyMultiplier`; only the biggest of the boosts counts, see
  [ECONOMY.md](ECONOMY.md#medal-boosts-and-payout-multipliers)).
- The Pirate skin, granted on purchase and again on every join while the pass is owned.
- Ownership is saved to `GamePasses` on purchase. If `UserOwnsGamePassAsync` fails on join, the saved ownership is
  used, so an outage never takes a bought pass away.
- A chat tag (`VipChatTagController`).
- The VIP road ([below](#vip-track)).

## Dev products

All 50 products in `DevProducts.Pending` have ids on the live game, created through Open Cloud with the group key
(`ROBLOX_API_GROUP_MONEISATION`, which has the developer-product scope). `DevProducts.Names` maps 47 of the ids to
their dashboard names (not `DailySkip`). Which art each product's icon uses is listed in
[ICONS.md](ICONS.md#dev-product-icons). Regional pricing is off; turn it on from the Creator Dashboard. A price change
there is the real charge, so mirror it in this table and in `BoostConfig`'s display prices.

| Key | Target R$ | Grants |
|---|---|---|
| `StarterPack` | 49 | One-off: 300 Medals, a Skin Ticket and Variety ([Starter Pack](#starter-pack)) |
| `SkinCrate1` / `10` / `100` | 99 / 899 / 7,999 | Opens that many Premium Skin Crates |
| `ExplosionCrate1` / `10` / `100` | 99 / 899 / 7,999 | Opens that many Premium Blast Crates |
| `WarCrate1` / `10` / `100` | 499 / 4,499 / 39,999 | Opens that many War Crates (weapons) |
| `WeaponUpgrade2` / `3` / `4` | 399 / 899 / 1,499 | The next level of the weapon picked on the Weapons panel, without its XP |
| `StreakSave29`, `StreakSave49`, `StreakSave79`, `StreakSave`, `StreakSave149` | 29, 49, 79, 99, 149 | Restores the win streak just lost, within ten minutes. Each restore bought the same day costs the next step (the last repeats); the same popup offers each step for Medals too (`WinStreakConfig.Save.Steps`) |
| `SkinPirate`, `SkinBalloon` | 1,159 | One paid skin (low tier, assumed); like every direct skin, weapon and explosion, sold only to accounts that can't open crates |
| `SkinPixel`, `SkinArcade` | 3,899 | One paid skin (mid tier, assumed) |
| `SkinDragon` | 5,999 | One paid skin (high tier, assumed) |
| `WeaponSteelStampede`, `WeaponWarthogRun` / `WeaponBunkerBuster`, `WeaponDoomsday` / `WeaponSkybreaker` | 3,999 / 5,999 / 7,999 | One War weapon (Epic / Legendary / Mythic) |
| `ExplosionGalaxyGulp`, `ExplosionDragonHiccup`, `ExplosionJackpotJamboree`, `ExplosionRoyalCatastrophe` | 799, 1,199, 1,999, 3,199 | One paid explosion |
| `MedalBundle`, `MedalBundleMega`, `MedalBundleSuper`, `MedalBundleUltra`, `MedalBundleExotic` | 59, 199, 385, 1,649, 3,749 | 125, 450, 1,000, 4,500, 11,000 Medals |
| `DraftAllWeapons`, `DraftReroll` | 15, 5 | All Weapons, or one reroll, in the current match |
| `DailySkip` | 15 | Counts a Daily Challenge as cleared |
| `DoubleMedals` | 5 | The last match's Medals again (`RewardService:DoublePayout`); refunds 5 Medals if nothing is left to double |
| `BotTakeover` | 9 | Control of the healthiest living bot teammate (`RoundService:TakeOverBot`); refunds 9 Medals if none is left |
| `SpectatorAirdrop` | 5 | A destroyed player calls in an airdrop crate that appears at once at a random spot (`FieldService:CallAirdrop`, product 3718829785); refunds 5 Medals if it can no longer be called or there is no open ground |
| `StageRespawn` | 15 | Your stage tank back at full health (`RoundService:Respawn`, product 3718463816); refunds 15 Medals if the stage already ended |
| `SupplySkip` | 9 | Ends the Supply Drop recharge (`SupplyDropService:Skip`); only with a filled prize locked and paid random items allowed; refunds 9 Medals if the recharge already ended or the cached policy restricts the account ("Not available for your account") |
| `CurrencyBoost2x`..`8x`, `XPBoost2x`..`8x` | 9, 29, 69, 129 (display) | Permanent boost tiers (`BoostService:GrantByProductId`, next tier only); no storefront |

Medals per Robux climb with bundle size, or the tiering would be a trap rather than a discount: 2.12, 2.26, 2.60, 2.73
and 2.93 Medals per R$ from the smallest bundle to Exotic.

### Starter Pack

- A real limited offer: its 15-minute clock (`StarterPack` in the profile) starts when the lobby guide reaches its Play
  step (or, for anyone past the guide, on their first lobby visit once the offer card is unlocked, 3 matches:
  `LobbyPaceConfig.Unlocks.Offers`) and runs by the wall clock, online or not.
- Once it ends or is bought, `MonetizationService` refuses new prompts for it, and the shop and the lobby card stop
  showing it. `Purchased` is set only after the whole grant has paid out.
- It holds a Skin Ticket (a paid random item). Where `RandomItemPolicy` disallows those, the pack is still offered, but
  the ticket is paid as one fixed skin: the most likely Premium Skin Crate skin the player does not own yet
  (`CrateService:OpenFixedItem`). The panel and the HUD card name that skin, with its art, before the buy.
- The HUD offer card opens the Starter Pack panel (`StarterPackPanelController`); the panel never opens by itself, so
  a new player's first lobby visits stay about playing. After it, the lobby card (`HudOfferController`) features a crate (or, without
  crates, an unowned crate drop to buy outright) every two minutes; a tap opens the shop on it, so a crate's odds always
  show before it can be bought.

## VIP

### VIP track

The VIP pass works like a season pass on the level road. Under every free reward on the Level Rewards panel sits a gold
VIP reward (`VipTrackConfig`, numbers in [BALANCE.md](BALANCE.md#level-road-levelconfig-rewardsconfiglevelrewards-viptrackconfig)),
claimable by VIP owners for every level they have reached, so buying VIP late pays out everything already earned.

- `VipTrackService` checks VIP, the level and the `ClaimedVipRewards` mark before granting; CLAIM ALL claims both rows.
- Without VIP the gold cards show a padlock and open the VIP panel (`LobbyVip`, `VipPanelController:Show()`), which
  lists the perks, how many VIP rewards are waiting, the buy button, the Tank Club card beside it, and a Roblox Premium
  line.
- VIP-row items are random and VIP is bought with Robux, so an account that may not buy paid random items gets
  `NoRandomMedals` instead.

## Tank Club and Roblox Premium

**Tank Club** is a Roblox monthly subscription ($4.99, priced on the Creator Dashboard).

- `SubscriptionConfig.Id` holds its EXP-... id. While it is empty, `SubscriptionConfig.IsLive()` is false: every Club
  perk is off, JOIN does nothing, and nothing advertises the Club. It is set: `EXP-8006737411222667741`
  (Durable, $4.99 a month).
- `SubscriptionService` asks Roblox for the status on join and on `UserSubscriptionStatusChanged`, and mirrors it to the
  `ClubMember` attribute. A lookup is tried three times, 5 s apart; one that fails every try counts as not a member
  until the next change, and a slow lookup never overwrites a newer one.
- Perks, none of them power:
  - VIP included: `VipPerksService` counts a member as a VIP owner (2x match Medals, the Pirate skin, chat tag, VIP road)
    while the subscription is active. The shop's Club card leads with VIP! INCLUDED;
  - `DailyMedals` (60) on every daily reward claimed;
  - every free level-road reward paid `LevelRewardTimes` (2) times, inside the same guarded claim. Where paid random
    items are restricted, the extra copy of an item (a crate, a wheel spin, Pick Any Card) is paid at once as its fixed
    prize instead (see [Fixed prizes](#fixed-prizes));
  - `DailyRerolls` (5) free weapon-hand rerolls a day (`ClubRerollsUsed` on day `ClubRerollsDay`), used before Medals
    and not raising the paid reroll price;
  - every `RoadEvery`-th (10th) road level also opens one crate, cycling `RoadCrates` (Premium Skin, Premium Blast,
    War), or pays that crate's fixed prize to an account that may not open paid random items.
- Where it is advertised once live (all lead to the VIP panel, where it is sold): the road's Tank Club banner; a purple
  badge on every Club level's free card naming its crate (+SKIN CRATE, +BLAST CRATE or +WAR CRATE, or the fixed prize's name); a
  "+N WITH TANK CLUB" tag (`RewardFly.ClubNudge`) that rises from a non-member's free road claim and daily claim; a
  TANK CLUB card in the HUD offer rotation for non-members; and the shop's Offers, where the Club card (`Offer` = Club)
  takes the Starter Pack card's place once that offer has ended or been bought, reading MEMBER for members.

**Roblox Premium** members get `Payouts.PremiumMultiplier` (x1.1) on match Medals, on top of the best boost
(`PremiumPerksService`, attribute `PremiumMember`). The VIP panel offers Premium to anyone without it.

**Level-up flow.** A level gained in a match pops no reveal on the results screen. Its rewards wait on the Level
Rewards road and the level plate's badge counts them. When the lobby's pace gives it a turn
([UI.md](UI.md#lobby-pace)), `LevelRoadPromptController` shows a "LEVEL N!" reveal of what the new levels unlocked to
play with (weapons, skins, effects, fuel) when the level was gained on this server, and rewards waiting on the road get
a "N LEVEL REWARDS WAITING!" toast with a CLAIM button that opens it, where the claim, the VIP row and the Club offer
are seen together. The road never opens by itself.

## Policy compliance (randomness)

The game sells random-outcome products: the Premium Skin and Premium Blast Crates (cosmetics) and the War Crate
(weapons) for Robux, and the Skin, Blast and Weapons Crates for Medals. Medal crates count as paid random items too,
because Medals are sold for Robux. Roblox's paid random item policy is honoured like this:

- **Odds are disclosed before purchase.** Every crate row shows its drops with their percentages, from the same
  `CrateConfig` weights the server rolls, normalised to 100%. Its ODDS button opens the full list (`LobbyOdds`,
  `Shop/OddsPanelController`): every outcome with its chance per roll, adding up to 100% (rounded, with a note saying
  so), an owned drop still listed with what it pays instead (+N Medals or +N XP), each row coloured by the item's own
  rarity (`Shared/Util/Data/ItemRarity`, the same colour as the reveal). Held items that roll (crate items, Wheel Spin,
  Pick Any Card, Medal Ball, Skin Ticket) have the same ODDS button in the inventory, and the Starter Pack's Skin
  Ticket line has one before the buy. The odds come from `Shared/Util/Data/RandomOdds`, which works them out the way
  `CrateService` rolls: a crate's drops (jackpots included), a Skin Ticket as its `SkinTicketChance` of a Premium Skin Crate
  skin not owned yet and the rest one Skin Crate, a Pick Any Card as the mix of its full table and the upper half its `BigCards` roll from, a Medal Ball over
  `RewardsConfig.CoinGacha`. VIP-row crate items and the Club's road crates show no odds before they open
  ([Open issues](#open-issues)).
- **Boosts never speed a random prize up for restricted players.** Their Supply Drop bar counts only base Medals
  (`SupplyDropService`), since Medal boosts and VIP are bought with Robux.
- **Restricted players cannot buy.** `RandomItemPolicy` reads
  `PolicyService:GetPolicyInfoForPlayerAsync(player).ArePaidRandomItemsRestricted`. Only an explicit `false` allows
  crates; an error counts as restricted. Restricted players see no crates, and the server refuses both the Robux prompt
  and a Medal open. Medal and Robux rerolls are refused too (their buttons hide); Tank Club's free rerolls are not, and
  neither is All Weapons, which gives a fixed set. The Supply Drop's Robux SKIP is refused and hidden, since the box it
  opens early is still a random crate. Random items that Medals or Robux could reach pay Medals instead: VIP-row items
  (`VipTrackConfig.NoRandomMedals`), quest items (`QuestConfig.NoRandomMedals`, since daily quests can be swapped for
  Medals) and the Daily Challenge all-three prize (`StageConfig.DailyPrizeNoRandomMedals`, as a SKIP can finish it).
- **Restricted players buy outright instead.** Nothing a crate drops is out of their reach. The shop swaps its Crates
  section and tab for Weapons, Explosions and Skins sections that list only the drops with a `PremiumShopConfig`
  Robux product (no Medal buttons). Every drop can be bought for Medals at its `MedalPriceConfig` price in the
  Weapons panel instead (`MedalStoreService`, which refuses anyone allowed crates), which also offers early Medal buys
  for level unlocks, and the lobby hides its CRATES button. Players allowed crates
  see the reverse: crates, and no direct-buy sections.
- **Both versions can be tested.** `RandomItemPolicy` mirrors its answer to the player's `PaidRandomAllowed`
  attribute, which every screen follows live. An admin forces it with `/lootbox on|off|auto [name]` or the LOOT BOXES
  buttons in the admin panel; `auto` goes back to PolicyService.
- **The server rolls.** The client names the crate and the pack size, never the reward. Each roll uses a fresh `Random`.
- **Duplicates are converted, not re-rolled,** so the disclosed odds stay true ([ECONOMY.md](ECONOMY.md#crates)).
- Only the War and Weapons Crates (and the Club's road War Crates) hold gameplay weapons, besides the free universal crate rewards (Universal, Rare, Epic, Legendary). No crate holds ammo or tank
  stats.

Free random rewards (Skin Tickets, Pick Any Card, Medal Ball Gacha, level-road crate items, the Supply Drop, daily,
playtime, collection and mastery rewards) are earned by play and are not paid random items, so restricted accounts
still get and open them. The same items count as paid when Robux reaches them (above). Nothing can be traded or
gifted between players.

#### Fixed prizes

Where a paid product holds a random item (the Starter Pack's Skin Ticket, the Club's extra level-road copy and road
crate), a restricted account gets that item's fixed prize instead of being refused, so nothing it pays for is left to
chance:

- The prize is the item's most likely drop the player does not have yet, else its most likely drop (ties go to the
  first listed); a Skin Ticket with every premium skin owned pays `SkinTicketFallbackMedals`. Pick Any Card and Medal
  Ball Gacha pay their most likely Medal amount. Duplicates pay their `duplicateMedals` or `duplicateXp`, never the
  chance-based XP boost (`CrateService:OpenFixedCrate`, `OpenFixedItem`).
- It is named before the buy: `CrateService` mirrors it to the player's `FixedPrize_<id>` attributes for the Skin
  Ticket and every `RoadCrates` crate, refreshed when the collection or the policy changes; `Shared/Util/Data/FixedPrize`
  reads them for the Starter Pack panel, the HUD card and the Club road badges.
- Receipt grants never ask PolicyService (which can yield): they read `RandomItemPolicy.Cached`, where an account not
  looked up yet counts as restricted. That covers crates, product items, the Robux reroll, the Supply SKIP and the
  Daily SKIP's prize.

Also required:

- Anything described as limited-time must actually be limited-time, and the deadline must be shown.
- Any discount must be against a price that was genuinely charged.

## Release checklist

- [ ] Every product and pass is created under **this universe** (not a personal account or an old universe).
- [ ] No id is `0` for anything visible in the store.
- [ ] Dashboard prices match the targets above.
- [ ] Dashboard names are clean (no stray whitespace or placeholder names).
- [ ] Every product has been test-purchased in Studio and the grant confirmed. Boost products grant through
      `BoostService` but nothing sells them; test them before a screen does.
- [ ] No sellable item touches an in-match value except the [designer exceptions](#designer-exceptions). Grep every
      boost effect key against the Tank, Weapon and Round configs.
- [ ] Buying a weapon upgrade, and a Streak Save, levels or restores the right thing, and an expired one refunds Medals.
- [ ] Every crate row shows every drop's odds, and they match `CrateConfig`; its ODDS list adds up to 100%.
- [ ] A player with `ArePaidRandomItemsRestricted` sees no crates and can neither be prompted for one nor open a Medal
      crate.
- [ ] With `/lootbox off`, every crate drop can be bought in the shop (premium for Robux, the rest for Medals), and with
      `/lootbox on` the direct-buy sections are gone.
- [ ] No crate holds ammo or tank stats.

## Open issues

A weapon upgrade's Robux prompt is refused while an earlier one is still open or its receipt is on its way
(`UPGRADE_LOCK_SECONDS`, 120 s), because `PendingWeaponUpgrade` holds one weapon: a second prompt would otherwise
retarget the first receipt or buy the same level twice. The ODDS footer states the duplicate XP boost's chance.

- **Boost tiers have no storefront** (see [What is sold](#what-is-sold)).

## Verifying ids

`GetProductInfo` resolves ids from **any** universe and caches aggressively, so it cannot prove that a product belongs
to this universe. Dump the real list instead (Edit mode works):

```lua
local pages = game:GetService("MarketplaceService"):GetDeveloperProductsAsync()
while true do
	for _, p in ipairs(pages:GetCurrentPage()) do
		print(p.ProductId, p.Name, p.PriceInRobux)
	end
	if pages.IsFinished then break end
	pages:AdvanceToNextPageAsync()
end
```
