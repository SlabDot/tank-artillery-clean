--!strict
--!optimize 2

-- // Imports

local Types = require(script.Parent.Types)

-- // Types

type NoiseCue = Types.NoiseCue

-- // Main

local Awareness = {}
local noiseEvent = Instance.new("BindableEvent")

-- // Public Methods

function Awareness.ReportNoise(player: Player, position: Vector3, strength: number, global: boolean?)
	if strength ~= strength or strength <= 0 or strength == math.huge
		or not (position.Magnitude < math.huge) then
		return
	end

	local cue: NoiseCue = {
		player = player,
		position = position,
		strength = math.clamp(strength, 0, 1),
		timestamp = os.clock(),
		global = global,
	}
	noiseEvent:Fire(cue)
end

function Awareness.TrackImpact(player: Player, part: BasePart, strength: number)
	local finished = false
	local touchedConnection: RBXScriptConnection? = nil
	local destroyingConnection: RBXScriptConnection? = nil

	local function finish()
		if finished then
			return
		end
		finished = true
		if touchedConnection then
			touchedConnection:Disconnect()
			touchedConnection = nil
		end
		if destroyingConnection then
			destroyingConnection:Disconnect()
			destroyingConnection = nil
		end
	end

	touchedConnection = part.Touched:Connect(function(hit)
		if finished or not part.Parent or not hit.CanCollide then
			return
		end

		local character = player.Character
		if character and hit:IsDescendantOf(character) then
			return
		end

		Awareness.ReportNoise(player, part.Position, strength)
		finish()
	end)
	destroyingConnection = part.Destroying:Connect(finish)
	task.delay(5, finish)
end

function Awareness.Connect(callback: (NoiseCue) -> ()): RBXScriptConnection
	return noiseEvent.Event:Connect(callback)
end

return Awareness
