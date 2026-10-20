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
-- The starter rolls collect themselves this long after TAP TO COLLECT shows.
FirstMatchConfig.RollsCollectSeconds = 4
-- The lobby guide's Supply Drop step not reported this long after it starts: the server fills the drop itself.
FirstMatchConfig.DropStepSeconds = 30
-- The first match's result screen closes into the lobby after this, counted from the last shot (a real match waits
-- RoundConfig Ending + EndingChoice for a rematch vote the first match never has). It must hold the victory scene.
FirstMatchConfig.ResultsSeconds = 25

-- An opponent the new player always beats: it aims MissDistance studs short of them (the server also never lets its
-- blasts hurt them), and has little health and no armour, so a few hits finish it.
FirstMatchConfig.Bot = {
	Level = 1,
	ThinkSeconds = 3,
	AngleJitter = 2,
	PowerJitter = 3,
	SpecialChance = 0,
	MissDistance = 45,
	Health = 60,
	Armor = 0,
}

-- The first match's drawn ground (studs from the left edge; the arena is 600 wide). The player spawns at about 199
-- in a dip behind a steep hill, so the DRIVE step sends them up it to the flag at DriveSpot (the top, about 56 fuel
-- of 90 away) with a clear shot down at the bot across the valley (spawns at about 401).
FirstMatchConfig.Ground = {
	{ x = 0, height = 46 },
	{ x = 60, height = 46 },
	{ x = 186, height = 40 },
	{ x = 210, height = 40 },
	{ x = 228, height = 92 },
	{ x = 252, height = 92 },
	{ x = 290, height = 50 },
	{ x = 328, height = 30 },
	{ x = 360, height = 34 },
	{ x = 386, height = 44 },
	{ x = 416, height = 44 },
	{ x = 460, height = 56 },
	{ x = 540, height = 70 },
	{ x = 600, height = 70 },
} :: { { x: number, height: number } }
FirstMatchConfig.DriveSpot = 239
-- Within this many studs of the flag counts as there; the tank is stopped on it for the aiming lesson.
FirstMatchConfig.DriveSpotReach = 4

-- The player's turns in their first match last this long, so reading the hints never runs their clock out.
FirstMatchConfig.TurnSeconds = 150
-- The first match has no draft to read, so its pre-game is only a beat before the first turn.
FirstMatchConfig.PreGameSeconds = 2
-- The player's first shot flies in still air. Their second is the wind lesson, in a wind of this strength (either
-- way), and after it the wind drifts as usual at this share of its normal strength.
FirstMatchConfig.LessonWind = 5
FirstMatchConfig.WindScale = 0.5

-- Client hint timings. The first hint follows the first turn's start after this beat (the first match shows no map
-- title, so the lesson is not kept waiting behind it).
FirstMatchConfig.HintStartDelay = 0.8
FirstMatchConfig.GoalSeconds = 2.5
-- How long PERFECT! shows after a step is done, before the next hint.
FirstMatchConfig.NiceSeconds = 0.6
-- How long HIT! or SO CLOSE! shows once a shot has played out.
FirstMatchConfig.ResultSeconds = 1.6
-- When no aim can hit the bot this turn (a hill in the way), moving the aim this many degrees or power points
-- finishes the aim hint instead.
FirstMatchConfig.AimChange = 3

-- The lobby guide, step by step: claim the level-up crate on the level road, equip its skin, open the victory
-- crate, upgrade the weapon it held, open the medal bag, spend it on a crate, then PLAY. There is no second tutorial
-- match: the player stays in the lobby collecting their rewards, then goes to play on their own. FirstMatchService
-- moves a player along it.
FirstMatchConfig.LobbyFlow = {
	"Crate",
	"Tanks",
	"WeaponCrate",
	"Weapons",
	"Complete",
	"BuyCrate",
	"StarterPack",
	"Play",
	"Invite",
	"Daily",
}
-- StarterPack opens the Starter Pack as a popup (only while it can be bought). Invite and Daily are no numbered
-- steps: they wait until the player is back from the match they queued for from READY? (and this many matches played
-- in all, the tutorial match included); Daily, the Daily Challenges, is the last.
FirstMatchConfig.InviteAfterMatches = 2
-- The crates the guide opens, and what they hold (CrateConfig.Items). The first win pays the victory crate, whose
-- weapon is topped up to its first upgrade so the guide can show upgrading it; TRAINING DONE! then pays the medal bag
-- (the Training Chest), revealed at a fixed tier so it lands as a jackpot.
FirstMatchConfig.LevelCrate = "LevelUpCrate"
FirstMatchConfig.VictoryCrate = "VictoryCrate"
FirstMatchConfig.MedalBag = "MedalBag"
FirstMatchConfig.CrateSkin = "Scrapyard"
FirstMatchConfig.CrateWeapon = "PopcornParty"
-- The crate the guide has them buy with the medal bag (its 1-crate Medal pack).
FirstMatchConfig.BuyCrate = "FreeSkin"
-- How long a Supply Drop hint (VICTORY!) is up before the drop fills and its CLAIM is ringed; a tap moves on at once.
FirstMatchConfig.CrateHintSeconds = 1.6
-- How long TRAINING DONE! is up before the guide moves on to spending; a tap moves on at once.
FirstMatchConfig.CompleteSeconds = 2.4
-- A step done with its panel still open (the garage after EQUIP or UPGRADE, the shop after a buy): once the player has
-- done nothing this long, or spent CloseNudgeMaxSeconds there in all, the guide rings the panel's close button, since
-- many never found it on their own.
FirstMatchConfig.CloseNudgeSeconds = 2
FirstMatchConfig.CloseNudgeMaxSeconds = 12
-- Guide crates that always reveal at this tier (RewardRevealController), whatever their odds say.
FirstMatchConfig.RevealTiers = { MedalBag = "Legendary" } :: { [string]: string }

