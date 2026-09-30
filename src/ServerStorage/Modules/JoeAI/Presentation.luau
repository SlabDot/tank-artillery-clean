--!strict
--!optimize 2

-- // Roblox Services

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- // Imports

local Config = require(script.Parent.Config)
local JoeAssets = require(ReplicatedStorage.SharedModules.JoeAssets)
local Replication = require(script.Parent.Replication)

-- // Types

type Presentation = {
	joeModel: Model,
	humanoid: Humanoid,
	rootPart: BasePart,
	tracks: {[string]: AnimationTrack},
	sounds: {[string]: Sound},
	footsteps: {[string]: Sound},
	tvSounds: {[string]: Sound},
	emotionHeads: {[string]: Model},
	currentTrack: AnimationTrack?,
	currentEmotion: string,
	carAnimationLocked: boolean,
	moving: boolean,
	moveStateTimer: number,
	animationAccumulator: number,
	footstepAccumulator: number,
	footstepToggle: {[string]: boolean},
	whistleAccumulator: number,
	nextWhistleTime: number,
	Play: (self: Presentation, name: string, fadeTime: number?) -> AnimationTrack,
	StopCurrent: (self: Presentation, fadeTime: number?) -> (),
	GetTrack: (self: Presentation, name: string) -> AnimationTrack,
	GetSound: (self: Presentation, name: string) -> Sound,
	GetTVSound: (self: Presentation, name: string) -> Sound,
	SetEmotion: (self: Presentation, name: string) -> (),
	SetCarAnimationLocked: (self: Presentation, locked: boolean) -> (),
	Update: (self: Presentation, deltaTime: number, state: string) -> (),
	Destroy: (self: Presentation) -> (),
}

-- // Main

local Presentation = {}
Presentation.__index = Presentation

-- // Local Methods

local function getAnimation(folder: Folder, name: string): Animation
	local animation = folder:FindFirstChild(name)
	assert(animation and animation:IsA("Animation"), "Missing Joe animation: " .. name)
	return animation
end

local function getSound(parent: Instance, name: string): Sound
	local sound = parent:FindFirstChild(name)
	assert(sound and sound:IsA("Sound"), "Missing Joe sound: " .. name)
	return sound
end

-- // Public Methods

