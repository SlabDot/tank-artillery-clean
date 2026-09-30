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
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Packet = require(ReplicatedStorage.Packages.Packet)

Packet("Notify", Packet.Any) -- server -> client { text, kind }
Packet("PlayEffect", Packet.Any) -- server -> client { id, pos }
Packet("AdminCommand", Packet.Any) -- client -> server { text }
Packet("JoinTelemetry", Packet.Any) -- client -> server { revealSeconds }
Packet("ToggleSetting", Packet.Any) -- client -> server { setting, value }
Packet("Tutorial", Packet.Any) -- both ways { step }

Packet("CurrencyUpdate", Packet.Any) -- server -> client { currency }
Packet("EarnPopup", Packet.Any) -- server -> client { amount, source, pos = { x, y, z }? }

Packet("QueueState", Packet.Any) -- server -> client { inQueue, size, needed, startsIn? }
Packet("RequestQueue", Packet.Any) -- client -> server {}
Packet("JoinQueue", Packet.Any) -- client -> server {}
Packet("LeaveQueue", Packet.Any) -- client -> server {}

Packet("RoundState", Packet.Any) -- server -> all { phase, startedAt, duration, players = { { userId, status } } }
Packet("RequestRoundState", Packet.Any) -- client -> server {}
Packet("RoundResult", Packet.Any) -- server -> client { outcome, escaped, caught, currency, xp, secrets }

Packet("JoeStateChanged", Packet.Any) -- server -> all { state, room?, awayUntil? }
Packet("JoeHint", Packet.Any) -- server -> one client { distance, dirX, dirZ, visible } perception cue only
Packet("SuspicionUpdate", Packet.Any) -- server -> one client { value } 0..1, authoritative
Packet("SpottedAlert", Packet.Any) -- server -> all { userId }
Packet("JoeStunned", Packet.Any) -- server -> all { seconds, cause }
Packet("NoiseEmitted", Packet.Any) -- server -> all { kind, pos = { x, y, z }, loudness }

Packet("MaterialSnapshot", Packet.Any) -- server -> client { nodes = { { uid, materialId, pos } } }
Packet("RequestMaterials", Packet.Any) -- client -> server {}
Packet("CollectMaterial", Packet.Any) -- client -> server { uid }
Packet("CarrySnapshot", Packet.Any) -- server -> one client { materials = { [materialId] = n }, items = { { itemId, charges } } }

Packet("CraftSnapshot", Packet.Any) -- server -> one client { recipes = { { id, craftable, missing } } }
Packet("RequestCrafting", Packet.Any) -- client -> server {}
Packet("CraftItem", Packet.Any) -- client -> server { recipeId }
Packet("CraftResult", Packet.Any) -- server -> client { recipeId, ok, reason? }
Packet("UseItem", Packet.Any) -- client -> server { itemId, targetUid? }
Packet("DropItem", Packet.Any) -- client -> server { itemId }
Packet("RecipeDiscovered", Packet.Any) -- server -> client { recipeId }

Packet("ObjectiveSnapshot", Packet.Any) -- server -> all { active, objectives = { { id, name, state, requiresItem? } }, required, completed, exitsOpen }
Packet("RequestObjectives", Packet.Any) -- client -> server {}
Packet("InteractObjective", Packet.Any) -- client -> server { objectiveId, uid? }
Packet("ObjectiveResult", Packet.Any) -- server -> client { objectiveId, ok, reason? }
Packet("SecretFound", Packet.Any) -- server -> client { secretId, currency }

Packet("Interact", Packet.Any) -- client -> server { kind, uid }
Packet("InteractResult", Packet.Any) -- server -> client { kind, uid, ok, reason? }
Packet("DoorState", Packet.Any) -- server -> all { uid, open, locked }
Packet("HideEnter", Packet.Any) -- client -> server { uid }
Packet("HideExit", Packet.Any) -- client -> server {}
Packet("HideState", Packet.Any) -- server -> one client { uid?, seen }

Packet("Sabotage", Packet.Any) -- client -> server { uid }
Packet("SabotageResult", Packet.Any) -- server -> client { uid, ok, reason?, readyAt? }

Packet("DownedState", Packet.Any) -- server -> all { userId, downed, bleedOutAt? }
Packet("ReviveStart", Packet.Any) -- client -> server { userId }
Packet("ReviveCancel", Packet.Any) -- client -> server {}
Packet("ReviveProgress", Packet.Any) -- server -> client { userId, progress }

Packet("EscapeAttempt", Packet.Any) -- client -> server { exitUid }
Packet("EscapeState", Packet.Any) -- server -> client { exitUid?, progress, blockedBy? }
Packet("PlayerEscaped", Packet.Any) -- server -> all { userId, timeSurvived }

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

Packet("LeaderboardSnapshot", Packet.Any) -- server -> client { category, rows = { { userId, name, value, rank } } }
Packet("RequestLeaderboard", Packet.Any) -- client -> server { category }

Packet("StatsSnapshot", Packet.Any) -- server -> client { stats }
Packet("RequestStatsData", Packet.Any) -- client -> server {}
Packet("RankSnapshot", Packet.Any) -- server -> client { rank, points, nextPoints }
Packet("RequestProgressionData", Packet.Any) -- client -> server {} replies ClassSnapshot, RankSnapshot

Packet("QuestSnapshot", Packet.Any) -- server -> client { board, complete, quests = { { id, text, progress, target, claimable, rewards } } }
Packet("RequestQuestData", Packet.Any) -- client -> server {}
Packet("ClaimQuest", Packet.Any) -- client -> server { id }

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
Packet("RequestHideState", Packet.Any) -- client -> server {}

Packet("HungerState", Packet.Any) -- server -> client { hunger, max, starving, canSprint, inRound }
Packet("RequestHungerState", Packet.Any) -- client -> server {}

Packet("StaminaState", Packet.Any) -- server -> client { stamina, max, sprinting, exhausted, canSprint }
Packet("SprintIntent", Packet.Any) -- client -> server { sprinting }
Packet("RequestStaminaState", Packet.Any) -- client -> server {}

Packet("LeaveMatch", Packet.Any) -- client -> server {} quit the round early, back to the lobby

Packet("JoeDebug", Packet.Any) -- server -> admin client { enabled, notice?, rig?, joe?, layers?, items? }, see JoeDebugService
Packet("HidePeek", Packet.Any) -- client -> server { peeking } lean out of a hiding spot
Packet("SubmitCode", Packet.Any) -- client -> server { objectiveId, code } keypad answer for a Code objective

return {}
