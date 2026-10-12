--!strict
-- Nil-safe wrapper around SFXController, which comes through ModuleLoader and can be nil early in a session.
-- A sound must never break the thing that asked for it, so every call is pcall'd and failures are swallowed.

local Loader = require("@game/ReplicatedStorage/ModuleLoader")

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
