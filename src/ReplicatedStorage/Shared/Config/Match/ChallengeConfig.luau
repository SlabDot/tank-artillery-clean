--!strict
-- Boss challenges on the Play menu's CHALLENGES tab: one player, or a whole party, against one giant bot tank. A
-- challenge plays and pays like the practice duel, so it can't be farmed.

export type Difficulty = "Easy" | "Normal" | "Hard"
export type Boss = {
	name: string,
	level: number,
	-- A StageConfig.Skills hand.
	skill: "Easy" | "Normal" | "Hard" | "Boss",
	-- Max health is TankConfig.MaxHealth times this for every player on the other side.
	healthPerPlayer: number,
	-- Drawn this many times a normal tank's size, and hit as big.
	scale: number,
	skinId: string?,
	explosionId: string?,
	-- Its draft hands are dealt from these only (beside the unlimited default weapon).
	weapons: { string },
}
export type Challenge = {
	id: string,
	name: string,
	difficulty: Difficulty,
	twist: string,
	banner: string,
	reward: string,
	boss: Boss,
}

local ChallengeConfig = {}

ChallengeConfig.Challenges = {
	{
		id = "BossEasy",
		name = "Boss Tank",
		difficulty = "Easy",
		twist = "GIANT TANK",
		banner = "rbxassetid://82288704222424",
		reward = "XP + MEDALS",
		boss = {
			name = "MEGA TANK",
			level = 20,
			skill = "Easy",
			healthPerPlayer = 2.25,
			scale = 2,
			skinId = "Arcade",
			weapons = { "KnockKnock", "PopcornParty", "BloomBoom" },
		},
	},
	{
		id = "BossNormal",
		name = "Boss Tank",
		difficulty = "Normal",
		twist = "GIANT TANK",
		banner = "rbxassetid://119953513821837",
		reward = "XP + MEDALS",
		boss = {
			name = "MEGA TANK",
			level = 50,
			skill = "Normal",
			healthPerPlayer = 3,
			scale = 2,
			skinId = "Arcade",
			explosionId = "GalaxyGulp",
			weapons = { "PorcuPop", "PencilPop", "DirtShark", "SteelStampede" },
		},
	},
	{
		id = "BossHard",
		name = "Boss Tank",
		difficulty = "Hard",
		twist = "GIANT TANK",
		banner = "rbxassetid://71602912318320",
		reward = "XP + MEDALS",
		boss = {
			name = "MEGA TANK",
			level = 90,
			skill = "Hard",
			healthPerPlayer = 4,
			scale = 2,
			skinId = "Arcade",
			explosionId = "GalaxyGulp",
			weapons = { "CrayonRain", "SpaceSnacks", "BunkerBuster", "SteelStampede" },
		},
	},
} :: { Challenge }

function ChallengeConfig.Get(id: any): Challenge?
	for _, challenge in ChallengeConfig.Challenges do
		if challenge.id == id then
			return challenge
		end
	end
	return nil
end

return ChallengeConfig
