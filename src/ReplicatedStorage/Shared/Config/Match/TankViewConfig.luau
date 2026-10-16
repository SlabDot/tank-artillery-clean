--!strict

-- How other players' tanks are drawn on each client. Display only: the server still decides every move and shot.
local TankViewConfig = {}

-- The aim of whoever's turn it is, as everyone else sees it. Enemies are everyone in a free-for-all, and any watcher
-- not on that side; each sees the barrel turn, plus whatever the flags below allow.
TankViewConfig.Aim = {
	-- Your own guide follows this share of the shell's flight to the ground (wind left out); each upgrade level of
	-- the held weapon past 1 adds GuideSharePerLevel, its aiming perk, up to the whole flight.
	GuideShare = 0.85,
	GuideSharePerLevel = 0.05,
	-- A flight is followed at most this long, so a lob into the sky never runs the guide out of dots.
	GuideMaxSeconds = 8,
	ShowArcToTeammates = true,
	ShowArcToEnemies = true,
	ShowPowerToEnemies = true,
	-- See-through share of a teammate's arc dots, so it reads as theirs and never as your own guide.
	ArcTransparency = 0.45,
	-- A teammate's arc is drawn this size against your own guide's dots.
	ArcDotScale = 0.75,
	ArcDots = 36,
	-- Aim relays (10 a second) are drawn this late, so the barrel glides between them instead of stepping.
	SmoothSeconds = 0.12,
}

-- Other tanks are drawn Delay seconds behind the server's moves, sliding between them; your own tank only OwnDelay,
-- so driving still feels instant. A gap longer than Restart restarts the slide from where the tank stood.
TankViewConfig.Motion = {
	Delay = 0.15,
	OwnDelay = 0.1,
	Restart = 0.3,
	-- How often the server sends a moving tank (ArenaService); a restarted slide covers one such step.
	Step = 0.1,
	-- When a move is late, the tank keeps rolling this long on its last speed rather than stopping and lurching.
	Extrapolate = 0.05,
	-- A drop of more than FallStuds with little sideways movement (ground blown out under it) falls over FallSeconds.
	FallStuds = 1,
	FallSeconds = 0.3,
	-- A jump wider than this is a teleport (a respawn or resync) and is not slid across.
	SnapStuds = 40,
	-- How fast the hull tilts to the ground under its tracks, per second.
	TiltResponse = 14,
}

return TankViewConfig
