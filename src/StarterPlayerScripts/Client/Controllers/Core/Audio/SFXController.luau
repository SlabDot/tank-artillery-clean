--!strict
-- The one place every one-shot plays from (SoundService.SoundEffects.<name>). BGMusicController reports
-- music and ambience here so the Studio-only F9 overlay can list everything that is sounding.
local SoundService = game:GetService("SoundService")
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local GameConfig = require("@game/ReplicatedStorage/Shared/Config/Core/GameConfig")
local ClientReady = require("@game/ReplicatedStorage/Shared/Util/Core/ClientReady")
local SettingsConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SettingsConfig")
local SoundMixConfig = require("@game/ReplicatedStorage/Shared/Config/Core/SoundMixConfig")
local Log = require("@game/ReplicatedStorage/Shared/Util/Core/Log")
local InputMode = require("../System/InputMode")
local SfxDebugOverlay = require("./SfxDebugOverlay")
local SfxThrottle = require("./SfxThrottle")

type ActiveEntry = SfxDebugOverlay.ActiveEntry
type PlayProps = { Volume: number?, VolumeScale: number?, PlaybackSpeed: number?, MaxDistance: number? }

local SFX_GROUP_NAME = "SfxGroup"
local DEBUG_KEY = Enum.KeyCode.F9
local OVERLAY_REFRESH_SECONDS = 0.2
local CLEANUP_SECONDS = 10
local WORLD_ROLLOFF_MIN = 10
local WORLD_ROLLOFF_MAX = 70
local ARENA_SOURCE = "arena"
local LIMITER_NAME = "PeakLimiter"
-- A button covering more than this share of the screen both ways is a backdrop or a tap-anywhere catcher, not
-- something to point at, so it makes no hover sound.
local HOVER_MAX_SCREEN_SHARE = 0.5
-- The place file may author SoundService.SoundEffects; when it doesn't, the DEFINED clips are built locally.
local SOUND_FOLDER_WAIT = 5

-- Multiple takes; a random one is picked per play so repeats aren't identical.
local VARIANTS: { [string]: { string } } = {
	Shell_Whoosh = { "9126229715", "9126229267", "9126229700" },
	Notification = { "136001454409424", "122293143209564" },
	MoneyLand = { "74054153559436", "9113818926", "9113820124" },
	Animal_Fling = { "110155909255526", "70477990885226", "91975345493897", "525743689" },
	Animal_Cluck = { "77584650945481", "101833869886488" },
	Animal_Chirp = { "136598865488265", "70471553536780" },
	Animal_Growl = { "9120039903", "9120040138" },
	Reveal_Spin = { "119868279005714", "110022406097621" },
	Card_Flip = { "77158612385089", "3456145589" },
}

