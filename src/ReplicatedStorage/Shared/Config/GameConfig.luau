--!strict
local GameConfig = {}

GameConfig.Currencies = {
	Currency = { startAmount = 250 },
}

-- Payouts are settled once, at the end of a round, by RewardService. There is no passive income.
GameConfig.Payouts = {
	Objective = 40,
	Escape = 150,
	Secret = 75,
	MaterialCollected = 2,
	ItemCrafted = 8,
	JoeStunned = 15,
	Revive = 25,
	-- Currency per second survived, capped at SurvivalCapSeconds so hiding in a corner for a
	-- whole round still pays less than one objective.
	SurvivalPerSecond = 0.05,
	SurvivalCapSeconds = 240,
	-- Applied to the whole round payout when every living player escaped.
	TeamEscapeMultiplier = 1.25,
	-- Applied when the round ended in Caught or TimeUp; a loss still pays something.
	LossMultiplier = 0.5,
}

-- Account-level XP, split evenly across the classes a player used during the round.
GameConfig.Experience = {
	PerObjective = 60,
	PerEscape = 200,
	PerSecret = 100,
	PerMinuteSurvived = 20,
}

-- Rank is a ladder over lifetime stats: points = sum of stat * weight, placed on Thresholds.
-- Rank n is reached at Thresholds[n]; the first entry must be 0.
GameConfig.Rank = {
	Thresholds = { 0, 300, 900, 2000, 4000, 7000, 11000, 17000, 25000, 36000 },
	PointsPerStat = {
		MatchesPlayed = 10,
		Escapes = 60,
		ObjectivesCompleted = 15,
		SecretsFound = 40,
		JoeStuns = 20,
	},
}

-- Roblox badge ids for this universe; id 0 skips the award. `stat` is a ProfileTemplate.Stats counter.
GameConfig.Badges = {
	FirstEscape = { id = 0, stat = "Escapes", atLeast = 1 },
	Escapes25 = { id = 0, stat = "Escapes", atLeast = 25 },
	Secrets10 = { id = 0, stat = "SecretsFound", atLeast = 10 },
	Matches100 = { id = 0, stat = "MatchesPlayed", atLeast = 100 },
}

-- While false, TutorialService reports every player as completed and writes nothing to the
-- profile, so flipping it back resumes each player's saved progress.
GameConfig.TutorialEnabled = true

-- PlayerWalkSpeed and PlayerJumpHeight are duplicated in default.project.json
-- (StarterPlayer.CharacterWalkSpeed / CharacterJumpHeight). Change both together.
GameConfig.Movement = {
	LobbyWalkSpeed = 20,
	PlayerWalkSpeed = 16,
	PlayerSprintSpeed = 24,
	PlayerCrouchSpeed = 7,
	PlayerJumpHeight = 6.2,
	-- The stock Animate script scales locomotion playback by WalkSpeed / 16.
	PlayerAnimMaxSpeed = 1.4,
	-- Tallest ledge StepAssistController lifts the player onto; stairs and low furniture
	-- must never trap a player who is being chased.
	PlayerStepHeight = 3,
	DownedCrawlSpeed = 4,
}

GameConfig.Stamina = {
	Max = 100,
	-- Sprinting for 8.3s from full drains the bar; regen is slower than spend on purpose.
	DrainPerSecond = 12,
	RegenPerSecond = 9,
	-- Seconds of not sprinting before regen begins.
	RegenDelay = 1.5,
	-- Stamina needed to start sprinting again after hitting zero.
	SprintUnlockAt = 15,
	-- One vault or window climb.
	VaultCost = 15,
}

GameConfig.Hunger = {
	-- The authored StarterGui.Main.Hunger copy reads "Hunger (0/100)"; changing Max means
	-- retouching that label in Studio.
	Max = 100,
	StartAt = 100,
	-- Empties a full bar in about five minutes of walking, two of sprinting.
	DrainPerSecond = 0.33,
	-- Drain is scaled by how fast the character is actually moving, so sprinting costs hunger
	-- as well as stamina without HungerService knowing the sprint system exists.
	SprintMultiplier = 2.5,
	IdleMultiplier = 0.5,
	-- At zero a player cannot sprint and walks at this fraction of PlayerWalkSpeed.
	StarvingWalkSpeedMultiplier = 0.6,
	-- Hunger needed before sprinting unlocks again after hitting zero.
	SprintUnlockAt = 10,
	TickSeconds = 0.5,
	Food = {
		-- Food props are authored in the house; a round arms this many of them at random, so
		-- the same pantry is not a guaranteed meal every match.
		MaxPickups = 24,
		PickupHoldSeconds = 0.4,
		PromptDistance = 10,
		-- On top of the authored props, a round places this many meals from
		-- ReplicatedStorage.Assets.Food on random JoeFoodSpawn points.
		SpawnCount = 10,
		SpawnWeights = {
			Fries = 6,
			CoffeeCake = 5,
			StrawberryPie = 4,
			SpicySoup = 4,
			BreakfastWaffle = 4,
			CornWrap = 3,
			LoadedDog = 2,
			VeggieBurger = 2,
		},
	},
}

GameConfig.Interaction = {
	-- Max studs between a player and a prop for any interact/sabotage/pickup intent to count.
	Reach = 12,
	-- Seconds a player must hold to take a material or open a container.
	PickupHoldSeconds = 0.4,
	-- Seconds to revive a downed teammate; two revivers do not stack.
	ReviveSeconds = 6,
	-- Seconds a downed player has before they count as caught.
	BleedOutSeconds = 45,
	-- Downs a player can take in one round before the next down is an instant catch.
	DownsBeforeCaught = 2,
}

GameConfig.Mobile = {
	-- Touch devices lose the keyboard sprint modifier, so sprint is a toggle there.
	SprintIsToggle = true,
}

-- Who can run chat commands (CommandService) and open the admin panel. AllowInStudio lets
-- anyone use them in Studio; live servers allow only these. Prefer UserIds: names can change.
GameConfig.Admins = {
	AllowInStudio = true,
	UserIds = {} :: { number },
	Names = {} :: { string },
}

-- Players who get a permanent Highlight (AdminHighlightService). Separate from Admins on
-- purpose: being an admin does not glow, and glowing grants no commands.
GameConfig.HighlightedUserIds = {} :: { number }

GameConfig.Debug = {
	-- Draws Joe's vision cone, path waypoints and current state above his head. Never for live.
	JoeAI = false,
	-- Draws noise events as expanding spheres with their loudness.
	Stimulus = false,
	-- Players get effectively unlimited Currency and spends are free. Keep off for live.
	UnlimitedMoney = false,
	Sound = false,
	-- Studio only: joining a playtest drops you straight into a round, no pad or queue needed.
	AutoStartRound = true,
}

GameConfig.Leaderboards = {
	-- OrderedDataStore categories; the key is also the ProfileTemplate.Stats counter.
	Categories = { "Wins", "Escapes", "ObjectivesCompleted", "CurrencyEarned", "SecretsFound", "MatchesPlayed" },
	TopCount = 50,
	RefreshSeconds = 120,
}

GameConfig.Monetization = {
	-- A Robux prompt for a product with no id (0) grants it free instead of "Coming soon".
	-- Real ids always prompt. Keep off for live.
	FakePurchases = false,
}

GameConfig.Data = {
	StoreName = "JoeGame_v1",
	AutosaveSeconds = 120,
	StudioSaveDisabled = false, -- set true to skip DataStore writes while testing in Studio
}

return GameConfig