function Presentation.new(joeModel: Model): Presentation
	local humanoid = joeModel:FindFirstChildOfClass("Humanoid")
	local rootPart = joeModel:FindFirstChild("HumanoidRootPart")
	local visualModel = joeModel:FindFirstChild("JOE")
	local heads = joeModel:FindFirstChild("HEADS")
	local animations = JoeAssets.Animations()
	assert(humanoid, "Joe Humanoid missing")
	assert(rootPart and rootPart:IsA("BasePart"), "Joe HumanoidRootPart missing")
	assert(visualModel and visualModel:IsA("Model"), "Joe visual model missing")
	assert(heads and heads:IsA("Folder"), "Joe HEADS folder missing")
	assert(animations and animations:IsA("Folder"), "Joe animation folder missing")

	local preloadAssets: {Instance} = {}
	for _, asset in animations:GetChildren() do
		if asset:IsA("Animation") then
			table.insert(preloadAssets, asset)
		end
	end
	pcall(function()
		ContentProvider:PreloadAsync(preloadAssets)
	end)

	local animationController = visualModel:FindFirstChildOfClass("AnimationController")
	local animator = animationController and animationController:FindFirstChildOfClass("Animator")
	assert(animator, "Joe Animator missing")

	local tracks = {
		Idle = animator:LoadAnimation(getAnimation(animations, "Idle")),
		Run = animator:LoadAnimation(getAnimation(animations, "Run")),
		Walk = animator:LoadAnimation(getAnimation(animations, "Walk")),
		Shocked = animator:LoadAnimation(getAnimation(animations, "Shocked")),
		Jumpscare = animator:LoadAnimation(getAnimation(animations, "Jumpscare")),
		SofaSitStart = animator:LoadAnimation(getAnimation(animations, "sofa_sit_start")),
		SofaSitIdle = animator:LoadAnimation(getAnimation(animations, "sofa_sit_idle")),
		SofaLaugh1 = animator:LoadAnimation(getAnimation(animations, "sofa_laugh1")),
		SofaLaugh2 = animator:LoadAnimation(getAnimation(animations, "sofa_laugh2")),
		SofaAngry = animator:LoadAnimation(getAnimation(animations, "sofa_angry")),
		CarEnter = animator:LoadAnimation(getAnimation(animations, "car_enter")),
		CarExit = animator:LoadAnimation(getAnimation(animations, "car_exit")),
		CarIdle = animator:LoadAnimation(getAnimation(animations, "car_idle")),
	}

	tracks.Idle.Looped = true
	tracks.Run.Looped = true
	tracks.Walk.Looped = true
	tracks.SofaSitIdle.Looped = true
	tracks.Idle.Priority = Enum.AnimationPriority.Movement
	tracks.Run.Priority = Enum.AnimationPriority.Movement
	tracks.Walk.Priority = Enum.AnimationPriority.Movement
	tracks.Shocked.Priority = Enum.AnimationPriority.Action
	tracks.Jumpscare.Priority = Enum.AnimationPriority.Action
	tracks.CarEnter.Priority = Enum.AnimationPriority.Action
	tracks.CarExit.Priority = Enum.AnimationPriority.Action
	tracks.CarIdle.Priority = Enum.AnimationPriority.Action

	local defaultSounds = rootPart:FindFirstChild("DEFAULT_SOUNDS")
	local footstepSounds = rootPart:FindFirstChild("FOOTSTEPS")
	local televisionSounds = rootPart:FindFirstChild("TV_SOUNDS")
	assert(defaultSounds, "Joe DEFAULT_SOUNDS missing")
	assert(footstepSounds, "Joe FOOTSTEPS missing")
	assert(televisionSounds, "Joe TV_SOUNDS missing")

	local normalHead = heads:FindFirstChild("NORMAL")
	local angryHead = heads:FindFirstChild("ANGRY")
	local tiredHead = heads:FindFirstChild("TIRED")
	local shockedHead = heads:FindFirstChild("SHOCKED")
	assert(normalHead and normalHead:IsA("Model"), "Joe normal head missing")
	assert(angryHead and angryHead:IsA("Model"), "Joe angry head missing")
	assert(tiredHead and tiredHead:IsA("Model"), "Joe tired head missing")
	assert(shockedHead and shockedHead:IsA("Model"), "Joe shocked head missing")

	local self = setmetatable({
		joeModel = joeModel,
		humanoid = humanoid,
		rootPart = rootPart,
		tracks = tracks :: {[string]: AnimationTrack},
		sounds = {
			thinking = getSound(defaultSounds, "hmm"),
			gasp = getSound(defaultSounds, "gasp"),
			whistle = getSound(defaultSounds, "whistle1"),
			angry = getSound(defaultSounds, "angry"),
			laugh = getSound(defaultSounds, "laugh1"),
		} :: {[string]: Sound},
		footsteps = {
			carpet1 = getSound(footstepSounds, "carpet1"),
			carpet2 = getSound(footstepSounds, "carpet2"),
			gravel1 = getSound(footstepSounds, "garvel1"),
			gravel2 = getSound(footstepSounds, "garvel2"),
			plastic1 = getSound(footstepSounds, "plastic1"),
			plastic2 = getSound(footstepSounds, "plastic2"),
			wood1 = getSound(footstepSounds, "wood1"),
			wood2 = getSound(footstepSounds, "wood2"),
			grass1 = getSound(footstepSounds, "grass1"),
			grass2 = getSound(footstepSounds, "grass2"),
		} :: {[string]: Sound},
		tvSounds = {
			laugh1 = getSound(televisionSounds, "laugh1"),
			laugh2 = getSound(televisionSounds, "laugh2"),
			angry = getSound(televisionSounds, "angry"),
		} :: {[string]: Sound},
		emotionHeads = {
			normal = normalHead,
			angry = angryHead,
			tired = tiredHead,
			shocked = shockedHead,
		} :: {[string]: Model},
		currentTrack = nil,
		currentEmotion = "",
		carAnimationLocked = false,
		moving = false,
		moveStateTimer = 0,
		animationAccumulator = 0,
		footstepAccumulator = 0,
		footstepToggle = {
			carpet = false,
			gravel = false,
			plastic = false,
			wood = false,
			grass = false,
		} :: {[string]: boolean},
		whistleAccumulator = 0,
		nextWhistleTime = os.clock() + math.random(Config.WhistleMinimumDelay, Config.WhistleMaximumDelay),
	}, Presentation) :: any

	for _, sound in self.sounds do
		sound.Volume = 0
	end
	for _, sound in self.footsteps do
		sound.Volume = 0
	end
	for _, sound in self.tvSounds do
		sound.Volume = 0
	end

	self:SetEmotion("normal")
	return self
end