-- Created under SoundEffects on Start if the place file doesn't author them.
local DEFINED: { [string]: string } = {
	Reveal_Spin = "119868279005714",
	Card_Flip = "77158612385089",
	ButtonClick = "88442833509532",
	UI_Hover = "139800881181209",
	UI_Open = "15675024286",
	UI_Close = "15675028888",
	UI_Pop = "17815909162",
	Success = "90497703063099",
	Notification = "136001454409424",
	ErrorSound = "87519554692663",
	Turn_Start = "100627295196919",
	Timer_Tick = "77099300996707",
	Countdown_Beep = "9062373867",
	-- The round countdown reaching zero: the match is on.
	Match_Start = "135309651997361",
	Chaching = "129022784031041",
	-- Collecting a reward: a bright chime with a coin pickup laid on top (played together).
	Collect = "91735091370012",
	CoinPickup = "4612375051",
	MoneyLand = "74054153559436",
	Tank_Shot = "98838885221462",
	Explosion = "137394388266558",
	Tank_Kill = "73769357795201",
	Tank_Moving = "118441034306739",
	Angle_Adjust = "107204590001406",
	Health_Gain = "76236799758814",
	Weapon_Select = "88809127510330",
	Weapon_ConfirmedSelected = "117635669646572",
	Match_Win = "79941156481977",
	Match_Lose = "120165053094763",
	Transition_Close = "9126229267",
	Transition_Slam = "9120370628",
	Transition_Open = "9125807267",
	Sticker_EvilLaugh = "70727546055076",
	Sticker_Angry = "71826219525600",
	Sticker_HeartKiss = "92093682947551",
	Sticker_SkullBruh = "137309426153775",
	Sticker_LoudLaugh = "91870570813739",
	Sticker_Sunglasses = "98823270258937",
	Sticker_Crying = "94781271290632",
	Sticker_Sleepy = "105961832672397",
	Sticker_Clown = "92958467708960",
	Sticker_Shocked = "82532129109207",
	Fire_Pop = "9117841602",
	Fire_Heavy = "131068121289461",
	Fire_Launcher = "12222065",
	Flame_Whoosh = "7106659874",
	Boing = "2772396665",
	Bubble_Pop = "9117183955",
	Pop_Small = "106984966606682",
	Splat = "124719605934887",
	Zap = "9114277757",
	Drill = "9117875267",
	Mine_Beep = "80890994815283",
	Pierce_Ding = "9126073001",
	Dirt_Mound = "9118617342",
	Ghost_Wail = "129823359634605",
	Blast_Small = "3149249837",
	Blast_Big = "9114362626",
	Blast_Doom = "94978851787238",
	Tank_Hit = "9119072660",
	Shell_Whoosh = "9126229715",
	-- A free Creator Store falling whistle (Grummgus), 6 s: it fades in, then holds steady from about 3.4 s to 4.9 s.
	Shell_Whistle = "116150406781332",
	-- A reward card claimed (RewardFly): the same chime as collecting a reveal, so every claim sounds alike.
	Claim = "91735091370012",
	Reveal_Chime = "9048764475",
	Reveal_Burst = "9117841338",
	Reveal_Jackpot = "1848281810",
	Wheel_Win = "9038314266",
	Jet_Pass = "9114377046",
	Doom_Boom = "9125484367",
	Rock_Burst = "9118577751",
	Metal_Clang = "9116887596",
	Orbital_Whoosh = "9119380579",
	Energy_Surge = "9116426815",
	Animal_Fling = "110155909255526",
	Cow_Moo = "138223429",
	Animal_Cluck = "77584650945481",
	Animal_Gobble = "188831155",
	Animal_Chirp = "136598865488265",
	Animal_Growl = "9120039903",
	Animal_Squeak = "122646293717106",
}

local player = Players.LocalPlayer

local SFXController = {}

local log = Log.new("SFXController")
local soundEffects: Instance? = nil
local sfxValue: BoolValue? = nil
local volumeValues: { [string]: NumberValue } = {}
local warned: { [string]: boolean } = {}
-- Every clip routes through this group so muting SFX also silences clips already playing (looped ones included).
local sfxGroup: SoundGroup? = nil

local activeSfx: { [Sound]: ActiveEntry } = {}
local currentMusic: string? = nil
local activeAmbience: { [string]: boolean } = {}
local DEBUG = (GameConfig.Debug and GameConfig.Debug.Sound) == true
local SFX_TRACE = DEBUG
local overlay: ScreenGui? = nil
local overlayLabel: TextLabel? = nil

local function logDebug(symbol: string, name: string, source: string)
	if DEBUG then
		print(("[Sound] %s %s (%s)"):format(symbol, name, source))
	end
end

local function trace(...)
	if SFX_TRACE then
		print("[SFX]", ...)
	end
end

local function findSound(name: string): Sound?
	if not soundEffects then
		return nil
	end
	local inst = soundEffects:FindFirstChild(name, true)
	if inst and inst:IsA("Sound") then
		return inst :: Sound
	end
	return nil
end

local function warnMissing(soundName: string)
	if not warned[soundName] then
		warned[soundName] = true
		log:WarnOnce(soundName, "sound '%s' is not in SoundService.SoundEffects; it is not played", soundName)
	end
end

function SFXController:GetGroup(): SoundGroup?
	if sfxGroup and sfxGroup.Parent then
		return sfxGroup
	end
	local existing = SoundService:FindFirstChild(SFX_GROUP_NAME)
	if existing and existing:IsA("SoundGroup") then
		sfxGroup = existing
	else
		local g = Instance.new("SoundGroup")
		g.Name = SFX_GROUP_NAME
		g.Volume = 1
		g.Parent = SoundService
		sfxGroup = g
	end
	local group = sfxGroup :: SoundGroup
	-- The group can be created after the toggle already resolved to OFF.
	local volume: number = self:SfxVolume()
	group.Volume = if self:SfxEnabled() then volume * SoundMixConfig.SfxHeadroom else 0
	local limiter = SoundMixConfig.SfxLimiter
	if limiter.Enabled and not group:FindFirstChild(LIMITER_NAME) then
		local compressor = Instance.new("CompressorSoundEffect")
		compressor.Name = LIMITER_NAME
		compressor.Threshold = limiter.Threshold
		compressor.Ratio = limiter.Ratio
		compressor.Attack = limiter.Attack
		compressor.Release = limiter.Release
		compressor.Parent = group
	end
	return group
