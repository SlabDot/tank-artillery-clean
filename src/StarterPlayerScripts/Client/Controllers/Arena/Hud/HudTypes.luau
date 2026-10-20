--!strict
export type TankRow = {
	userId: number,
	name: string,
	color: Color3,
	team: number,
	health: number,
	maxHealth: number,
	armor: number?,
	maxArmor: number?,
	alive: boolean,
	left: boolean?,
}

export type View = {
	banner: string,
	myTurn: boolean,
	turnFraction: number,
	wind: number,
	participant: boolean,
	-- Watching a match this player is not in (WatchService).
	watching: boolean,
	alive: boolean,
	-- Their tank may drive: their turn, or the pre-game when everyone positions.
	canMove: boolean,
	canFire: boolean,
	health: number,
	maxHealth: number,
	armor: number?,
	maxArmor: number?,
	fuel: number,
	maxFuel: number,
	angle: number,
	power: number,
	weaponId: string,
	ammo: { [string]: number },
	rows: { TankRow },
	meUserId: number,
}

export type Handlers = {
	hold: (key: string, value: number) -> (),
	fire: () -> (),
	weapon: (id: string) -> (),
	leave: () -> (),
}

export type Meter = { mask: UIGradient, value: TextLabel, chip: UIGradient? }

export type Slot = {
	root: ImageLabel,
	size: UDim2,
	portrait: ImageLabel,
	portraitImage: string,
	headshot: ImageLabel,
	-- The skull over the portrait once the player is destroyed (authored, hidden).
	skull: GuiObject?,
	name: TextLabel,
	health: Meter,
	armor: Meter,
	pop: UIScale,
	userId: number?,
	painted: string,
	lastTotal: number,
	dead: boolean,
}

export type Pip = { on: GuiObject, off: GuiObject }

export type Tile = {
	root: ImageLabel,
	name: TextLabel,
	count: TextLabel,
	-- The tile's top damage at the player's level of the weapon.
	damage: TextLabel?,
	pop: NumberValue,
	pips: { Pip },
}

return {}
