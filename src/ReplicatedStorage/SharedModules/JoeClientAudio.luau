--!strict
local Workspace = game:GetService("Workspace")

local FOOTSTEP_RAY = Vector3.new(0, -8, 0)

local VOICE_SOUNDS: { { string } } = {
	{ "thinking", "DEFAULT_SOUNDS", "hmm" },
	{ "gasp", "DEFAULT_SOUNDS", "gasp" },
	{ "whistle", "DEFAULT_SOUNDS", "whistle1" },
	{ "angry", "DEFAULT_SOUNDS", "angry" },
	{ "laugh", "DEFAULT_SOUNDS", "laugh1" },
	{ "tvLaugh1", "TV_SOUNDS", "laugh1" },
	{ "tvLaugh2", "TV_SOUNDS", "laugh2" },
	{ "tvAngry", "TV_SOUNDS", "angry" },
}

-- The authored gravel clips are misspelled "garvel" in the rig.
local FOOTSTEP_SOUNDS: { { string } } = {
	{ "carpet1", "carpet1" },
	{ "carpet2", "carpet2" },
	{ "gravel1", "garvel1" },
	{ "gravel2", "garvel2" },
	{ "plastic1", "plastic1" },
	{ "plastic2", "plastic2" },
	{ "wood1", "wood1" },
	{ "wood2", "wood2" },
	{ "grass1", "grass1" },
	{ "grass2", "grass2" },
}

local JoeClientAudio = {}

local sounds: { [string]: Sound } = {}
local footsteps: { [string]: Sound } = {}
local footstepToggle: { [string]: boolean } = {
	carpet = false,
	gravel = false,
	plastic = false,
	wood = false,
	grass = false,
}
local footstepElapsed = 0
local lastCueId = -1

local function getSound(parent: Instance, name: string): Sound
	local sound = parent:FindFirstChild(name)
	assert(sound and sound:IsA("Sound"), "Missing Joe sound: " .. name)
	return sound
end

function JoeClientAudio.Load(rootPart: BasePart)
	local folders: { [string]: Instance? } = {
		DEFAULT_SOUNDS = rootPart:FindFirstChild("DEFAULT_SOUNDS"),
		TV_SOUNDS = rootPart:FindFirstChild("TV_SOUNDS"),
	}
	local footstepFolder = rootPart:FindFirstChild("FOOTSTEPS")

	assert(folders.DEFAULT_SOUNDS, "JoeVisual DEFAULT_SOUNDS missing")
	assert(folders.TV_SOUNDS, "JoeVisual TV_SOUNDS missing")
	assert(footstepFolder, "JoeVisual FOOTSTEPS missing")

	local loadedSounds = {}
	for _, row in VOICE_SOUNDS do
		loadedSounds[row[1]] = getSound(folders[row[2]] :: Instance, row[3])
	end
	sounds = loadedSounds

	local loadedFootsteps = {}
	for _, row in FOOTSTEP_SOUNDS do
		loadedFootsteps[row[1]] = getSound(footstepFolder, row[2])
	end
	footsteps = loadedFootsteps
end

function JoeClientAudio.PlayCue(data: { [string]: any })
	local id = data.id
	if type(id) ~= "number" or id <= lastCueId then
		return
	end
	lastCueId = id

	local name = data.name
	if type(name) ~= "string" then
		return
	end
	local sound = sounds[name]
	if not sound then
		return
	end
	local playbackSpeed = data.playbackSpeed
	if type(playbackSpeed) == "number" then
		sound.PlaybackSpeed = playbackSpeed
	end
	local looped = data.looped
	if looped == false then
		sound:Stop()
	elseif looped == true then
		sound.Looped = true
		if not sound.IsPlaying then
			sound:Play()
		end
	else
		sound.Looped = false
		sound:Stop()
		sound.TimePosition = 0
		sound:Play()
	end
end

-- `interval` nil means Joe is not walking, which restarts the stride.
function JoeClientAudio.StepFootsteps(
	deltaTime: number,
	interval: number?,
	origin: BasePart?,
	visual: Instance?,
	serverJoe: Instance?
)
	if not interval then
		footstepElapsed = 0
		return
	end

	footstepElapsed += deltaTime
	if footstepElapsed < interval then
		return
	end
	footstepElapsed %= interval

	if not origin then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { visual :: Instance, serverJoe :: Instance }
	local result = Workspace:Raycast(origin.Position, FOOTSTEP_RAY, params)
	local material = result and result.Instance:GetAttribute("footsteps_material")
	if typeof(material) ~= "string" or footstepToggle[material] == nil then
		return
	end

	local useSecond = footstepToggle[material]
	footstepToggle[material] = not useSecond
	local sound = footsteps[material .. (useSecond and "2" or "1")]
	if sound then
		sound.PlaybackSpeed = math.random(80, 120) / 100
		sound:Play()
	end
end

function JoeClientAudio.Reset()
	footstepElapsed = 0
	lastCueId = -1
	table.clear(sounds)
	table.clear(footsteps)
	for material in footstepToggle do
		footstepToggle[material] = false
	end
end

return JoeClientAudio
