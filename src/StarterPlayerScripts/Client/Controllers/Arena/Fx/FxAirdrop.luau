--!strict
local Workspace = game:GetService("Workspace")

local AirdropConfig = require("@game/ReplicatedStorage/Shared/Config/Match/AirdropConfig")
local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")
local Airdrop = require("@game/ReplicatedStorage/Shared/Util/Match/Airdrop")
local ArenaScale = require("./ArenaScale")
local FxArena = require("./FxArena")
local FxCamera = require("./FxCamera")
local FxKitArt = require("./FxKitArt")
local FxSound = require("./FxSound")
local SceneryParts = require("./SceneryParts")

local PLANE_MODEL = "WarthogRun"
local PLANE_SOUND = "WarthogRun"
local FLYBY_LEAD = 0.5
-- The parachute opens over this long once the crate has dropped free of the jet.
local CHUTE_OPEN = 0.25
-- The canopy is three bulging panels side by side, white-red-white, so it reads as a parachute rather than a blob; it
-- was a plain white sphere smaller than the crate, lost against the sky.
local CANOPY = Vector3.new(28, 10, 16)
local CANOPY_LIFT = 13
local CANOPY_COLORS = { Color3.fromRGB(245, 245, 238), Color3.fromRGB(230, 70, 60) }
local PANELS = 3
local PANEL_OVERLAP = 1.3
local LINE_WIDTH = 0.25
local SWAY = math.rad(9)
local SWAY_SPEED = 2.2
-- On landing the crate tips over this far and rocks back upright while it settles; the chute slides off sideways.
local TIP = math.rad(14)
local COLLAPSE_SECONDS = 0.7
local COLLAPSE_DRIFT = 10
local DUST = Color3.fromRGB(200, 180, 140)
local DUST_PUFFS = 6
-- The camera holds on the drop this many times as wide as the fall is high, and at least FRAME_MIN wide.
local FRAME_TALL = 3.2
local FRAME_MIN = 200
-- The incoming warning: beeps this far apart.
local WARN_BEEPS = 3
local WARN_GAP = 0.35

-- One crate's arrival: in the jet until `releaseAt`, falling until `landAt`, settling until `settledAt` (seconds after
-- `droppedAt`, server time). Heights are full-size world Y.
export type Arrival = {
	droppedAt: number,
	releaseAt: number,
	openAt: number,
	landAt: number,
	settledAt: number,
	fromY: number,
	openY: number,
	canopy: BasePart,
	panels: { BasePart },
	lines: { BasePart },
	released: boolean,
	opened: boolean,
	landed: boolean,
	tipSide: number,
}

local FxAirdrop = {}

local function flyJet(x: number, cruise: number, elapsed: number, releaseAt: number)
	local dir = if FxArena.rng:NextNumber() < 0.5 then 1 else -1
	local approach = AirdropConfig.Approach
	local total = 2 * approach / AirdropConfig.PlaneSpeed
	local remaining = total - elapsed
	if remaining <= 0 then
		return
	end
	local plane = FxKitArt.Prop(PLANE_MODEL, AirdropConfig.PlaneStuds, nil, remaining)
	if not plane then
		return
	end
	local facing = CFrame.Angles(0, if dir < 0 then math.pi else 0, 0)
	FxKitArt.Fly(plane, remaining, function(t: number): CFrame
		local along = (elapsed + t * remaining) * AirdropConfig.PlaneSpeed - approach
		return CFrame.new(FxArena.World(x + dir * along, cruise, -2)) * facing
	end)
	task.delay(FxArena.Real(math.max(0, releaseAt - elapsed - FLYBY_LEAD)), function()
		FxSound.Cue(PLANE_SOUND, "Flyby", FxArena.World(x, cruise, 0))
	end)
end

local function warn(at: Vector3)
	for beep = 0, WARN_BEEPS - 1 do
		task.delay(beep * WARN_GAP, function()
			FxSound.Play("Mine_Beep", at, { PlaybackSpeed = 1.15 })
		end)
	end
