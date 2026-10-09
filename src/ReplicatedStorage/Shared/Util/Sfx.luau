--!strict
--[[
	Sfx.luau — the one nil-safe wrapper around SFXController:Play.

	TEN controllers had each grown their own private `local function sfx(name)`,
	in three slightly different shapes (some took a volume, some didn't, one was
	hardcoded to a single sound name). They all existed for the same reason:
	SFXController is resolved through ModuleLoader, so it can legitimately be nil
	for the first moments of a session, and every caller has to guard for that.

	Guard it once, here.

	Playing a sound must never be able to break the thing that asked for it —
	a missing sound id or a controller that hasn't ignited yet is a cosmetic
	problem, not a reason to abort a purchase — so every call is pcall'd and
	failures are swallowed deliberately.
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))

local Sfx = {}

--[[
	Play a named sound. `volume` is optional and, when given, overrides the
	sound's configured volume for this one play; `speed` sets its PlaybackSpeed (pitch).
]]
function Sfx.Play(name: string, volume: number?, speed: number?)
	local SFXController = Loader.SFXController
	if not (SFXController and typeof(SFXController.Play) == "function") then
		return
	end
	pcall(function()
		SFXController:Play(name, if volume or speed then { Volume = volume, PlaybackSpeed = speed } else nil)
	end)
end

--[[
	Play a sound positioned in the world (3D). Falls back to a flat 2D play when
	the controller has no PlayAt, so a caller never has to branch.
]]
function Sfx.PlayAt(name: string, where: any, volume: number?)
	local SFXController = Loader.SFXController
	if not SFXController then return end
	if typeof(SFXController.PlayAt) == "function" then
		pcall(function()
			SFXController:PlayAt(name, where, volume and { Volume = volume } or nil)
		end)
	else
		Sfx.Play(name, volume)
	end
end

--[[
	Start a looping sound the caller owns. Destroy the returned Sound to stop it.
]]
function Sfx.PlayLoop(name: string): Sound?
	local SFXController = Loader.SFXController
	if not (SFXController and typeof(SFXController.PlayLoop) == "function") then
		return nil
	end
	local ok, sound = pcall(function()
		return SFXController:PlayLoop(name)
	end)
	return if ok then sound else nil
end

return Sfx
