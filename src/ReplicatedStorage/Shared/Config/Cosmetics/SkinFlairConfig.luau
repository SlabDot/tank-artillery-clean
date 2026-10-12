--!strict
-- The paid skins' extras (SkinConfig `extra`): parts of the skin's model that move or glow, found by name, and the
-- burst a shot throws from its barrel. Looks only; nothing here changes a shot.

-- Sway and Flap swing about `axis` through the hinge, Wobble rocks a part on two axes about its centre, and Jaw opens
-- by `degrees` when the tank fires. `hinge` is a side of the part's box (1 = its +axis face, -1 = its -axis face).
export type Move = {
	part: string,
	motion: "Sway" | "Flap" | "Wobble" | "Jaw",
	axis: "X" | "Y" | "Z",
	hinge: Vector3?,
	degrees: number,
	speed: number?,
}

-- Chase lights matching parts one after another, Pulse breathes them together, Flicker makes them flicker like
-- embers and Cycle runs them through `colors`. Meshes keep their painted colours, so only Cycle and Flicker need
-- plain parts; the others fade the parts' transparency.
export type Glow = {
	pattern: string,
	effect: "Chase" | "Pulse" | "Flicker" | "Cycle",
	speed: number,
	low: number,
	colors: { Color3 }?,
}

export type MuzzleKind = "CannonSmoke" | "Confetti" | "SquareSmoke" | "Embers"

export type Flair = { moves: { Move }?, glows: { Glow }?, muzzle: MuzzleKind? }

local rgb = Color3.fromRGB

local SkinFlairConfig = {}

SkinFlairConfig.Skins = ({
	Pirate = {
		moves = {
			{ part = "Bodyacc2", motion = "Sway", axis = "Y", hinge = Vector3.new(1, 0, 0), degrees = 16, speed = 2.6 },
		},
		muzzle = "CannonSmoke",
	},
	Balloon = {
		moves = {
			{ part = "Base", motion = "Wobble", axis = "Z", degrees = 2.5, speed = 2.7 },
			{ part = "Head", motion = "Wobble", axis = "Z", degrees = 4, speed = 3.4 },
			{ part = "Cannon", motion = "Wobble", axis = "Z", degrees = 2, speed = 4.1 },
			{ part = "LeftWheel", motion = "Wobble", axis = "X", degrees = 2, speed = 3.0 },
			{ part = "RightWheel", motion = "Wobble", axis = "X", degrees = 2, speed = 3.2 },
		},
		muzzle = "Confetti",
	},
	Pixel = {
		glows = {
			{ pattern = "^Accent", effect = "Chase", speed = 6, low = 0.85 },
		},
		muzzle = "SquareSmoke",
	},
	Arcade = {
		glows = {
			{ pattern = "^%a+Wheel%d+$", effect = "Chase", speed = 10, low = 0.7 },
			{ pattern = "Neon$", effect = "Pulse", speed = 2.4, low = 0.35 },
			{
				pattern = "^Screen",
				effect = "Cycle",
				speed = 1.5,
				low = 0,
				colors = { rgb(255, 60, 200), rgb(60, 230, 255), rgb(255, 230, 70), rgb(120, 255, 120) },
			},
		},
	},
	Dragon = {
		moves = {
			{ part = "MouthLower", motion = "Jaw", axis = "Z", hinge = Vector3.new(-1, 1, 0), degrees = -32 },
			{ part = "MouthUpper", motion = "Jaw", axis = "Z", hinge = Vector3.new(-1, -1, 0), degrees = 14 },
			{ part = "LeftWing", motion = "Flap", axis = "X", hinge = Vector3.new(0, -1, 1), degrees = -9, speed = 1.7 },
			{ part = "RightWing", motion = "Flap", axis = "X", hinge = Vector3.new(0, -1, -1), degrees = 9, speed = 1.7 },
			{ part = "Tail", motion = "Sway", axis = "Z", hinge = Vector3.new(1, 0, 0), degrees = 7, speed = 1.3 },
		},
		glows = {
			{ pattern = "^Ember", effect = "Flicker", speed = 7, low = 0, colors = { rgb(255, 210, 80), rgb(255, 90, 30) } },
		},
		muzzle = "Embers",
	},
} :: any) :: { [string]: Flair }

-- The jaw snaps open this fast after a shot, stays open, then closes.
SkinFlairConfig.JawOpenSeconds = 0.08
SkinFlairConfig.JawHoldSeconds = 0.25
SkinFlairConfig.JawCloseSeconds = 0.4
-- A head weapon's wind-up (Dragon Sneeze) opens the jaws to this share of their swing, then the sneeze snaps them to
-- SneezeOpen times it.
SkinFlairConfig.InhaleOpen = 0.35
SkinFlairConfig.SneezeOpen = 1.3

SkinFlairConfig.Muzzle = {
	CannonSmoke = { puffs = 14, size = 1.6, color = rgb(205, 200, 192) },
	Confetti = {
		pieces = 22,
		speed = { 14, 30 },
		life = { 0.9, 1.6 },
		gravity = 26,
		colors = { rgb(255, 80, 120), rgb(255, 210, 60), rgb(80, 200, 255), rgb(130, 240, 110), rgb(200, 120, 255) },
	},
	SquareSmoke = { cubes = 12, size = { 0.5, 1.1 }, rise = 6, life = { 0.7, 1.3 }, color = rgb(150, 160, 190) },
	Embers = { sparks = 14, speed = { 10, 26 }, life = { 0.4, 0.9 }, gravity = 18, colors = { rgb(255, 200, 70), rgb(255, 110, 30) } },
}

return SkinFlairConfig