end

-- Starts the arrival of a crate resting at arena (x, restY), dropped at server time `droppedAt`: a warning, the jet
-- flying over, the crate dropping out of it under a parachute; with `frame` (a drop between rounds, when nothing else
-- needs it) the camera holds on it. Nil when it was dropped too long ago to show.
function FxAirdrop.Start(x: number, restY: number, droppedAt: number, folder: Instance, frame: boolean): Arrival?
	local elapsed = Workspace:GetServerTimeNow() - droppedAt
	if elapsed > AirdropConfig.ShowArrivalSeconds then
		return nil
	end
	local timeline = Airdrop.Timeline(FxArena.heights, restY)
	local cruise, releaseAt, landAt = timeline.cruise, timeline.releaseAt, timeline.landAt
	if elapsed >= timeline.settledAt then
		return nil
	end
	if elapsed < 0.5 then
		warn(FxArena.World(x, restY, 0))
	end
	flyJet(x, cruise, elapsed, releaseAt)
	local remaining = landAt - elapsed
	if frame and remaining > 0 then
		local width = math.max(FRAME_MIN, (cruise - restY) * FRAME_TALL)
		FxCamera.Frame(FxArena.World(x, (cruise + restY) / 2, 0), width, remaining + 0.3)
	end
	local hidden = { transparency = 1 }
	local panels: { BasePart } = {}
	for index = 1, PANELS do
		local color = CANOPY_COLORS[if index % 2 == 0 then 2 else 1]
		panels[index] = SceneryParts.Blob("Parachute", CANOPY, color, CFrame.new(), folder, hidden)
	end
	local canopy = panels[math.ceil(PANELS / 2)]
	local lines: { BasePart } = {}
	for index = 1, 3 do
		lines[index] = SceneryParts.Part("ParachuteLine", Vector3.one, CANOPY_COLORS[2], CFrame.new(), folder, hidden)
	end
	local base = FxArena.origin.Y
	return {
		droppedAt = droppedAt,
		releaseAt = releaseAt,
		openAt = timeline.openAt,
		landAt = landAt,
		settledAt = timeline.settledAt,
		fromY = base + cruise,
		openY = base + timeline.openY,
		canopy = canopy,
		panels = panels,
		lines = lines,
		released = elapsed >= releaseAt,
		opened = elapsed >= timeline.openAt,
		landed = elapsed >= landAt,
		tipSide = if FxArena.rng:NextNumber() < 0.5 then -1 else 1,
	}
end

local function span(part: BasePart, from: Vector3, to: Vector3)
	part.Size = ArenaScale.Vector(Vector3.new(LINE_WIDTH, LINE_WIDTH, math.max((to - from).Magnitude, 0.1)))
	part.CFrame = ArenaScale.OutFrame(CFrame.lookAt((from + to) / 2, to))
end

