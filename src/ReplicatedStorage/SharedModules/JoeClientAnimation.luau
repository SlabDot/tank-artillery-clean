--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JoeAssets = require(ReplicatedStorage:WaitForChild("SharedModules"):WaitForChild("JoeAssets"))

local DEFAULT_FADE = 0.15
local JUMPSCARE_SPEED = 0.75
local JUMPSCARE_FALLBACK_DURATION = 2

local ANIMATION_ALIASES: { [string]: string } = table.freeze({
	sofa_sit_start = "SofaSitStart",
	sofa_sit_idle = "SofaSitIdle",
	sofa_laugh1 = "SofaLaugh1",
	sofa_laugh2 = "SofaLaugh2",
	sofa_angry = "SofaAngry",
	car_enter = "CarEnter",
	car_exit = "CarExit",
	car_idle = "CarIdle",
})

local LOOPED_TRACKS = { "Idle", "Walk", "Run", "SofaSitIdle", "CarIdle" }

local CAR_ON_FOOT_PHASES: { [string]: boolean } = table.freeze({
	onFoot = true,
	pursuing = true,
	returning = true,
	stage = true,
})

local STATE_TRACKS: { [string]: string } = table.freeze({
	idle = "Idle",
	roaming = "Walk",
	investigating = "Walk",
	shocked = "Shocked",
	chasing = "Run",
	jumpscare = "Jumpscare",
	tvEvent = "SofaSitIdle",
	carEvent = "CarIdle",
	activity = "Idle",
})

local EMOTION_HEADS: { [string]: string } = table.freeze({
	normal = "NORMAL",
	angry = "ANGRY",
	tired = "TIRED",
	shocked = "SHOCKED",
})

local JoeClientAnimation = {}

JoeClientAnimation.CAR_ON_FOOT_PHASES = CAR_ON_FOOT_PHASES

local tracks: { [string]: AnimationTrack } = {}
local currentTrack: AnimationTrack? = nil
local emotionHeads: { [string]: Model } = {}
local currentEmotion = "normal"

local function play(name: string, fadeTime: number?)
	local track = tracks[name]
	if not track then
		return
	end

	if currentTrack == track then
		if not track.IsPlaying then
			track:Play(fadeTime or DEFAULT_FADE)
		end
		return
	end

	if currentTrack then
		currentTrack:Stop(fadeTime or DEFAULT_FADE)
	end

	track:Play(fadeTime or DEFAULT_FADE)
	currentTrack = track
end

local function playReversed(name: string, fadeTime: number)
	play(name, fadeTime)
	local track = tracks[name]
	if track then
		track.TimePosition = track.Length
		track:AdjustSpeed(-1)
	end
end

JoeClientAnimation.Play = play

-- Returns the HEADS folder so the caller can bind emotions once the rest of the rig checks out.
function JoeClientAnimation.Load(model: Model): Instance
	local joe = model:FindFirstChild("JOE")
	local animations = JoeAssets.Animations()
	local heads = model:FindFirstChild("HEADS")
	local animationController = joe and joe:FindFirstChildOfClass("AnimationController")
	local animator = animationController and animationController:FindFirstChildOfClass("Animator")

	assert(animator, "JoeVisual Animator missing")
	assert(animations, "JoeVisual Animations missing")
	assert(heads, "JoeVisual HEADS missing")

	for _, animation in animations:GetChildren() do
		if animation:IsA("Animation") then
			local trackName = ANIMATION_ALIASES[animation.Name] or animation.Name
			local ok, track = pcall(animator.LoadAnimation, animator, animation)
			if ok then
				tracks[trackName] = track
			else
				warn("Joe animation unavailable: " .. animation.Name)
			end
		end
	end

	for _, name in LOOPED_TRACKS do
		if tracks[name] then
			tracks[name].Looped = true
		end
	end

	return heads
end

