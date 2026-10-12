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
FirstMatchConfig.GoalSeconds = 2.5
-- How long PERFECT! shows after a step is done, before the next hint.
FirstMatchConfig.NiceSeconds = 0.6
-- How long HIT! or SO CLOSE! shows once a shot has played out.
FirstMatchConfig.ResultSeconds = 1.6
-- When no aim can hit the bot this turn (a hill in the way), moving the aim this many degrees or power points
-- finishes the aim hint instead.
FirstMatchConfig.AimChange = 3

-- The lobby guide, step by step: open the level-up crate, equip its skin, see the level road, open the victory
-- crate, upgrade the weapon it held, beat the Rookie Bot again with it, open the medal bag, spend it on a crate,
-- then PLAY. FirstMatchService moves a player along it.
FirstMatchConfig.LobbyFlow = {
	"Crate",
	"Tanks",
	"Levels",
	"WeaponCrate",
	"Weapons",
	"Rematch",
	"Complete",
	"BuyCrate",
	"Play",
	"Invite",
}
-- Invite is no numbered step: it waits until the player is back from their first real match (this many matches
-- played in all, the two against the Rookie Bot included).
FirstMatchConfig.InviteAfterMatches = 3
-- The crates the guide opens, and what they hold (CrateConfig.Items). The first win pays the victory crate, whose
-- weapon is topped up to its first upgrade so the guide can show upgrading it, and the rematch teaches firing it;
-- winning the rematch pays the medal bag (the Training Chest), revealed at a fixed tier so it lands as a jackpot.
-- CrateWeapon flies like a shell, so the aim ring can show a shot that hits.
FirstMatchConfig.LevelCrate = "LevelUpCrate"
FirstMatchConfig.VictoryCrate = "VictoryCrate"
FirstMatchConfig.MedalBag = "MedalBag"
FirstMatchConfig.CrateSkin = "Scrapyard"
FirstMatchConfig.CrateWeapon = "PopcornParty"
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
	Crate = {
		title = "LEVEL UP REWARD!",
		keys = "You won a Level Up Crate. Click it open!",
		touch = "You won a Level Up Crate. Tap it open!",
		pad = "You won a Level Up Crate. Press A to open it!",
	},
	Tanks = {
		title = "NEW SKIN!",
		keys = "Click TANKS to see your new skin",
		touch = "Tap TANKS to see your new skin",
		pad = "Press A on TANKS to see your new skin",
	},
	Equip = {
		title = "EQUIP IT!",
		keys = "Click EQUIP to put it on your tank",
		touch = "Tap EQUIP to put it on your tank",
		pad = "Press A on EQUIP to put it on your tank",
	},
	Levels = {
		title = "LEVEL ROAD",
		keys = "Click your level to see what you unlock next",
		touch = "Tap your level to see what you unlock next",
		pad = "Press A on your level to see what you unlock next",
	},
	LevelRoad = {
		title = "WIN TO LEVEL UP!",
		keys = "Every level unlocks a reward. Close it to carry on",
		pad = "Every level unlocks a reward. Press B to carry on",
	},
	Rematch = {
		title = "TRY IT OUT!",
		keys = "Beat the Rookie Bot with Popcorn Party. Click PLAY!",
		touch = "Beat the Rookie Bot with Popcorn Party. Tap PLAY!",
		pad = "Beat the Rookie Bot with Popcorn Party. Press A on PLAY!",
	},
	WeaponCrate = {
		title = "VICTORY!",
		keys = "You won a Victory Crate. Click it open!",
		touch = "You won a Victory Crate. Tap it open!",
		pad = "You won a Victory Crate. Press A to open it!",
	},
	Weapons = {
		title = "NEW WEAPON!",
		keys = "Click WEAPONS to see Popcorn Party",
		touch = "Tap WEAPONS to see Popcorn Party",
		pad = "Press A on WEAPONS to see Popcorn Party",
	},
	Upgrade = {
		title = "UPGRADE IT!",
		keys = "Its weapon XP is full. Click UPGRADE to make it stronger",
		touch = "Its weapon XP is full. Tap UPGRADE to make it stronger",
		pad = "Its weapon XP is full. Press A on UPGRADE to make it stronger",
	},
	Complete = { title = "TRAINING COMPLETE!", keys = "You're ready for real battles. Here's your prize!" },
	Shop = {
		title = "SPEND YOUR MEDALS",
		keys = "Click CRATES to open the shop",
		touch = "Tap CRATES to open the shop",
		pad = "Press A on CRATES to open the shop",
	},
	Buy = {
		title = "BUY A SKIN CRATE!",
		keys = "Click 50 to buy one with your medals",
		touch = "Tap 50 to buy one with your medals",
		pad = "Press A on 50 to buy one with your medals",
	},
	Play = {
		title = "READY TO BATTLE?",
		keys = "Click PLAY to find a real match",
		touch = "Tap PLAY to find a real match",
		pad = "Press A on PLAY to find a real match",
	},
	Invite = {
		title = "PLAY WITH FRIENDS!",
		keys = "Click INVITE to bring a friend into your party",
		touch = "Tap INVITE to bring a friend into your party",
		pad = "Press A on INVITE to bring a friend into your party",
	},
	InviteParty = {
		title = "INVITE A FRIEND",
		keys = "Party friends queue and team up together. Close it to carry on",
		pad = "Party friends queue and team up together. Press B to carry on",
	},
	Nice = { title = "NICE!", keys = "" },
} :: { [string]: Hint }

FirstMatchConfig.Hints = {
	Goal = { title = "BEAT THE ROOKIE BOT!", keys = "Last tank standing wins" },
	Rematch = { title = "NEW WEAPON!", keys = "Popcorn Party fires 5 kernels at once" },
	Pick = { title = "PICK POPCORN PARTY", keys = "Click it, or press Q / E", touch = "Tap it", pad = "Press LB / RB to pick it" },
	Aim = {
		title = "AIM AT THE RING",
		keys = "Click the ring to aim there, or use the arrow keys",
		touch = "Tap the arrows until you read {power} · {angle}°",
		pad = "Right stick until the ring turns green",
	},
	Fire = { title = "FIRE!", keys = "Click FIRE or press Space", touch = "Tap FIRE", pad = "Press A" },
	Nice = { title = "PERFECT!", keys = "" },
	Hit = { title = "HIT!", keys = "" },
	Miss = { title = "SO CLOSE!", keys = "Wind changes every turn" },
	YourTurn = {
		title = "YOUR TURN",
		keys = "Aim at the ring, then press Space",
		touch = "Tap the arrows to {power} · {angle}°, then tap FIRE",
		pad = "Aim at the ring, then press A",
	},
} :: { [string]: Hint }

return FirstMatchConfig