end

local function routeToGroup(sound: Sound)
	local g = SFXController:GetGroup()
	if g then
		pcall(function()
			sound.SoundGroup = g
		end)
	end
end

-- The mix level for one play: the name's level (or the caller's explicit Volume), its bus, the caller's scale and the
-- throttle's duck, capped so no stack of multipliers can clip.
local function mixVolume(soundName: string, props: PlayProps?, source: string?, duck: number): number
	local level = SoundMixConfig.Levels[soundName]
	local volume = if props and props.Volume then props.Volume elseif level then level.volume else SoundMixConfig.DefaultLevel
	if props and props.VolumeScale then
		volume *= props.VolumeScale
	end
	local bus: string = if source == ARENA_SOURCE
		then "Arena"
		else (level and level.bus) or SoundMixConfig.DefaultBus
	volume *= (SoundMixConfig.Buses[bus] or 1) * duck
	return math.min(volume, SoundMixConfig.MaxClipVolume)
end

local function duckMusic(soundName: string)
	if not SoundMixConfig.MusicDuckOn[soundName] then
		return
	end
	local music = Loader.BGMusicController
	if music and typeof(music.Duck) == "function" then
		pcall(function()
			music:Duck()
		end)
	end
end

local function prepareClone(sound: Sound, soundName: string, props: PlayProps?, source: string?, duck: number): Sound
	local variants = VARIANTS[soundName]
	if variants and #variants > 0 then
		sound.SoundId = "rbxassetid://" .. variants[math.random(#variants)]
	end

	local clone = sound:Clone()
	clone.Volume = mixVolume(soundName, props, source, duck)
	if props and props.PlaybackSpeed then
		clone.PlaybackSpeed = props.PlaybackSpeed
	end
	routeToGroup(clone)
	duckMusic(soundName)
	return clone
end

local function register(clone: Sound, soundName: string, sourceLabel: string, onEnded: (() -> ())?)
	local entry: ActiveEntry = { name = soundName, source = sourceLabel, started = os.clock() }
	activeSfx[clone] = entry
	SfxThrottle.Acquire(soundName)
	logDebug("\u{25B6}", soundName, entry.source)

	local function unregister()
		if activeSfx[clone] then
			activeSfx[clone] = nil
			SfxThrottle.Release(soundName)
			logDebug("\u{25A0}", soundName, entry.source)
		end
	end
	clone.Ended:Once(function()
		unregister()
		clone:Destroy()
		if onEnded then
			onEnded()
		end
	end)
	clone.Destroying:Once(unregister)
	-- Ended never fires for a clip whose asset hasn't streamed in, and the live count gates future plays, so release
	-- after the clip's attack too (its tail no longer stacks). unregister is idempotent; the first path to run wins.
	local playLength = clone.TimeLength > 0 and clone.TimeLength / math.max(clone.PlaybackSpeed, 0.1) or 1
	task.delay(math.clamp(playLength, 0.2, SoundMixConfig.Throttle.HoldSeconds), unregister)
	Debris:AddItem(clone, CLEANUP_SECONDS)
end

-- Returns true only if a sound actually started; SFX_TRACE prints why it didn't.
function SFXController:Play(soundName: string, props: PlayProps?, source: string?): boolean
	if type(soundName) ~= "string" then
		trace("REJECT non-string sound name:", typeof(soundName))
		return false
	end

	if sfxValue and not sfxValue.Value then
		trace("MUTED by the player's SFX setting:", soundName)
		return false
	end
	if not soundEffects then
		trace("NO SoundEffects folder resolved yet — dropping:", soundName)
		return false
	end

	local sound = findSound(soundName)
	if not sound then
		warnMissing(soundName)
		trace("NOT FOUND in SoundEffects:", soundName)
		return false
	end

	local allowed, duck = SfxThrottle.Gate(soundName)
	if not allowed then
		trace("THROTTLED:", soundName, "src=" .. tostring(source))
		return false
	end

	local clone = prepareClone(sound, soundName, props, source, duck)
	clone.Parent = soundEffects
	clone:Play()
	register(clone, soundName, source or "code")

	trace(
		("PLAY %s src=%s vol=%.2f speed=%.2f len=%.2f group=%s"):format(
			soundName,
			tostring(source),
			clone.Volume,
			clone.PlaybackSpeed,
			clone.TimeLength,
			clone.SoundGroup and ("%s@%.2f"):format(clone.SoundGroup.Name, clone.SoundGroup.Volume) or "none"
		)
	)
	return true
end

local function makeTempEmitter(position: Vector3): BasePart
	local temp = Instance.new("Part")
	temp.Name = "_SfxEmitter"
	temp.Anchored = true
	temp.CanCollide = false
	temp.CanQuery = false
	temp.CanTouch = false
	temp.Transparency = 1
	temp.Size = Vector3.one
	temp.Position = position
	temp.Parent = Workspace
	return temp
end

-- Emits from `where` so the sound attenuates with distance; falls back to a 2D :Play if it can't resolve a position.
function SFXController:PlayAt(soundName: string, where: (BasePart | Model | Vector3)?, props: PlayProps?, source: string?)
	if type(soundName) ~= "string" then
		return
	end
	if sfxValue and not sfxValue.Value then
		return
	end
	if not soundEffects then
		return
	end

	local emitter: BasePart? = nil
	local temp: BasePart? = nil
	if typeof(where) == "Instance" then
		if where:IsA("BasePart") then
			emitter = where
		elseif where:IsA("Model") then
			emitter = where.PrimaryPart or where:FindFirstChildWhichIsA("BasePart", true)
		end
	elseif typeof(where) == "Vector3" then
		temp = makeTempEmitter(where)
		emitter = temp
	end
	if not emitter then
		return self:Play(soundName, props, source)
	end

	local sound = findSound(soundName)
	if not sound then
		warnMissing(soundName)
		if temp then
			temp:Destroy()
		end
		return
	end

	local allowed, duck = SfxThrottle.Gate(soundName)
	if not allowed then
		if temp then
			temp:Destroy()
		end
		trace("THROTTLED (3D):", soundName, "src=" .. tostring(source))
		return
	end

	local clone = prepareClone(sound, soundName, props, source, duck)
	clone.RollOffMode = Enum.RollOffMode.InverseTapered
	clone.RollOffMinDistance = WORLD_ROLLOFF_MIN
	clone.RollOffMaxDistance = (props and props.MaxDistance) or WORLD_ROLLOFF_MAX
	clone.Parent = emitter
	clone:Play()
	register(clone, soundName, source or "world", function()
		if temp then
			temp:Destroy()
		end
	end)
	if temp then
		Debris:AddItem(temp, CLEANUP_SECONDS)
	end
end

-- A looping copy the caller owns and must Destroy; the SFX group still mutes it mid-play.
function SFXController:PlayLoop(soundName: string): Sound?
	if sfxValue and not sfxValue.Value then
		return nil
	end
	local sound = findSound(soundName)
	if not sound or not soundEffects then
		warnMissing(soundName)
		return nil
	end
	local clone = sound:Clone()
	clone.Looped = true
	clone.Volume = mixVolume(soundName, nil, ARENA_SOURCE, 1)
	routeToGroup(clone)
	clone.Parent = soundEffects
	clone:Play()
	return clone
end

-- A one-shot the caller owns, started `startAt` seconds in; Destroy it to cut it short.
function SFXController:PlayFrom(soundName: string, startAt: number): Sound?
	local clone = self:PlayLoop(soundName)
	if clone then
		clone.Looped = false
		clone.TimePosition = startAt
	end
	return clone
end

function SFXController:SetMusic(name: string?)
	currentMusic = name
end

function SFXController:SetAmbience(name: string, on: boolean)
	if type(name) ~= "string" then
		return
	end
	activeAmbience[name] = on or nil
end

function SFXController:GetPlaying(): { sfx: { ActiveEntry }, music: string?, ambience: { string } }
	local sfx: { ActiveEntry } = {}
	for _, e in pairs(activeSfx) do
		table.insert(sfx, e)
	end
	local amb: { string } = {}
	for n in pairs(activeAmbience) do
		table.insert(amb, n)
	end
	return { sfx = sfx, music = currentMusic, ambience = amb }
end

function SFXController:SetDebug(on: boolean)
	DEBUG = on == true
end

-- Code that spawns its own Sounds must honour this too. True until the setting resolves, matching :Play.
function SFXController:SfxEnabled(): boolean
	return not sfxValue or sfxValue.Value == true
end

function SFXController:SfxVolume(): number
	local function fraction(key: string): number
		local value = volumeValues[key]
		return SettingsConfig.VolumeFraction(key, value and value.Value)
	end
	return fraction("MasterVolume") * fraction("SfxVolume")
end

function SFXController:_ensureOverlay(): ScreenGui?
	if overlay and overlay.Parent then
		return overlay
	end
	local pg = player:WaitForChild("PlayerGui", 30) :: Instance?
	if not pg then
		return nil
	end
	local gui, label = SfxDebugOverlay.Create(pg)
	overlay = gui
	overlayLabel = label
	return gui
end

local function buildOverlayText(): string
	return SfxDebugOverlay.BuildText(currentMusic, activeAmbience, activeSfx)
end

function SFXController:ToggleDebugOverlay()
	local gui = self:_ensureOverlay()
	if not gui then
		return
	end
	gui.Enabled = not gui.Enabled
	DEBUG = gui.Enabled
	if gui.Enabled and overlayLabel then
		overlayLabel.Text = buildOverlayText()
	end
end

local function hoverable(button: GuiButton): boolean
	if not button.Active or InputMode.IsTouch() then
		return false
	end
	local camera = Workspace.CurrentCamera
	local screen = if camera then camera.ViewportSize else Vector2.zero
	local size = button.AbsoluteSize
	return not (size.X > screen.X * HOVER_MAX_SCREEN_SHARE and size.Y > screen.Y * HOVER_MAX_SCREEN_SHARE)
end

-- The single owner of the click sound, and of the hover sound on every button (pointer or gamepad selection; a
-- touch has no hover). UiMotion's own hover sound on the same button lands inside the throttle's gap and is dropped.
function SFXController:_bindButton(inst: Instance)
	-- A menu's ClickBlock is a blank button behind its content that only stops clicks reaching buttons beneath.
	if inst:IsA("GuiButton") and not inst:GetAttribute("ClickBlock") then
		-- A reparented button fires DescendantAdded again.
		if inst:GetAttribute("_SfxBound") then
			return
		end
		inst:SetAttribute("_SfxBound", true)
		local button = inst :: GuiButton
		button.Activated:Connect(function()
			self:Play("ButtonClick", nil, "ui-button")
		end)
		local function hover()
			if hoverable(button) then
				self:Play("UI_Hover", nil, "ui-hover")
			end
		end
		button.MouseEnter:Connect(hover)
		button.SelectionGained:Connect(hover)
	end
end

function SFXController:_bindUiSounds()
	local playerGui = player:WaitForChild("PlayerGui", 30) :: Instance?
	if not playerGui then
		log:Warn("PlayerGui did not appear within 30s; button click and hover sounds are not bound")
		return
	end
	for _, d in ipairs(playerGui:GetDescendants()) do
		self:_bindButton(d)
	end
	playerGui.DescendantAdded:Connect(function(d)
		self:_bindButton(d)
	end)
end

function SFXController:Init() end

function SFXController:Start()
	local folder = SoundService:WaitForChild("SoundEffects", SOUND_FOLDER_WAIT)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "SoundEffects"
		folder.Parent = SoundService
	end
	soundEffects = folder
	for name, id in pairs(DEFINED) do
		if not folder:FindFirstChild(name, true) then
			local s = Instance.new("Sound")
			s.Name = name
			s.SoundId = "rbxassetid://" .. id
			s.Parent = folder
		end
	end

	self:_bindUiSounds()
	self:GetGroup()

	-- Never gives up: a slow data load binds the toggle late instead of never.
	task.spawn(function()
		local playerData = ClientReady.GetPlayerData()
		local settingsFolder = playerData and playerData:WaitForChild("Settings", 10)
		local value = settingsFolder and settingsFolder:WaitForChild("SFX", 10)
		local function apply()
			self:GetGroup()
		end
		if value and value:IsA("BoolValue") then
			sfxValue = value
			value:GetPropertyChangedSignal("Value"):Connect(apply)
		end
		for _, key in { "MasterVolume", "SfxVolume" } do
			local volume = settingsFolder and settingsFolder:FindFirstChild(key)
			if volume and volume:IsA("NumberValue") then
				volumeValues[key] = volume
				volume:GetPropertyChangedSignal("Value"):Connect(apply)
			end
		end
		apply()
	end)

	-- Studio only: never expose the overlay in a live server.
	if RunService:IsStudio() then
		UserInputService.InputBegan:Connect(function(input, gpe)
			if gpe then
				return
			end
			if input.KeyCode == DEBUG_KEY then
				self:ToggleDebugOverlay()
			end
		end)
	end

	local accum = 0
	RunService.Heartbeat:Connect(function(dt)
		if not (overlay and overlay.Enabled and overlayLabel) then
			return
		end
		accum += dt
		if accum < OVERLAY_REFRESH_SECONDS then
			return
		end
		accum = 0
		overlayLabel.Text = buildOverlayText()
	end)
end

return SFXController
