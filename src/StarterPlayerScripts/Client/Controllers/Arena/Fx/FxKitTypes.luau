--!strict
local FxArena = require("./FxArena")

-- Types only, so weapon kits can use them without requiring FxWeaponKits, which loads the kits.
-- One projectile as the server planned it.
export type ShellInfo = {
	userId: number,
	weaponId: string,
	kind: string,
	-- Which sibling this is (scoop flavour, wheel colour, wave number); nil when the plan gave none.
	variant: number?,
	samples: { { number } },
	flight: number,
	style: FxArena.Style,
	-- Start and end are the same point: something waiting in place (a pod, goo, a mine).
	resting: boolean,
	-- The shooter's upgrade level of this weapon, when the shot carried one.
	level: number?,
}

export type Look = {
	-- Name of a Model in ReplicatedStorage.Assets.WeaponModels; defaults to "<weaponId>_<kind>", then "<weaponId>".
	model: string?,
	-- Builds the body in code instead; called once per projectile, the result is destroyed when it lands. FxShells
	-- scales it to the projectile's size and then to the drawn arena (ArenaScale), whatever size it was built at.
	build: (() -> Model)?,
	-- No body and no glow: the projectile is only drawn by the kit's Ride (or not at all).
	hidden: boolean?,
	tint: Color3?,
	-- Multiplies the default size of this projectile kind.
	scale: number?,
	trail: boolean?,
	trailColor: Color3?,
	-- False drops the default smoke and spark emitters.
	emitters: boolean?,
	-- Studs toward the camera the projectile flies, e.g. in front of the tanks it passes through.
	depth: number?,
	-- Radians per second the body tumbles when it is not nose-first; 0 holds it upright.
	spin: number?,
}

-- Lives as long as one projectile. Step runs every frame it moves; Finish when it ends. Positions are full size;
-- `body` is drawn (ArenaScale), so it is placed through ArenaScale.OutFrame.
export type Rider = {
	Step: ((elapsed: number, position: Vector3, body: Model?) -> ())?,
	Finish: ((position: Vector3) -> ())?,
}

export type BlastData = { [string]: any }

export type Kit = {
	Look: ((info: ShellInfo) -> Look?)?,
	Ride: ((info: ShellInfo) -> Rider?)?,
	-- Extra drawing for one of this weapon's blasts (a BlastResolved payload).
	Blast: ((data: BlastData, style: FxArena.Style) -> ())?,
	-- True skips the ordinary fireball, authored impact and scorch for this blast; the kit's Blast draws it alone.
	Quiet: ((data: BlastData) -> boolean)?,
}

return {}
