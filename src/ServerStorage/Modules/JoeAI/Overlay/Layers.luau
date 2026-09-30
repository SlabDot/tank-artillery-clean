--!strict
--!optimize 2

-- // Roblox Services

local Players = game:GetService("Players")

-- // Imports

local ActivitySpot = require(script.Parent.Parent.Events.ActivitySpot)
local Config = require(script.Parent.Parent.Config)
local EventLog = require(script.Parent.EventLog)

-- // Types

type Layer = {
	name: string,
	color: Color3,
	order: number,
	draw: (controller: any, frame: any) -> (),
}

-- // Constants

local WHITE = Color3.fromRGB(235, 235, 235)
local DIM = Color3.fromRGB(150, 150, 160)
local YELLOW = Color3.fromRGB(255, 210, 60)
local CYAN = Color3.fromRGB(80, 200, 255)
local RED = Color3.fromRGB(255, 80, 80)
local GREEN = Color3.fromRGB(90, 230, 120)
local ORANGE = Color3.fromRGB(255, 150, 60)
local PURPLE = Color3.fromRGB(190, 120, 255)

-- // Local Methods

local function round(value: number, places: number?): string
	return string.format("%." .. tostring(places or 1) .. "f", value)
end

local function nameOf(player: Player?): string
	return if player then player.Name else "-"
end

local function flatSpeed(part: BasePart): number
	local velocity = part.AssemblyLinearVelocity
	return Vector3.new(velocity.X, 0, velocity.Z).Magnitude
end

local function describeValue(key: string, value: any): string?
	if type(value) == "number" then
		if key == "userId" or key == "targetUserId" then
			return nameOf(Players:GetPlayerByUserId(value))
		end
		return if value == math.floor(value) then tostring(value) else round(value)
	end
	if type(value) == "string" or type(value) == "boolean" then
		return tostring(value)
	end
	return nil
end

local function describeEvent(name: string, data: {[string]: any}?): string
	if not data then
		return name
	end
	if name == "stateTransition" then
		return string.format("%s -> %s (%s)", tostring(data.from), tostring(data.to), tostring(data.reason))
	end
	local keys: {string} = {}
	for key in data do
		if type(key) == "string" then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	local parts = {name}
	for _, key in keys do
		local text = describeValue(key, data[key])
		if text then
			table.insert(parts, key .. "=" .. text)
		end
		if #parts > 4 then
			break
		end
	end
	return table.concat(parts, " ")
end

local function sightColor(confidence: number, locked: boolean): Color3
	if locked or confidence >= 1 then
		return RED
	elseif confidence >= Config.VisionInvestigationThreshold then
		return ORANGE
	elseif confidence > 0 then
		return YELLOW
	end
	return GREEN
end

-- // Layers

