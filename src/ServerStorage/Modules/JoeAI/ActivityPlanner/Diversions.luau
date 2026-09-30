--!strict
--!optimize 2

local Workspace = game:GetService("Workspace")

local ActivitySpot = require(script.Parent.Parent.Events.ActivitySpot)
local Common = require(script.Parent.Common)
local Config = require(script.Parent.Parent.Config)
local Diagnostics = require(script.Parent.Parent.Diagnostics)
local Types = require(script.Parent.Parent.Types)

type ActivityChoice = Types.ActivityChoice
type StrategicIntent = Types.StrategicIntent

local getPathResult = Common.GetPathResult

local Diversions = {}

local function tryEventPoint(
	self: any,
	intent: StrategicIntent,
	point: Instance,
	label: string,
	key: string,
	state: string
): (ActivityChoice?, boolean)
	assert(point:IsA("BasePart"), `Joe {label} event point missing`)
	local waypoints, _, result = getPathResult(self, point.Position)
	if result == "cancelled" then
		return nil, true
	end
	if waypoints and self.strategy:ValidateFixedRoute(point.Position, waypoints) then
		return {
			key = key,
			state = state,
			position = point.Position,
			groupId = intent.groupId,
			duration = 0,
			phase = "ambient",
			appliesPressure = false,
			destinationSource = "eventPoint",
			preparedWaypoints = waypoints,
		}, false
	end
	return nil, false
end

function Diversions.SelectEvent(self: any, intent: StrategicIntent?): ActivityChoice?
	if not intent then
		return nil
	end
	local now = os.clock()
	local events = Workspace.PathfindingPoints.Event
	if intent.environment == "indoor"
		and intent.floor == "ground"
		and now - (self.lastUsed["event:TV"] or -math.huge) >= 45
		and self.random:NextNumber() < 0.2
	then
		local choice, cancelled = tryEventPoint(self, intent, events.TV, "TV", "event:TV", "tvEvent")
		if cancelled or choice then
			return choice
		end
	end

	if Config.CarEventEnabled
		and intent.environment == "outdoor"
		and self.strategy:IsOnlyEligibleOutdoorGroup(intent.groupId)
		and now - (self.lastUsed["event:CAR"] or -math.huge) >= 120
		and self.random:NextNumber() < 0.1
	then
		local choice = tryEventPoint(self, intent, events.CAR, "car", "event:CAR", "carEvent")
		return choice
	end
	return nil
end

function Diversions.SelectSpot(self: any, intent: StrategicIntent?): ActivityChoice?
	if self.random:NextNumber() >= Config.ActivitySpotChance then
		return nil
	end
	local now = os.clock()
	local candidates: {{spot: BasePart, weight: number}} = {}
	local totalWeight = 0
	for _, spot in ActivitySpot.GetSpots() do
		local usedAt = self.spotUsedAt[spot]
		if usedAt and now - usedAt < Config.ActivitySpotCooldown then
			continue
		end
		local weight = ActivitySpot.Weight(spot)
		if weight <= 0 or (spot.Position - self.rootPart.Position).Magnitude > Config.ActivitySpotMaxDistance then
			continue
		end
		totalWeight += weight
		table.insert(candidates, {spot = spot, weight = weight})
	end

	for _ = 1, math.min(3, #candidates) do
		local roll = self.random:NextNumber() * totalWeight
		local index = #candidates
		for candidateIndex, candidate in candidates do
			roll -= candidate.weight
			if roll <= 0 then
				index = candidateIndex
				break
			end
		end
		local candidate = table.remove(candidates, index) :: {spot: BasePart, weight: number}
		totalWeight -= candidate.weight
		local spot = candidate.spot
		self.spotUsedAt[spot] = now

		local position = ActivitySpot.ApproachPosition(spot)
		local waypoints, _, result = getPathResult(self, position)
		if result == "cancelled" then
			return nil
		end
		if waypoints and self.strategy:ValidateFixedRoute(position, waypoints) then
			Diagnostics.Record("activitySelected", {
				groupId = intent and intent.groupId or 0,
				phase = "ambient",
				position = position,
				destinationSource = "eventPoint",
				state = "activity",
			})
			return {
				key = "spot:" .. spot:GetFullName(),
				state = "activity",
				position = position,
				groupId = intent and intent.groupId or 0,
				duration = 0,
				phase = "ambient",
				appliesPressure = false,
				cancelOnGroupChange = false,
				destinationSource = "eventPoint",
				preparedWaypoints = waypoints,
				spot = spot,
			}
		end
	end
	return nil
end

return Diversions
