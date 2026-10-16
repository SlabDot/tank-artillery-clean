--!strict
--[[
	Declares every packet, on both server and client.

	Packet ids are POSITIONAL: the server assigns id = declaration order and publishes it as a
	RemoteEvent attribute; the client reads the id back by name. Inserting, reordering or deleting
	any line below shifts every id after it, and a client that booted against the old order will
	decode the wrong packet. Append new packets at the very END of this file, never in the middle,
	and never delete a line — retire a packet by leaving it declared and unused.

	Every user must require this module before calling Packet("<Name>").
--]]

local Packet = require("@game/ReplicatedStorage/Packages/Packet")

Packet("Notify", Packet.Any) -- server -> client { text, kind }
Packet("PlayEffect", Packet.Any) -- server -> client { id, pos }
Packet("AdminCommand", Packet.Any) -- client -> server { text }
Packet("JoinTelemetry", Packet.Any) -- client -> server { revealSeconds }
Packet("ToggleSetting", Packet.Any) -- client -> server { setting, value }

Packet("CurrencyUpdate", Packet.Any) -- server -> client { currency }
Packet("EarnPopup", Packet.Any) -- server -> client { amount, source, pos = { x, y, z }? }

Packet("QueueState", Packet.Any) -- server -> client { mode, sizes = { FFA, Teams }, inQueue, size, needed, max, open, startsIn? }
Packet("RequestQueue", Packet.Any) -- client -> server {}
Packet("JoinQueue", Packet.Any) -- client -> server { mode? = "FFA" | "Teams" }
Packet("LeaveQueue", Packet.Any) -- client -> server {}

Packet("RoundState", Packet.Any) -- server -> all { phase, startedAt, duration, matchId, mode, players = { { userId, status, team } } }
Packet("RequestRoundState", Packet.Any) -- client -> server {}
Packet("RoundResult", Packet.Any) -- server -> client { outcome, status, mode, winnerTeam?, team, winnerUserId?, currency, xp, damage, kills }
Packet("LeaveMatch", Packet.Any) -- client -> server {} quit the round early, back to the lobby

Packet("ArenaState", Packet.Any) -- server -> all or one { matchId, mode, seed, heights, origin, wind, tanks (each with team), turn }
Packet("RequestArenaState", Packet.Any) -- client -> server {}
Packet("TurnState", Packet.Any) -- server -> all { userId, startedAt, duration, wind, turnNumber }
Packet("AimUpdate", Packet.Any) -- both ways, client { angle, power, weaponId? }, server { userId, angle, power, weaponId? }
Packet("MoveIntent", Packet.Any) -- client -> server { dir } -1, 0 or 1
Packet("FireShot", Packet.Any) -- client -> server { angle, power, weaponId }
Packet("ShotFired", Packet.Any) -- server -> all { userId, weaponId, samples, flightSeconds, impact = { x, y } }
Packet("BlastResolved", Packet.Any) -- server -> all { x, y, crater, radius, first, last, heights, tanks, hits }
Packet("TankUpdate", Packet.Any) -- server -> all { userId, x, y, health, fuel, alive, ammo? }
Packet("ShotResult", Packet.Any) -- server -> client { ok, reason? }

Packet("ClassSnapshot", Packet.Any) -- server -> client { equipped, classes = { { id, owned, locked, requirement } } }
Packet("RequestClasses", Packet.Any) -- client -> server {}
Packet("EquipClass", Packet.Any) -- client -> server { classId }
Packet("UnlockClass", Packet.Any) -- client -> server { classId }
Packet("ClassResult", Packet.Any) -- server -> client { classId, action, ok, reason? }
Packet("ClassLeveledUp", Packet.Any) -- server -> client { classId, level }

Packet("ShopSnapshot", Packet.Any) -- server -> client { categories = { { id, entries = { { id, price, owned, locked, requirement } } } } }
Packet("RequestShop", Packet.Any) -- client -> server {}
Packet("BuyShopItem", Packet.Any) -- client -> server { entryId }
Packet("ShopResult", Packet.Any) -- server -> client { entryId, ok, reason? }
Packet("EquipCosmetic", Packet.Any) -- client -> server { slot, cosmeticId }