function JoeClientAnimation.SetEmotion(name: string)
	if currentEmotion == name then
		return
	end
	currentEmotion = name
	for emotionName, head in emotionHeads do
		local visible = emotionName == name
		for _, instance in head:GetDescendants() do
			if instance:IsA("BasePart") then
				instance.Transparency = visible and 0 or 1
				instance.LocalTransparencyModifier = visible and 0 or 1
			end
		end
	end
end

function JoeClientAnimation.BindHeads(heads: Instance)
	local bound: { [string]: any } = {}
	for emotion, childName in EMOTION_HEADS do
		bound[emotion] = heads:FindFirstChild(childName)
	end
	emotionHeads = bound

	for name, head in emotionHeads do
		assert(head and head:IsA("Model"), "JoeVisual head missing: " .. name)
	end

	currentEmotion = ""
	JoeClientAnimation.SetEmotion("normal")
end

function JoeClientAnimation.UpdateForState(state: string, eventType: string?, eventPhase: string?, horizontalSpeed: number)
	if eventType == "CAR" then
		if eventPhase == "entering" or eventPhase == "exiting" then
			return
		elseif eventPhase == "seated" or eventPhase == "engineStart" or eventPhase == "driving" then
			play("CarIdle")
			return
		elseif eventPhase and CAR_ON_FOOT_PHASES[eventPhase] then
			local movingTrack = eventPhase == "pursuing" and "Run" or "Walk"
			play(horizontalSpeed > 1 and movingTrack or "Idle")
			return
		end
	elseif eventType == "TV" and (eventPhase == "entering" or eventPhase == "exiting") then
		return
	elseif eventType == "ACTIVITY" then
		return
	end

	local desired = STATE_TRACKS[state] or "Idle"
	if state == "roaming" or state == "investigating" then
		desired = horizontalSpeed > 1 and "Walk" or "Idle"
	elseif state == "chasing" then
		desired = horizontalSpeed > 1 and "Run" or "Idle"
	end
	play(desired)
end

local function onActivity(phase: string, data: any)
	local enterName = type(data) == "table" and type(data.enter) == "string" and data.enter or nil
	local loopName = type(data) == "table" and type(data.loop) == "string" and data.loop or "Idle"
	local enterTrack = enterName and tracks[enterName]
	if phase == "entering" and enterTrack then
		play(enterName :: string, 0.1)
	elseif phase == "active" then
		local name = if tracks[loopName] then loopName else "Idle"
		tracks[name].Looped = true
		play(name, 0.2)
	elseif phase == "exiting" and enterTrack then
		playReversed(enterName :: string, 0.1)
	end
end

function JoeClientAnimation.OnEvent(eventType: string, phase: string, data: any)
	if eventType == "TV" then
		if phase == "entering" then
			play("SofaSitStart", 0.1)
		elseif phase == "watching" then
			play("SofaSitIdle", 0.1)
		elseif phase == "exiting" then
			playReversed("SofaSitStart", 0.1)
		end
	elseif eventType == "ACTIVITY" then
		onActivity(phase, data)
	elseif eventType == "CAR" then
		if phase == "entering" then
			play("CarEnter", 0.05)
		elseif phase == "seated" or phase == "engineStart" or phase == "driving" then
			play("CarIdle", 0.05)
		elseif phase == "exiting" then
			play("CarExit", 0.05)
		end
	end
end

-- Returns how long the jumpscare clip runs at its slowed speed.
function JoeClientAnimation.PlayJumpscare(): number
	local track = tracks.Jumpscare
	local duration = track and track.Length > 0 and track.Length / JUMPSCARE_SPEED or JUMPSCARE_FALLBACK_DURATION
	play("Jumpscare", 0.05)
	if track then
		track:AdjustSpeed(JUMPSCARE_SPEED)
	end
	return duration
end

function JoeClientAnimation.Reset()
	for _, track in tracks do
		track:Stop(0)
		track:Destroy()
	end
	table.clear(tracks)
	table.clear(emotionHeads)
	currentTrack = nil
	currentEmotion = "normal"
end

return JoeClientAnimation
