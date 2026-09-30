--!strict
-- Named constants shared by config and code. Config rows reference these instead of bare
-- strings, so a typo is a nil index at require time rather than a silent no-match at runtime.
--
-- Adding a value: add the field, add it to the matching `export type` union, and every
-- `Enums.Assert` call that guards it starts accepting the new value automatically.

export type Rarity = "Common" | "Uncommon" | "Rare" | "Secret"
export type MaterialKind = "Base" | "Special"
export type ItemUse =
	"UnlockDoor"
	| "DisableTrap"
	| "Distract"
	| "Stun"
	| "Reach"
	| "Reveal"
	| "Heal"
	| "Objective"
	| "Eat"
export type NoiseKind = "Footstep" | "Sprint" | "Door" | "Drop" | "Throw" | "Break" | "Craft" | "Scripted"
export type ItemTarget = "Self" | "Door" | "Prop" | "Joe" | "Player" | "None"

local Enums = {}

Enums.Rarity = table.freeze({
	Common = "Common" :: Rarity,
	Uncommon = "Uncommon" :: Rarity,
	Rare = "Rare" :: Rarity,
	Secret = "Secret" :: Rarity,
})

-- Base materials spawn by weight anywhere their rarity allows. Special materials are the
-- one-per-house authored pickups: they only ever appear at a node flagged for them, and a
-- recipe that needs one is the house's own progression gate.
Enums.MaterialKind = table.freeze({
	Base = "Base" :: MaterialKind,
	Special = "Special" :: MaterialKind,
})

Enums.ItemUse = table.freeze({
	UnlockDoor = "UnlockDoor" :: ItemUse,
	DisableTrap = "DisableTrap" :: ItemUse,
	Distract = "Distract" :: ItemUse,
	Stun = "Stun" :: ItemUse,
	Reach = "Reach" :: ItemUse,
	Reveal = "Reveal" :: ItemUse,
	Heal = "Heal" :: ItemUse,
	Objective = "Objective" :: ItemUse,
	Eat = "Eat" :: ItemUse,
})

Enums.NoiseKind = table.freeze({
	Footstep = "Footstep" :: NoiseKind,
	Sprint = "Sprint" :: NoiseKind,
	Door = "Door" :: NoiseKind,
	Drop = "Drop" :: NoiseKind,
	Throw = "Throw" :: NoiseKind,
	Break = "Break" :: NoiseKind,
	Craft = "Craft" :: NoiseKind,
	Scripted = "Scripted" :: NoiseKind,
})

-- What an item's use needs pointed at it before the server will run the effect.
Enums.ItemTarget = table.freeze({
	Self = "Self" :: ItemTarget,
	Door = "Door" :: ItemTarget,
	Prop = "Prop" :: ItemTarget,
	Joe = "Joe" :: ItemTarget,
	Player = "Player" :: ItemTarget,
	None = "None" :: ItemTarget,
})

function Enums.Has(set: { [string]: any }, value: any): boolean
	return type(value) == "string" and set[value] ~= nil
end

function Enums.Values(set: { [string]: any }): { string }
	local values = {}
	for _, value in set do
		table.insert(values, tostring(value))
	end
	table.sort(values)
	return values
end

-- Config validation helper: returns the problem string, or nil when the value is a member.
function Enums.Problem(set: { [string]: any }, value: any, label: string): string?
	if Enums.Has(set, value) then
		return nil
	end
	return `{label} is '{tostring(value)}', expected one of {table.concat(Enums.Values(set), ", ")}`
end

return Enums