Packet("LeaderboardSnapshot", Packet.Any) -- server -> client { category, rows = { { userId, name, value, rank } }, me = { value, rank? } }
Packet("RequestLeaderboard", Packet.Any) -- client -> server { category } or { categories = { ... } }

Packet("StatsSnapshot", Packet.Any) -- server -> client { stats }
Packet("RequestStatsData", Packet.Any) -- client -> server {}
Packet("RankSnapshot", Packet.Any) -- server -> client { rank, points, nextPoints }
Packet("RequestProgressionData", Packet.Any) -- client -> server {} replies ClassSnapshot, RankSnapshot

Packet("QuestSnapshot", Packet.Any) -- server -> client { board, complete, quests = { { id, text, progress, target, claimable, rewards } } }
Packet("RequestQuestData", Packet.Any) -- client -> server {}
Packet("ClaimQuest", Packet.Any) -- client -> server { board, questId }

Packet("PromptProduct", Packet.Any) -- client -> server { key }
Packet("PromptGamepass", Packet.Any) -- client -> server { key }
Packet("OpenCashStore", Packet.Any) -- server -> client {}
Packet("GiftPrepare", Packet.Any) -- client -> server { productId, targetUserId }
Packet("BuyBoost", Packet.Any) -- client -> server { boostId }
Packet("BoostsChanged", Packet.Any) -- server -> client { tiers = { [boostId] = tier } }
Packet("DailyRewardUpdate", Packet.Any) -- server -> client { streak and claim state, see DailyRewardService }
Packet("ClaimDailyReward", Packet.Any) -- client -> server {}
Packet("RequestDailyRewardData", Packet.Any) -- client -> server {}
Packet("PlaytimeRewardUpdate", Packet.Any) -- server -> client { reward index and timers, see PlaytimeRewardService }
Packet("ClaimPlaytimeReward", Packet.Any) -- client -> server {}
Packet("RequestPlaytimeData", Packet.Any) -- client -> server {}
Packet("GroupRewardCheck", Packet.Any) -- client -> server {}
Packet("GroupRewardResult", Packet.Any) -- server -> client { Status, ok, reward }
Packet("FriendBoostUpdate", Packet.Any) -- server -> client { FriendCount }
Packet("RequestFriendBoostData", Packet.Any) -- client -> server {}

