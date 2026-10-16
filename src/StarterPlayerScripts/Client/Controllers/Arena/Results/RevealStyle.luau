--!strict
-- The reward reveal's tuning: tiers, timings and layout for its crates, cards, wheel and starter rolls. Pure data,
-- kept apart from RewardRevealController so that file stays well under Luau's 200-local limit.

local TIERS = { "Common", "Rare", "Epic", "Legendary" }
-- A reward this likely or less (its share of the roll it came from) reads as that tier.
local TIER_CHANCE = { Rare = 0.3, Epic = 0.12, Legendary = 0.05 }
local UNLOCK_KINDS: { [string]: boolean } = { Skin = true, Weapon = true, Explosion = true, Sticker = true, Fuel = true }
-- The TextStyle each tier's name is written in, by TIERS index.
local TIER_TEXT = { "ComicSilver", "ComicBlue", "ComicPurple", "Fire" }
-- Cards of a tier above Common take its colour, a shade darker so their white text stays readable.
local TIER_FACE_SHADE = 0.2

export type TierStyle = { sparkles: number, confetti: number, flash: number, shake: number, sound: string, banner: string? }
local TIER_STYLE: { [number]: TierStyle } = {
	{ sparkles = 8, confetti = 0, flash = 0.55, shake = 5, sound = "Success" },
	{ sparkles = 14, confetti = 0, flash = 0.4, shake = 7, sound = "Reveal_Chime", banner = "RARE!" },
	{ sparkles = 22, confetti = 40, flash = 0.25, shake = 10, sound = "Reveal_Chime", banner = "EPIC!" },
	{ sparkles = 30, confetti = 90, flash = 0.05, shake = 16, sound = "Reveal_Jackpot", banner = "LEGENDARY!" },
}

local BACKDROP_TRANSPARENCY = 0.05
local FADE_SECONDS = 0.25
local RAYS_BACK_SPEED = 8
local RAYS_FRONT_SPEED = -14
local GLOW_PULSE = 0.04

local DROP_SECONDS = 0.6
local DROP_FROM = 0.75
local TAPS_TO_OPEN = 3
local AUTO_SECONDS = 6
local BOB_HEIGHT = 0.012
local CLIMAX_SECONDS = 0.55
-- The burst hides its cut under the white flash: up, a beat at white, then the cards are already flying as it fades.
local COVER = { InSeconds = 0.08, HoldSeconds = 0.06, OutSeconds = 0.5, Strength = 0.08 }
local TITLE_DROP = 0.12
local CARD_FLOAT = 4
local HOVER_SCALE = 1.08
local HUB_BREATHE = 0.05
local DIMMED_DISC = Color3.fromRGB(125, 125, 140)
-- Tap guards. Collect: the tap that hurried the reveal along must not also collect it. Reopen: taps spammed through
-- a reveal keep landing after it goes, so for this long no crate button under it opens another. Request: a crate asked
-- for but not yet answered blocks another for this long.
local GUARD_SECONDS = { Collect = 0.35, Reopen = 1, Request = 2 }
local WIN_GLOW = 0.4
local WIN_GLOW_PULSE = 0.15
local PRIZE_FLY_SECONDS = 0.6
local PRIZE_SETTLE = 0.45
local PRIZE_BOB = 0.008
local TEXT_FADE_SECONDS = 0.15
local HERO_TITLE = "YOU GOT!"

local CARD_STEP = 0.2
local CARD_FLY_SECONDS = 0.5
local DEAL_SPIN_DEGREES = 360
local DEAL_SOUND = "Reveal_Spin"
local LAND_SOUND = "Card_Flip"
local COUNT_SECONDS = 0.6
local SHINE_SECONDS = 0.7
local BANNER_DELAY = 0.25
local CLAIM_DELAY = 0.45
local MAX_CARDS = 10

local SPIN_SECONDS = 4.2
local SPIN_TURNS = 6
-- Lands somewhere inside the slice rather than dead centre, so every spin looks a little different.
local SPIN_JITTER = 15
local WINDUP_DEGREES = 20
local WINDUP_SECONDS = 0.3
local POINTER_KICK = 28
local WIN_HOLD_SECONDS = 1.1
local BULB_CHASE_SPEED = 6
local BULB_OFF = Color3.fromRGB(90, 70, 40)
local BULB_ON = Color3.fromRGB(255, 240, 190)

-- Pick-a-card timings and layout.
local PICK_CARD = {
	Fan = { -7, 0, 7 },
	Lift = 0.07,
	ShakeSeconds = 0.45,
	DealStep = 0.12,
	Swaps = 2,
	SwapSeconds = 0.42,
	SwapGap = 0.08,
	SwapArc = 0.12,
	SwapGrow = 0.12,
	Z = 12,
	ExitSeconds = 0.3,
	FlipSeconds = 0.13,
	OthersFlipDelay = 0.7,
	OthersFlipStep = 0.2,
	OthersDim = Color3.fromRGB(95, 95, 110),
}