-- Folds the parachute away, sliding it off to one side.
function FxAirdrop.Finish(arrival: Arrival)
	local canopy = arrival.canopy
	if not canopy.Parent or canopy:GetAttribute("Folding") then
		return
	end
	canopy:SetAttribute("Folding", true)
	for _, panel in arrival.panels do
		local size = ArenaScale.Unvector(panel.Size)
		local frame = ArenaScale.InFrame(panel.CFrame)
		local slid = frame
			* CFrame.new(arrival.tipSide * COLLAPSE_DRIFT, -CANOPY_LIFT, 0)
			* CFrame.Angles(0, 0, -arrival.tipSide * math.rad(70))
		local folded = { Size = size * Vector3.new(0.6, 0.2, 0.6), CFrame = slid, Transparency = 1 }
		FxArena.Tween(panel, COLLAPSE_SECONDS, folded, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end
	for _, line in arrival.lines do
		FxArena.Tween(line, COLLAPSE_SECONDS * 0.5, { Transparency = 1 })
	end
	task.delay(FxArena.Real(COLLAPSE_SECONDS), function()
		for _, panel in arrival.panels do
			panel:Destroy()
		end
		for _, line in arrival.lines do
			line:Destroy()
		end
	end)
end

local function land(arrival: Arrival, rest: Vector3, top: number)
	arrival.landed = true
	local ground = rest - Vector3.new(0, top, 0)
	FxSound.Play("Dirt_Mound", ground, { PlaybackSpeed = 0.8 })
	FxSound.Play("Tank_Hit", ground, { VolumeScale = 0.4, PlaybackSpeed = 0.7 })
	FxKitArt.Puff(ground, DUST_PUFFS, DUST, 0.7)
	FxCamera.Shake(0.15)
	FxAirdrop.Finish(arrival)
end

local function hideChute(arrival: Arrival)
	for _, panel in arrival.panels do
		panel.Transparency = 1
	end
	for _, line in arrival.lines do
		line.Transparency = 1
	end
end

-- Where the crate is now (full size), its roll, whether it shows yet, and whether the arrival is still playing; poses
-- the parachute over it.
function FxAirdrop.Pose(arrival: Arrival, rest: Vector3, top: number): (Vector3, number, boolean, boolean)
	local elapsed = Workspace:GetServerTimeNow() - arrival.droppedAt
	if elapsed < arrival.releaseAt then
		return rest, 0, false, true
	end
	if elapsed >= arrival.landAt then
		if not arrival.landed then
			land(arrival, rest, top)
		end
		local settle = math.clamp((elapsed - arrival.landAt) / (arrival.settledAt - arrival.landAt), 0, 1)
		local roll = arrival.tipSide * TIP * math.sin(settle * math.pi) * (1 - settle)
		return rest, roll, true, elapsed < arrival.settledAt
	end
	if not arrival.released then
		arrival.released = true
		FxSound.Play("Pop_Small", Vector3.new(rest.X, arrival.fromY, rest.Z))
	end
	if elapsed < arrival.openAt then
		local fall = elapsed - arrival.releaseAt
		hideChute(arrival)
		return Vector3.new(rest.X, arrival.fromY - 0.5 * ArenaConfig.Gravity * fall * fall, rest.Z), 0, true, true
	end
	if not arrival.opened then
		arrival.opened = true
		FxSound.Play("Shell_Whoosh", Vector3.new(rest.X, arrival.openY, rest.Z), { PlaybackSpeed = 0.7 })
	end
	local open = math.clamp((elapsed - arrival.openAt) / CHUTE_OPEN, 0, 1)
	local t = (elapsed - arrival.openAt) / math.max(arrival.landAt - arrival.openAt, 1e-3)
	local at = Vector3.new(rest.X, arrival.openY + (rest.Y - arrival.openY) * t, rest.Z)
	local roll = math.sin(elapsed * SWAY_SPEED) * SWAY * open
	local hang = CFrame.new(at) * CFrame.Angles(0, 0, roll)
	local canopyAt = hang * CFrame.new(0, top + CANOPY_LIFT * open, 0)
	local spread = 0.3 + 0.7 * open
	local panelWidth = CANOPY.X / PANELS
	for index, panel in arrival.panels do
		local slot = index - (PANELS + 1) / 2
		local width = panelWidth * PANEL_OVERLAP * spread
		panel.Size = ArenaScale.Vector(Vector3.new(width, CANOPY.Y * (0.4 + 0.6 * open), CANOPY.Z * spread))
		panel.CFrame = ArenaScale.OutFrame(canopyAt * CFrame.new(slot * panelWidth * spread, 0, 0))
		panel.Transparency = 0
	end
	for index, line in arrival.lines do
		local side = index - 2
		local from = (canopyAt * CFrame.new(side * CANOPY.X * 0.42 * spread, -CANOPY.Y * 0.25, 0)).Position
		span(line, from, (hang * CFrame.new(0, top, 0)).Position)
		line.Transparency = 0
	end
	return at, roll, true, true
end

return FxAirdrop