-- Off: nobody sees the lobby guide. Forced: everyone sees it on
-- every join, whatever they have played, handing out its crates (testing only: it has no effect outside Studio).
FirstMatchConfig.LobbyGuideEnabled = true
FirstMatchConfig.ForceLobbyGuide = false
-- Otherwise it runs for a player back from their first match, only while they have played at most this many matches.
FirstMatchConfig.LobbyGuideMaxMatches = 4
-- The lobby guide waits this long after the lobby is clear (no reveal, no panel) before its first step.
FirstMatchConfig.LobbyGuideDelay = 0.5

FirstMatchConfig.LobbyHints = {
	Crate = { title = "LEVEL UP!", keys = "Click your level", touch = "Tap your level", pad = "Press A on your level" },
	Claim = { title = "CLAIM IT!", keys = "Click CLAIM", touch = "Tap CLAIM", pad = "Press A on CLAIM" },
	Tanks = { title = "NEW SKIN!", keys = "Click TANKS", touch = "Tap TANKS", pad = "Press A on TANKS" },
	Equip = { title = "EQUIP IT!", keys = "Click EQUIP", touch = "Tap EQUIP", pad = "Press A on EQUIP" },
	WeaponCrate = { title = "VICTORY!", keys = "Your win filled a Supply Drop" },
	Weapons = { title = "NEW WEAPON!", keys = "Click WEAPONS", touch = "Tap WEAPONS", pad = "Press A on WEAPONS" },
	Upgrade = { title = "UPGRADE IT!", keys = "Click UPGRADE", touch = "Tap UPGRADE", pad = "Press A on UPGRADE" },
	Complete = {
		title = "TRAINING DONE!",
		keys = "Your rewards are in!",
	},
	Quests = { title = "QUEST REWARDS!", keys = "Click QUESTS", touch = "Tap QUESTS", pad = "Press A on QUESTS" },
	Shop = { title = "SPEND MEDALS", keys = "Click CRATES", touch = "Tap CRATES", pad = "Press A on CRATES" },
	Buy = { title = "GET A SKIN!", keys = "Click 150", touch = "Tap 150", pad = "Press A on 150" },
	Play = { title = "READY?", keys = "Click PLAY", touch = "Tap PLAY", pad = "Press A on PLAY" },
	-- Inside the Play menu, where the right mode is already picked: the second and last tap.
	PlayGo = { title = "LET'S GO!", keys = "Click PLAY", touch = "Tap PLAY", pad = "Press A on PLAY" },
	Invite = {
		title = "PLAY WITH FRIENDS!",
		keys = "Click your party",
		touch = "Tap your party",
		pad = "Press A on your party",
	},
	InviteParty = {
		title = "INVITE A FRIEND",
		keys = "Click INVITE FRIENDS",
		touch = "Tap INVITE FRIENDS",
		pad = "Press A on INVITE FRIENDS",
	},
	Close = {
		title = "ALL DONE HERE!",
		keys = "Click X to carry on",
		touch = "Tap X to carry on",
		pad = "Press B to carry on",
	},
	Daily = { title = "DAILY CHALLENGES!", keys = "Click PLAY", touch = "Tap PLAY", pad = "Press A on PLAY" },
	DailyTab = { title = "DAILY CHALLENGES!", keys = "Click DAILY", touch = "Tap DAILY", pad = "Press A on DAILY" },
	DailyDone = { title = "NEW EVERY DAY!", keys = "Three new challenges, each one pays Medals" },
	Nice = { title = "NICE!", keys = "" },
} :: { [string]: Hint }

FirstMatchConfig.Hints = {
	Goal = { title = "BEAT YOUR RIVAL!", keys = "Last tank standing wins" },
	Move = {
		title = "DRIVE UP THE HILL!",
		keys = "Hold the arrow to the flag",
		pad = "Left stick to the flag",
	},
	KeepGoing = { title = "KEEP GOING!", keys = "All the way to the flag" },
	WrongWay = {
		title = "OTHER WAY!",
		keys = "Hold the other arrow, toward the flag",
		pad = "Push the left stick right",
	},
	Aim = {
		title = "AIM AT THE RING",
		keys = "Drag to the ring",
		pad = "Right stick to the ring",
	},
	AimFree = {
		title = "AIM OVER THE HILL",
		keys = "Drag to aim",
		pad = "Right stick to aim",
	},
	Fire = { title = "FIRE!", keys = "Click FIRE or Space", touch = "Tap FIRE", pad = "Press A" },
	Nice = { title = "PERFECT!", keys = "" },
	Hit = { title = "HIT!", keys = "" },
	Miss = { title = "SO CLOSE!", keys = "The X is where it landed" },
	Wind = { title = "MIND THE WIND!", keys = "The ring allows for it" },
	YourTurn = {
		title = "YOUR TURN",
		keys = "Press Space to fire",
		touch = "Tap FIRE",
		pad = "Press A to fire",
	},
} :: { [string]: Hint }

return FirstMatchConfig