Packet("InventoryUpdate", Packet.Any) -- server -> client { medals, keys, items, coinBoostUntil }
Packet("RequestInventory", Packet.Any) -- client -> server {}
Packet("OpenCrate", Packet.Any) -- client -> server { crateId, count }
Packet("CrateResult", Packet.Any) -- server -> client { ok, crateId, rewards = { { kind, id, amount } }, reason }
Packet("CosmeticsSnapshot", Packet.Any) -- server -> client { skins, explosions, equippedSkin, equippedExplosion }
Packet("RequestCosmetics", Packet.Any) -- client -> server {}
Packet("EquipLoadout", Packet.Any) -- client -> server { kind = "Skin" | "Explosion", id }
Packet("ArsenalSnapshot", Packet.Any) -- server -> client { level, xp, unlocked = { weaponId } }
Packet("RequestArsenal", Packet.Any) -- client -> server {}
Packet("MatchStats", Packet.Any) -- server -> all { mode, rows = { { userId, name, team, damage, kills, deaths, assists, ping } } }
Packet("RequestMatchStats", Packet.Any) -- client -> server {}
Packet("QuestState", Packet.Any) -- server -> client { boards = { [board] = { quests, resetsAt? } }, skipCost, completeAllCost }
Packet("RequestQuests", Packet.Any) -- client -> server {}
Packet("SkipQuest", Packet.Any) -- client -> server { board, questId }
Packet("CompleteAllQuests", Packet.Any) -- client -> server { board }
Packet("WinStreakBoard", Packet.Any) -- server -> client { rows = { { rank, userId, name, streak } }, mine, best }
Packet("RequestWinStreaks", Packet.Any) -- client -> server {}
Packet("SendSticker", Packet.Any) -- client -> server { id }
Packet("StickerShown", Packet.Any) -- server -> all { userId, id }
Packet("SetSettingValue", Packet.Any) -- client -> server { key, value }
Packet("PlayerStats", Packet.Any) -- server -> client { name, level, stats = { ... }, playtime, topWeapons = { { id, uses } } }
Packet("RequestPlayerStats", Packet.Any) -- client -> server {}
Packet("WeaponLevels", Packet.Any) -- server -> client { levels = { [weaponId] = level }, xp = { [weaponId] = xp } }
Packet("UpgradeWeapon", Packet.Any) -- client -> server { weaponId }
Packet("UpgradeResult", Packet.Any) -- server -> client { ok, weaponId, level?, reason? }
Packet("PartyState", Packet.Any) -- server -> client { leaderId?, isLeader, maxSize, members, invites = { { userId, name, expiresIn } }, sent }
Packet("PartyInvite", Packet.Any) -- client -> server { userId }
Packet("PartyRespond", Packet.Any) -- client -> server { leaderId, accept }
Packet("PartyLeave", Packet.Any) -- client -> server {}
Packet("DraftOffer", Packet.Any) -- server -> client { choices = { weaponId }, rerollCost, allCost, endsAt, picked? }
Packet("DraftPick", Packet.Any) -- client -> server { weaponId }
Packet("DraftReroll", Packet.Any) -- client -> server {}
Packet("DraftTakeAll", Packet.Any) -- client -> server {}
Packet("StartPractice", Packet.Any) -- client -> server { kind = "Solo" | "Bot" }
Packet("RequestPartyState", Packet.Any) -- client -> server {}
Packet("FieldState", Packet.Any) -- server -> all { round, objects = { { id, kind, x, y, x2?, y2?, dirX?, dirY?, roundsLeft } } }
Packet("StreakSaveOffer", Packet.Any) -- server -> client { streak, expiresAt, medals, robux, step, steps } or { closed = true }
Packet("PartyManage", Packet.Any) -- client -> server { action = "kick" | "promote" | "cancel", userId }
Packet("RequestWeaponPreview", Packet.Any) -- client -> server { weaponId }
Packet("WeaponPreview", Packet.Any) -- server -> client { weaponId, level, shooterId, targetId, heights, tanks, shot, events = { { at, blast? , tanks? } }, duration } or { weaponId, failed }
Packet("ResetDailyQuests", Packet.Any) -- client -> server {} (swap in new daily quests once every one is claimed)
Packet("MatchWaiting", Packet.Any) -- server -> client (match servers) { phase = "Waiting" | "Starting" | "Leaving", mode, startsAt, seats = { { userId, name, level?, look?, team, joined } } }
Packet("StarterClaimed", Packet.Any) -- client -> server {} (the starter rolls were claimed; the first match's first turn waits for it)
Packet("TutorialStep", Packet.Any) -- client -> server { step = "Drive" | "Aim" | "Weapon" | "Tanks" | "Weapons" | "Daily" } (a first-match hint or lobby guide step was done, for the onboarding funnel)
Packet("FunnelStep", Packet.Any) -- client -> server { funnel, step } (a panel opened or a reward claimed; only FunnelConfig's client steps count)
Packet("ClaimLevelReward", Packet.Any) -- client -> server { level } (claim one reached level's reward from the Level Rewards panel)
Packet("ClaimAllLevelRewards", Packet.Any) -- client -> server {} (claim every reached, unclaimed level reward)
Packet("BuyWithMedals", Packet.Any) -- client -> server { kind = "Weapon"|"Explosion"|"Skin", id } (buy a crate drop outright; crate-free accounts only)
Packet("BuyWithMedalsResult", Packet.Any) -- server -> client { ok, kind, id, reason? }
Packet("RestoreStreakWithMedals", Packet.Any) -- client -> server {} (restore the lost win streak at today's Medal price)
Packet("ClaimVipReward", Packet.Any) -- client -> server { level } (claim one reached level's VIP track reward; VIP owners only)
Packet("ClaimAllVipRewards", Packet.Any) -- client -> server {} (claim every reached, unclaimed VIP track reward)
Packet("PromptSubscription", Packet.Any) -- client -> server {} (open Roblox's purchase prompt for the Tank Club subscription)
Packet("AdminPreview", Packet.Any) -- server -> client { kind } (an admin command's visual preview, e.g. "perfect")
Packet("RequestStages", Packet.Any) -- client -> server {} (ask for StageState)
Packet("StageState", Packet.Any) -- server -> client { stars, chests, unlocked, day, picks, dailyCleared, dailyChest }
Packet("PlayStage", Packet.Any) -- client -> server { id } (start a Campaign or Daily Challenge stage)
Packet("StageResult", Packet.Any) -- server -> client { id, stars, best, won, medals, chest } (a stage just ended)
Packet("RequestRooms", Packet.Any) -- client -> server {} (ask for RoomState)
Packet("RoomState", Packet.Any) -- server -> client { rooms = { { id, hostId, hostName, mode, friends, bots, members } } }
Packet("RoomAction", Packet.Any) -- client -> server { action = "create"|"join"|"leave"|"start"|"bots", mode?, friends?, bots?, roomId? }
Packet("Challenge", Packet.Any) -- client -> server { userId } (challenge a player in this lobby to a 1v1)
Packet("ChallengeOffer", Packet.Any) -- server -> client { fromId, fromName, expiresAt } (someone challenged you)
Packet("ChallengeRespond", Packet.Any) -- client -> server { fromId, accept } (answer a challenge)
Packet("SeenState", Packet.Any) -- server -> client { new = { Weapon = { id }, Skin = { id }, Explosion = { id } } }
Packet("MarkSeen", Packet.Any) -- client -> server { kind, id } (the item's card was viewed)
Packet("RequestSeen", Packet.Any) -- client -> server {}
Packet("DupeMeters", Packet.Any) -- server -> client { meters = { [crateId] = n } }
Packet("ClaimDupeMeter", Packet.Any) -- client -> server { crateId, id } (pick an unowned item from a full meter)
Packet("MasteryState", Packet.Any) -- server -> client { weapons = { [weaponId] = { tier, Uses, Damage, Kills } } }
Packet("ClaimMastery", Packet.Any) -- client -> server { weaponId }
Packet("CollectionState", Packet.Any) -- server -> client { points, level, claimed }
Packet("ClaimCollection", Packet.Any) -- client -> server {}
Packet("ClientError", Packet.Any) -- client -> server { message, trace } (a client script error, for ErrorReportService)
Packet("RematchState", Packet.Any) -- server -> client a match's PLAY AGAIN session: choices, vote, what happens next (RematchService)
Packet("MapVote", Packet.Any) -- client -> server { style } the map type for the rematch
Packet("AimHint", Packet.Any) -- both ways: client asks { weaponId, key }; server answers { key, angle?, power? } (first match)
Packet("AirdropCollected", Packet.Any) -- server -> match { id, x, y, userId, contents, weaponId?, amount }
Packet("DeclineRespawn", Packet.Any) -- client -> server {} the destroyed stage player gives up on CONTINUE?
Packet("TakeOverWithMedals", Packet.Any) -- client -> server {} a destroyed player buys a Bot Takeover with Medals
Packet("LiveEvents", Packet.Any) -- server -> client { events = { { eventId?, title?, text?, image?, startsAt?, endsAt? } } }
Packet("RequestLiveEvents", Packet.Any) -- client -> server {} asks for LiveEvents
Packet("RematchSeen", Packet.Any) -- client -> server { matchId } the result screen's PLAY AGAIN / LOBBY just showed
Packet("ClaimAllQuests", Packet.Any) -- client -> server {} (claim every finished quest on every board)
Packet("TeamLocks", Packet.Any) -- server -> client { turnNumber, locked = { userId } } who has locked in this team turn
Packet("CallAirdrop", Packet.Any) -- client -> server {} a destroyed player buys an airdrop call with Medals
Packet("WatchMatch", Packet.Any) -- client -> server { matchId } or, for an admin, { userId } (watch a match here)
Packet("StopWatching", Packet.Any) -- client -> server {} back to the lobby from watching
Packet("RequestWatchSync", Packet.Any) -- client -> server {} the watched arena is drawn: send its turn, field, stats
Packet("RequestWatchList", Packet.Any) -- client -> server {} asks for WatchList
Packet("WatchList", Packet.Any) -- server -> client { games = { { matchId, mode, players, alive, names, userIds } } }
Packet("RequestAdminPlayers", Packet.Any) -- client -> server {} (admins) asks for AdminPlayers
Packet("AdminPlayers", Packet.Any) -- server -> client { players = { { userId, name, matchId?, mode?, status? } } }

return {}
