--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local ClassesConfig = require(ReplicatedStorage.Shared.Config.ClassesConfig)
local GameEvents = require(ReplicatedStorage.Shared.GameEvents)
local Log = require(ReplicatedStorage.Shared.Util.Log)

local CatchService = {}

local log = Log.new("CatchService")
local catches: { [Player]: number } = {}
local graceUntil: { [Player]: number } = {}
local healthCap: { [Player]: number } = {}
local capConnections: { [Player]: RBXScriptConnection } = {}

local function releaseCap(player: Player)
	local connection = capConnections[player]
	if connection then
		connection:Disconnect()
		capConnections[player] = nil
	end
	healthCap[player] = nil
end

local function clear(player: Player)
	catches[player] = nil
	graceUntil[player] = nil
	releaseCap(player)
end

-- Roblox's default character health script heals a player back to full about a minute after the
-- last damage, which would hand back every catch. The cap holds the wound for the whole round.
local function capHealth(player: Player, humanoid: Humanoid, value: number)
	releaseCap(player)
	healthCap[player] = value
	humanoid.Health = value
	capConnections[player] = humanoid.HealthChanged:Connect(function(current)
		local cap = healthCap[player]
		if cap and current > cap and humanoid.Parent then
			humanoid.Health = cap
		end
	end)
end

function CatchService:CatchesUsed(player: Player): number
	return catches[player] or 0
end

function CatchService:CatchesAllowed(): number
	return #Loader.RoundService:GetDifficulty().healthAfterCatch
end

function CatchService:IsInGrace(player: Player): boolean
	local expiry = graceUntil[player]
	return expiry ~= nil and os.clock() < expiry
end

-- Returns true when this catch ends the player's round, which is what tells Joe's jumpscare
-- whether to finish them. A survivable catch wounds them and puts them back at their entrance.
function CatchService:RegisterCatch(player: Player): boolean
	local tier = Loader.RoundService:GetDifficulty()
	local used = (catches[player] or 0) + 1
	catches[player] = used

	local survivable = #tier.healthAfterCatch + math.floor(Loader.ClassService:Perk(player, "DownsBeforeCaughtAdd"))
	local fraction = if used <= survivable
		then tier.healthAfterCatch[used] or tier.healthAfterCatch[#tier.healthAfterCatch] or ClassesConfig.ExtraCatchHealthFraction
		else nil
	if not fraction then
		graceUntil[player] = nil
		releaseCap(player)
		GameEvents.PlayerCaught:Fire(player, Loader.RoundService:SecondsRemaining())
		return true
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid:IsA("Humanoid") then
		capHealth(player, humanoid, math.max(humanoid.MaxHealth * fraction, 1))
	end

	graceUntil[player] = os.clock() + tier.graceSeconds
	-- Listeners unwind hiding spots and craft holds by moving the player, so they run first and
	-- the entrance teleport is the last word on where the player ends up.
	GameEvents.PlayerGrabbed:Fire(player, used, survivable)
	Loader.RoundService:SendToEntrance(player)

	log:Info("%s survived catch %d/%d on %s", player.Name, used, survivable, tier.name)
	return false
end

function CatchService:Init() end

function CatchService:Start()
	local function reset()
		for player in table.clone(capConnections) do
			releaseCap(player)
		end
		table.clear(catches)
		table.clear(graceUntil)
	end

	GameEvents.RoundStarted:Connect(reset)
	GameEvents.RoundEnded:Connect(reset)

	local function bindPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			releaseCap(player)
		end)
	end

	for _, player in Players:GetPlayers() do
		bindPlayer(player)
	end
	Players.PlayerAdded:Connect(bindPlayer)
	Players.PlayerRemoving:Connect(clear)
end

return CatchService