-- Starter rolls: each row is a strip of weapon tiles that slides under the needle and stops on its weapon.
local ROLL = {
	TILES = 40,
	START_INDEX = 3,
	WIN_INDEX = 36,
	TILE_HEIGHT = 0.9,
	TILE_GAP = 0.35,
	-- Stops somewhere on the winning tile rather than dead centre, then eases onto it.
	JITTER = 0.3,
	SECONDS = 3.2,
	STAGGER = 0.45,
	ROW_IN = 0.12,
	ROW_FROM = 0.85,
	LENS = 0.18,
	LAND_BOOST = 0.3,
	BOOST_DECAY = 0.88,
	HOLD_SECONDS = 0.8,
	FADE_SECONDS = 0.3,
	BACKDROP = 0.05,
	SKIP_SECONDS = 0.25,
	SETTLE_SECONDS = 0.3,
	DIM = 0.6,
	-- Five strips tick at once; one shared gap keeps the ratchet from turning into a buzz.
	TICK_GAP = 0.04,
	LOADING_WAIT = 30,
	-- A crate's reel needs at least this many different items to read as a real roll.
	MIN_VARIETY = 6,
}

-- A collected medal card sends this many Medals' worth of coins (about six) into the HUD counter, over this long.
local CLAIM_COIN = { Medals = 90, Seconds = 1.1 }
local CONFETTI_COLORS = {
	Color3.fromRGB(255, 90, 120),
	Color3.fromRGB(255, 200, 40),
	Color3.fromRGB(70, 200, 255),
	Color3.fromRGB(120, 230, 110),
	Color3.fromRGB(190, 110, 255),
}

return {
	TIERS = TIERS,
	TIER_CHANCE = TIER_CHANCE,
	UNLOCK_KINDS = UNLOCK_KINDS,
	TIER_TEXT = TIER_TEXT,
	TIER_FACE_SHADE = TIER_FACE_SHADE,
	TIER_STYLE = TIER_STYLE,
	BACKDROP_TRANSPARENCY = BACKDROP_TRANSPARENCY,
	FADE_SECONDS = FADE_SECONDS,
	RAYS_BACK_SPEED = RAYS_BACK_SPEED,
	RAYS_FRONT_SPEED = RAYS_FRONT_SPEED,
	GLOW_PULSE = GLOW_PULSE,
	DROP_SECONDS = DROP_SECONDS,
	DROP_FROM = DROP_FROM,
	TAPS_TO_OPEN = TAPS_TO_OPEN,
	AUTO_SECONDS = AUTO_SECONDS,
	BOB_HEIGHT = BOB_HEIGHT,
	CLIMAX_SECONDS = CLIMAX_SECONDS,
	COVER = COVER,
	TITLE_DROP = TITLE_DROP,
	CARD_FLOAT = CARD_FLOAT,
	HOVER_SCALE = HOVER_SCALE,
	HUB_BREATHE = HUB_BREATHE,
	DIMMED_DISC = DIMMED_DISC,
	GUARD_SECONDS = GUARD_SECONDS,
	WIN_GLOW = WIN_GLOW,
	WIN_GLOW_PULSE = WIN_GLOW_PULSE,
	PRIZE_FLY_SECONDS = PRIZE_FLY_SECONDS,
	PRIZE_SETTLE = PRIZE_SETTLE,
	PRIZE_BOB = PRIZE_BOB,
	TEXT_FADE_SECONDS = TEXT_FADE_SECONDS,
	HERO_TITLE = HERO_TITLE,
	CARD_STEP = CARD_STEP,
	CARD_FLY_SECONDS = CARD_FLY_SECONDS,
	DEAL_SPIN_DEGREES = DEAL_SPIN_DEGREES,
	DEAL_SOUND = DEAL_SOUND,
	LAND_SOUND = LAND_SOUND,
	COUNT_SECONDS = COUNT_SECONDS,
	SHINE_SECONDS = SHINE_SECONDS,
	BANNER_DELAY = BANNER_DELAY,
	CLAIM_DELAY = CLAIM_DELAY,
	MAX_CARDS = MAX_CARDS,
	SPIN_SECONDS = SPIN_SECONDS,
	SPIN_TURNS = SPIN_TURNS,
	SPIN_JITTER = SPIN_JITTER,
	WINDUP_DEGREES = WINDUP_DEGREES,
	WINDUP_SECONDS = WINDUP_SECONDS,
	POINTER_KICK = POINTER_KICK,
	WIN_HOLD_SECONDS = WIN_HOLD_SECONDS,
	BULB_CHASE_SPEED = BULB_CHASE_SPEED,
	BULB_OFF = BULB_OFF,
	BULB_ON = BULB_ON,
	PICK_CARD = PICK_CARD,
	ROLL = ROLL,
	CLAIM_COIN = CLAIM_COIN,
	CONFETTI_COLORS = CONFETTI_COLORS,
}
