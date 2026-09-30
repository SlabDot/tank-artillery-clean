--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)

export type TankRow = {
	userId: number,
	name: string,
	color: Color3,
	team: number,
	health: number,
	maxHealth: number,
	alive: boolean,
}

export type View = {
	banner: string,
	myTurn: boolean,
	turnFraction: number,
	wind: number,
	participant: boolean,
	alive: boolean,
	canFire: boolean,
	health: number,
	maxHealth: number,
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

export type ScaleKind = "base" | "top" | "dock"

export type Btn = { button: TextButton, label: TextLabel, stroke: UIStroke, color: Color3, enabled: boolean }

export type ButtonSpec = {
	name: string,
	text: string,
	color: Color3,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	textSize: number?,
	font: Enum.Font?,
}

export type Chip = {
	root: Frame,
	name: TextLabel,
	bar: UiTheme.Bar,
	marker: Frame,
	stroke: UIStroke,
	health: number,
	alive: boolean,
	active: boolean,
	me: boolean,
	painted: boolean,
}

export type ChipKey = { userId: number, team: number, name: string }

export type Dial = { value: TextLabel, bar: UiTheme.Bar }

export type Tile = { btn: Btn, ammo: TextLabel }

return {}
