--!strict
local FxArena = require(script.Parent.Parent:WaitForChild("FxArena"))
local FxDraw = require(script.Parent.Parent:WaitForChild("FxDraw"))
local FxFlame = require(script.Parent.Parent:WaitForChild("FxFlame"))
local FxKitTypes = require(script.Parent.Parent:WaitForChild("FxKitTypes"))
local FxSound = require(script.Parent.Parent:WaitForChild("FxSound"))

local WEAPON_ID = "DragonSneeze"

local Kit: FxKitTypes.Kit = {}

-- Nothing flies: the barrel breathes in for the wind-up, and a skin with its own jaws (the Dragon) gapes with it.
function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Cone" then
		return nil
	end
	return { hidden = true }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Cone" then
		return nil
	end
	local first = info.samples[1]
	FxFlame.Inhale(first[1], first[2], info.flight, info.style.color)
	FxSound.Cue(WEAPON_ID, "Inhale", FxDraw.At(first[1], first[2]))
	local head = FxArena.heads[info.userId]
	if head and head.has() then
		head.sneeze(FxArena.Real(info.flight))
	end
	return {
		Finish = function(position: Vector3)
			FxSound.Cue(WEAPON_ID, "Sneeze", position)
		end,
	}
end

function Kit.Blast(data: FxKitTypes.BlastData)
	local fx = data.fx
	if type(fx) == "table" and type(fx.cone) == "table" then
		FxFlame.Sneeze(fx.cone, data.weaponId)
	end
end

function Kit.Quiet(): boolean
	return true
end

return Kit