function Presentation.Play(self: Presentation, name: string, fadeTime: number?): AnimationTrack
	local track = self:GetTrack(name)
	if self.currentTrack == track then
		if not track.IsPlaying then
			track:Play(fadeTime or 0.15)
		end
		return track
	end

	if self.currentTrack then
		self.currentTrack:Stop(fadeTime or 0.15)
	end
	track:Play(fadeTime or 0.15)
	self.currentTrack = track
	return track
end

function Presentation.StopCurrent(self: Presentation, fadeTime: number?)
	if self.currentTrack then
		self.currentTrack:Stop(fadeTime or 0.15)
		self.currentTrack = nil
	end
end

function Presentation.GetTrack(self: Presentation, name: string): AnimationTrack
	local track = self.tracks[name]
	assert(track, "Unknown Joe animation track: " .. name)
	return track
end

function Presentation.GetSound(self: Presentation, name: string): Sound
	local sound = self.sounds[name]
	assert(sound, "Unknown Joe sound: " .. name)
	return sound
end

function Presentation.GetTVSound(self: Presentation, name: string): Sound
	local sound = self.tvSounds[name]
	assert(sound, "Unknown Joe TV sound: " .. name)
	return sound
end

function Presentation.SetEmotion(self: Presentation, name: string)
	if self.currentEmotion == name then
		return
	end

	assert(self.emotionHeads[name], "Unknown Joe emotion: " .. name)
	self.currentEmotion = name
	Replication.SetEmotion(name)
end

function Presentation.SetCarAnimationLocked(self: Presentation, locked: boolean)
	self.carAnimationLocked = locked
end

function Presentation.Update(self: Presentation, deltaTime: number, state: string)
	local blocksMovementPresentation = state == "shocked"
		or state == "jumpscare"
		or state == "idle"
		or state == "tvEvent"
		or state == "activity"
		or self.carAnimationLocked

	if not blocksMovementPresentation then
		self.animationAccumulator += deltaTime
		if self.animationAccumulator >= Config.AnimationCheckInterval then
			self.animationAccumulator = 0
			local velocity = self.rootPart.AssemblyLinearVelocity
			local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

			if self.moving then
				if speed < 0.8 then
					self.moveStateTimer += Config.AnimationCheckInterval
					if self.moveStateTimer >= 0.15 then
						self.moving = false
						self.moveStateTimer = 0
					end
				else
					self.moveStateTimer = 0
				end
			elseif speed > 1.5 then
				self.moveStateTimer += Config.AnimationCheckInterval
				if self.moveStateTimer >= 0.15 then
					self.moving = true
					self.moveStateTimer = 0
				end
			else
				self.moveStateTimer = 0
			end

			self:Play(self.moving and (self.humanoid.WalkSpeed > Config.RoamWalkSpeed and "Run" or "Walk") or "Idle")
		end
	end

	if blocksMovementPresentation or self.humanoid.WalkSpeed <= 0 then
		self.footstepAccumulator = 0
	else
		self.footstepAccumulator += deltaTime
		local interval = self.humanoid.WalkSpeed > Config.RoamWalkSpeed
			and Config.FootstepBaseInterval * 0.7
			or Config.FootstepBaseInterval

		if self.footstepAccumulator >= interval then
			self.footstepAccumulator = 0
			local result = Workspace:Raycast(self.rootPart.Position, Vector3.new(0, -6, 0), nil)
			local material = result and result.Instance:GetAttribute("footsteps_material")
			if typeof(material) == "string" and self.footstepToggle[material] ~= nil then
				local useSecond = self.footstepToggle[material]
				self.footstepToggle[material] = not useSecond
				local sound = self.footsteps[material .. (useSecond and "2" or "1")]
				if sound then
					sound.PlaybackSpeed = math.random(80, 120) / 100
					sound:Play()
				end
			end
		end
	end

	self.whistleAccumulator += deltaTime
	if self.whistleAccumulator >= Config.WhistleCheckInterval then
		self.whistleAccumulator = 0
		local whistle = self.sounds.whistle
		if state ~= "roaming" then
			if whistle.IsPlaying then
				whistle:Stop()
			end
		elseif os.clock() >= self.nextWhistleTime then
			whistle:Play()
			Replication.Cue("whistle")
			self.nextWhistleTime = os.clock() + math.random(Config.WhistleMinimumDelay, Config.WhistleMaximumDelay)
		end
	end
end

function Presentation.Destroy(self: Presentation)
	self.currentTrack = nil
	for _, track in self.tracks do
		track:Stop(0)
		track:Destroy()
	end
	table.clear(self.tracks)
	for _, group in {self.sounds, self.footsteps, self.tvSounds} do
		for _, sound in group do
			sound:Stop()
		end
	end
end

return Presentation
