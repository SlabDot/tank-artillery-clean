--!strict

-- `keys` is for a mouse and keyboard, `touch` for a touch screen and `pad` for a gamepad; a missing one falls back
-- to `keys`.
export type Hint = { title: string, keys: string?, touch: string?, pad: string? }

local FirstMatchConfig = {}

-- A player with no matches played is sent from the lobby straight into a counted 1v1 against the rookie bot.
FirstMatchConfig.Enabled = true
-- Still in the lobby this long after being sent (the teleport failed): the starter rolls play there instead.
FirstMatchConfig.TeleportGiveUpSeconds = 25
-- The starter rolls open this long after the round goes Active, once the Versus splash has swept away.
FirstMatchConfig.RollsDelaySeconds = 1.5
-- The first turn never waits longer than this for the starter rolls to be claimed.
FirstMatchConfig.ClaimWaitSeconds = 45

-- An opponent the new player always beats: it aims MissDistance studs short of them (the server also never lets its
-- blasts hurt them), and has little health and no armour, so a few hits finish it.
FirstMatchConfig.Bot = {
	Name = "Rookie Bot",
	Level = 1,
	ThinkSeconds = 3,
	AngleJitter = 2,
	PowerJitter = 3,
	SpecialChance = 0,
	MissDistance = 45,
	Health = 60,
	Armor = 0,
}

-- The player's turns in their first match last this long, so reading the hints never runs their clock out.
FirstMatchConfig.TurnSeconds = 60

-- Client hint timings. The first hint waits out the map title (about 3.6 s).
FirstMatchConfig.HintStartDelay = 3.6
FirstMatchConfig.GoalSeconds = 3.5
FirstMatchConfig.WeaponSkipSeconds = 7
-- How long NICE! shows after a step is done, before the next hint.
FirstMatchConfig.NiceSeconds = 0.9
-- How long YOUR TURN! stays up on the player's second turn (it also goes once they fire).
FirstMatchConfig.YourTurnSeconds = 5
-- The tank has to drive at least this far (studs) for the drive hint to count as done.
FirstMatchConfig.DriveDistance = 2
-- Degrees or power points the aim has to move for the aim hint to count as done.
FirstMatchConfig.AimChange = 3

-- The lobby guide, step by step: open the level-up crate, equip its skin, see the level road, beat the Rookie Bot
-- again, open the victory crate, upgrade the weapon it held, open the medal bag, spend it on a crate, the daily
-- reward, then PLAY. FirstMatchService moves a player along it.
FirstMatchConfig.LobbyFlow = {
	"Crate",
	"Tanks",
	"Levels",
	"Rematch",
	"WeaponCrate",
	"Weapons",
	"Complete",
	"BuyCrate",
	"Play",
	"Invite",
}
-- Invite is no numbered step: it waits until the player is back from their first real match (this many matches
-- played in all, the two against the Rookie Bot included).
FirstMatchConfig.InviteAfterMatches = 3
-- The crates the guide opens, and what they hold (CrateConfig.Items). The rematch pays the victory crate, whose
-- weapon is topped up to its first upgrade so the guide can show upgrading it; finishing the training pays the
-- medal bag (the Training Chest), revealed at a fixed tier so it lands as a jackpot.
FirstMatchConfig.LevelCrate = "LevelUpCrate"
FirstMatchConfig.VictoryCrate = "VictoryCrate"
FirstMatchConfig.MedalBag = "MedalBag"
FirstMatchConfig.CrateSkin = "Scrapyard"
FirstMatchConfig.CrateWeapon = "DragonSneeze"
-- The crate the guide has them buy with the medal bag (its 1-crate Medal pack).
FirstMatchConfig.BuyCrate = "FreeSkin"
-- How long a crate hint is up before the crate opens.
FirstMatchConfig.CrateHintSeconds = 1.6
-- How long TRAINING COMPLETE! is up before its chest opens.
FirstMatchConfig.CompleteSeconds = 2.4
-- Guide crates that always reveal at this tier (RewardRevealController), whatever their odds say.
FirstMatchConfig.RevealTiers = { MedalBag = "Legendary" } :: { [string]: string }

