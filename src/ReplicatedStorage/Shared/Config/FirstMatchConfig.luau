--!strict

export type Hint = { title: string, keys: string?, touch: string? }

local FirstMatchConfig = {}

-- A player with no matches played is sent from the lobby straight into a counted 1v1 against the rookie bot.
FirstMatchConfig.Enabled = true
-- Still in the lobby this long after being sent (the teleport failed): the starter rolls play there instead.
FirstMatchConfig.TeleportGiveUpSeconds = 25
-- The starter rolls open this long after the round goes Active, once the Versus splash has swept away.
FirstMatchConfig.RollsDelaySeconds = 1.5
-- The first turn never waits longer than this for the starter rolls to be claimed.
FirstMatchConfig.ClaimWaitSeconds = 45

-- An easier opponent than the Training Bot: slower, wider misses, and only the default weapon.
FirstMatchConfig.Bot = {
	Name = "Rookie Bot",
	Level = 1,
	ThinkSeconds = 3,
	AngleJitter = 10,
	PowerJitter = 15,
	SpecialChance = 0,
}

-- Client hint timings. The first hint waits out the map title (about 3.6 s).
FirstMatchConfig.HintStartDelay = 3.6
FirstMatchConfig.GoalSeconds = 3.5
FirstMatchConfig.WeaponSkipSeconds = 7
FirstMatchConfig.WindSeconds = 4
-- The tank has to drive at least this far (studs) for the drive hint to count as done.
FirstMatchConfig.DriveDistance = 2
-- Degrees or power points the aim has to move for the aim hint to count as done.
FirstMatchConfig.AimChange = 3

FirstMatchConfig.Hints = {
	Goal = { title = "BEAT THE ROOKIE BOT!", keys = "Take turns shooting. Last tank standing wins" },
	Drive = { title = "DRIVE", keys = "Hold A or D to move", touch = "Hold the arrows to move" },
	Aim = { title = "AIM", keys = "Drag to aim. The dots show your shot, pull farther for more power" },
	Weapon = { title = "PICK A WEAPON", keys = "Choose one below, or press Q / E", touch = "Tap one below" },
	Fire = { title = "FIRE!", keys = "Press FIRE or Space", touch = "Tap FIRE" },
	Wind = { title = "WATCH THE WIND", keys = "Wind bends every shot. Aim into it!" },
} :: { [string]: Hint }

return FirstMatchConfig