local layers: {Layer} = {
	{
		name = "State",
		color = WHITE,
		order = 10,
		draw = function(controller: any, frame: any)
			local since = os.clock() - (controller.stateSince or os.clock())
			frame:Text(string.format(
				"%s  %ss  <- %s",
				controller.state,
				round(since),
				tostring(controller.stateReason or "-")
			))
			frame:Text(string.format(
				"%s | speed %s / %s",
				controller.difficulty,
				round(flatSpeed(controller.rootPart)),
				round(controller.humanoid.WalkSpeed)
			), DIM)
			frame:Text(string.format(
				"hunting %d of %d players",
				#controller.registry:GetPlayers(),
				#Players:GetPlayers()
			), DIM)
			if controller.state == "dormant" then
				frame:Text("asleep until a round starts", DIM)
			end

			local choice = controller.currentActivity
			if choice then
				frame:Text(string.format("heading to %s (%s)", choice.key, tostring(choice.phase)), DIM)
				frame:Line("joe", choice.position, WHITE)
				frame:Point(choice.position, WHITE, "destination")
			end
		end,
	},
	{
		name = "Vision",
		color = YELLOW,
		order = 20,
		draw = function(controller: any, frame: any)
			local profile = controller.profile
			local perception = controller.perception
			local halfAngle = math.deg(math.acos(math.clamp(profile.VisionDotThreshold, -1, 1)))
			frame:Cone("joe", profile.VisionRange, halfAngle)
			frame:Ring("joe", Config.VisionImmediateRange, YELLOW, "instant")
			frame:Text(string.format(
				"range %d | fov %d | instant %d | confirm %ss",
				math.floor(profile.VisionRange + 0.5),
				math.floor(halfAngle * 2 + 0.5),
				math.floor(Config.VisionImmediateRange + 0.5),
				round(profile.SightConfirmationDuration, 2)
			))

			local eyes = controller.rootPart.Position
			local look = controller.rootPart.CFrame.LookVector
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if not root or not root:IsA("BasePart") then
					continue
				end
				if not controller.registry:IsEligible(player) then
					frame:Tag(player, "ignored", DIM)
					continue
				end

				local offset = root.Position - eyes
				local distance = offset.Magnitude
				local inCone = distance < 0.1 or look:Dot(offset.Unit) >= profile.VisionDotThreshold
				local record = perception:GetSightRecord(player)
				local confidence = record and record.confidence or 0
				local fraction = record and record.lastFraction or 0
				local locked = perception:GetTargetPlayer() == player
				local flags = {}
				if locked then
					table.insert(flags, "LOCKED")
				elseif record and record.confirmed then
					table.insert(flags, "SEEN")
				elseif record and record.cueIssued then
					table.insert(flags, "GLIMPSED")
				end
				local color = sightColor(confidence, locked)
				frame:Tag(player, string.format(
					"%s st | %s | rays %d%%\nsight %d%% %s",
					round(distance),
					if distance > profile.VisionRange then "out of range" elseif inCone then "in cone" else "behind",
					math.floor(fraction * 100 + 0.5),
					math.floor(confidence * 100 + 0.5),
					table.concat(flags, " ")
				), color, confidence)
				if fraction > 0 and distance <= profile.VisionRange then
					frame:Line("joe", root.Position, color)
				end
			end
		end,
	},
	{
		name = "Hearing",
		color = CYAN,
		order = 30,
		draw = function(controller: any, frame: any)
			local range = controller.profile.HearingRange
			frame:Ring("joe", range, CYAN, "throw")
			frame:Ring("joe", range * Config.DoorNoiseStrength, CYAN, "door")
			frame:Text(string.format("hears %d studs x loudness", math.floor(range + 0.5)))

			local perception = controller.perception
			local noise = perception.noiseCue
			if noise and noise.expiresAt > os.clock() then
				frame:Text(string.format(
					"noise from %s  loud %s  %ss left",
					nameOf(noise.player),
					round(noise.strength, 2),
					round(math.max(noise.expiresAt - os.clock(), 0))
				))
				frame:Point(noise.position, CYAN, "noise")
				frame:Line("joe", noise.position, CYAN)
			end
			local glimpse = perception.visualCue
			if glimpse then
				frame:Text("glimpsed " .. nameOf(glimpse.player))
				frame:Point(glimpse.position, YELLOW, "glimpse")
			end
		end,
	},
	{
		name = "Chase",
		color = RED,
		order = 40,
		draw = function(controller: any, frame: any)
			local perception = controller.perception
			local blackboard = controller.context.blackboard
			frame:Ring("joe", Config.CatchRange, RED, "catch")

			local target = perception:GetTargetPlayer()
			if target then
				local visible = perception.visibleTarget ~= nil
				frame:Text(string.format(
					"target %s  %s",
					target.Name,
					if visible then "visible" else "out of sight"
				))
				local character = target.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if root and root:IsA("BasePart") then
					frame:Line("joe", root.Position, RED)
				end
			end
			local lastSeen = perception:GetLastSeenPosition()
			if lastSeen then
				frame:Point(lastSeen, RED, "last seen " .. round(os.clock() - perception:GetLastSeenAt()) .. "s")
			end
			if blackboard.chaseGoal then
				frame:Point(blackboard.chaseGoal, ORANGE, if blackboard.occluded then "predicted" else "goal")
			end
			if blackboard.trailPosition then
				frame:Point(blackboard.trailPosition, ORANGE, "trail")
			end
			if blackboard.searchPoints then
				frame:Path(blackboard.searchPoints, ORANGE, blackboard.searchIndex)
				frame:Text(string.format(
					"searching %d/%d",
					blackboard.searchIndex or 0,
					#blackboard.searchPoints
				))
			end

			for player, ignoredUntil in controller.registry.ignoredUntil do
				local left = ignoredUntil - os.clock()
				if left > 0 then
					frame:Text(string.format("ignoring %s %ss (unreachable)", player.Name, round(left)), DIM)
				end
			end
			local lost = controller.lastLostPlayer
			local grace = Config.ChaseReacquireGraceDuration - (os.clock() - controller.lastLostAt)
			if lost and grace > 0 then
				frame:Text(string.format("re-sight %s skips shock %ss", lost.Name, round(grace)), DIM)
			end
		end,
	},
	{
		name = "Path",
		color = GREEN,
		order = 50,
		draw = function(controller: any, frame: any)
			local waypoints, index = controller.navigation:GetDebugRoute()
			local state = controller.rootPart:GetAttribute("NavigationState")
			if not waypoints then
				frame:Text("no route  " .. tostring(state or ""), DIM)
				return
			end
			local points: {Vector3} = {}
			for _, waypoint in waypoints do
				table.insert(points, waypoint.Position)
			end
			frame:Path(points, GREEN, index)
			frame:Text(string.format("waypoint %d/%d  %s", index or 0, #points, tostring(state or "")))
		end,
	},
	{
		name = "Doors",
		color = ORANGE,
		order = 60,
		draw = function(controller: any, frame: any)
			frame:Ring("joe", Config.DoorInteractionRange, ORANGE, "doors")
			local held = 0
			for door, data in controller.doorController.doors do
				if data.inside and data.hitbox.Parent then
					held += 1
					frame:Point(data.hitbox.Position, ORANGE, door.Name)
				end
			end
			frame:Text(string.format("holding %d door(s) open", held))
		end,
	},
	{
		name = "Activities",
		color = PURPLE,
		order = 70,
		draw = function(controller: any, frame: any)
			local current = controller.currentActivity
			if current then
				frame:Text(string.format(
					"%s %s via %s",
					tostring(current.state),
					tostring(current.phase),
					if current.spot then current.spot.Name else tostring(current.destinationSource)
				))
			end
			local spots = ActivitySpot.GetSpots()
			local usedAt = controller.activityPlanner.spotUsedAt
			local origin = controller.rootPart.Position
			for _, spot in spots do
				local label = tostring(spot:GetAttribute("Activity") or "Idle")
				local cooldown = usedAt[spot] and Config.ActivitySpotCooldown - (os.clock() - usedAt[spot]) or 0
				local inReach = (spot.Position - origin).Magnitude <= Config.ActivitySpotMaxDistance
				if cooldown > 0 then
					label ..= string.format(" %ss", round(cooldown, 0))
				end
				frame:Point(spot.Position, if cooldown > 0 or not inReach then DIM else PURPLE, label)
			end
			frame:Text(string.format(
				"%d spot(s) | %d%% per pick | reach %d",
				#spots,
				math.floor(Config.ActivitySpotChance * 100 + 0.5),
				math.floor(Config.ActivitySpotMaxDistance + 0.5)
			), DIM)
		end,
	},
	{
		name = "Events",
		color = DIM,
		order = 80,
		draw = function(_controller: any, frame: any)
			local now = os.clock()
			for _, event in EventLog.Get() do
				frame:Text(string.format("-%ss %s", round(now - event.at), describeEvent(event.name, event.data)))
			end
		end,
	},
}

return layers