-- Off: nobody sees the lobby guide. Forced: everyone sees it on
-- every join, whatever they have played, handing out its crates (testing only: it has no effect outside Studio).
FirstMatchConfig.LobbyGuideEnabled = true
FirstMatchConfig.ForceLobbyGuide = true
-- Otherwise it runs for a player back from their first match, only while they have played at most this many matches.
FirstMatchConfig.LobbyGuideMaxMatches = 4
-- The lobby guide waits this long after the lobby is clear (no reveal, no panel) before its first step.
FirstMatchConfig.LobbyGuideDelay = 1.5

FirstMatchConfig.LobbyHints = {
	Crate = { title = "LEVEL UP REWARD!", keys = "You won a Level Up Crate. Tap it open!", pad = "You won a Level Up Crate. Press A to open it!" },
	Tanks = { title = "NEW SKIN!", keys = "Tap TANKS to see your new skin", pad = "Press A on TANKS to see your new skin" },
	Equip = { title = "EQUIP IT!", keys = "Tap EQUIP to put it on your tank", pad = "Press A on EQUIP to put it on your tank" },
	Levels = { title = "LEVEL ROAD", keys = "Tap your level to see what you unlock next", pad = "Press A on your level to see what you unlock next" },
	LevelRoad = { title = "WIN TO LEVEL UP!", keys = "Every match earns XP, and every level unlocks a reward" },
	Rematch = {
		title = "ROUND 2!",
		keys = "Beat the Rookie Bot again to win a NEW WEAPON. Tap PLAY!",
		pad = "Beat the Rookie Bot again to win a NEW WEAPON. Press A on PLAY!",
	},
	WeaponCrate = { title = "VICTORY!", keys = "You won a Victory Crate. Tap it open!", pad = "You won a Victory Crate. Press A to open it!" },
	Weapons = { title = "NEW WEAPON!", keys = "Tap WEAPONS to see Dragon Sneeze", pad = "Press A on WEAPONS to see Dragon Sneeze" },
	Upgrade = {
		title = "UPGRADE IT!",
		keys = "Its weapon XP is full. Tap UPGRADE to make it stronger",
		pad = "Its weapon XP is full. Press A on UPGRADE to make it stronger",
	},
	Complete = { title = "TRAINING COMPLETE!", keys = "You're ready for real battles. Here's your prize!" },
	Shop = { title = "SPEND YOUR MEDALS", keys = "Tap CRATES to open the shop", pad = "Press A on CRATES to open the shop" },
	Buy = { title = "BUY A SKIN CRATE!", keys = "Tap 500 to buy one with your medals", pad = "Press A on 500 to buy one with your medals" },
	Play = { title = "READY TO BATTLE?", keys = "Tap PLAY to find a real match", pad = "Press A on PLAY to find a real match" },
	Invite = {
		title = "PLAY WITH FRIENDS!",
		keys = "Tap INVITE to bring a friend into your party",
		pad = "Press A on INVITE to bring a friend into your party",
	},
	InviteParty = { title = "INVITE A FRIEND", keys = "Friends in your party queue together, and team up in 2v2" },
	Nice = { title = "NICE!", keys = "" },
} :: { [string]: Hint }

FirstMatchConfig.Hints = {
	Goal = { title = "BEAT THE ROOKIE BOT!", keys = "Take turns shooting. Last tank standing wins" },
	Rematch = { title = "WIN A NEW WEAPON!", keys = "Beat the Rookie Bot one more time" },
	Drive = { title = "DRIVE", keys = "Hold A or D to move", touch = "Hold the arrows to move", pad = "Push the left stick to move" },
	Aim = {
		title = "AIM",
		keys = "Drag anywhere. The dots show your shot, pull farther for more power",
		pad = "Right stick: left and right turns the barrel, up and down sets the power",
	},
	Weapon = {
		title = "PICK A WEAPON",
		keys = "Choose one below, or press Q / E",
		touch = "Tap one below",
		pad = "Press LB / RB to switch, or Y to see them all",
	},
	Fire = { title = "FIRE!", keys = "Press FIRE or Space", touch = "Tap FIRE", pad = "Press A to fire" },
	Nice = { title = "NICE!", keys = "" },
	BotTurn = { title = "ROOKIE BOT'S TURN", keys = "Watch where its shot lands. Wind bends every shot!" },
	YourTurn = { title = "YOUR TURN!", keys = "Aim, pick a weapon and fire. Beat the bot!" },
} :: { [string]: Hint }

return FirstMatchConfig
