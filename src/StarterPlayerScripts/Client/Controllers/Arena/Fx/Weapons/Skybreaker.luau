--!strict
local FxArena = require(script.Parent.Parent.FxArena)
local FxKitTypes = require(script.Parent.Parent.FxKitTypes)
local FxSound = require(script.Parent.Parent.FxSound)
local SceneryParts = require(script.Parent.Parent.SceneryParts)

local STEEL = Color3.fromRGB(150, 160, 176)
local CHARGE_BLUE = Color3.fromRGB(130, 170, 255)
local ROD_LENGTH = 2.6
local ROD_WIDTH = 0.55
local WEAPON_ID = "Skybreaker"
-- Rods of one wave start falling within this of each other, so only the first charges up.
local CHARGE_WAVE_GAP = 0.4
local CHARGE_PITCH_STEP = 0.12

local Kit: FxKitTypes.Kit = {}

local lastCharge = -math.huge

-- A steel strike rod with a charged blue tail; NoseAngle 0 makes it come down point-first.
local function rod(): Model
	local model = Instance.new("Model")
	model.Name = "SkybreakerRod"
	SceneryParts.Part("Rod", Vector3.new(ROD_LENGTH, ROD_WIDTH, ROD_WIDTH), STEEL, CFrame.new(), model, {
		shape = Enum.PartType.Cylinder,
	})
	local tail = Vector3.new(ROD_LENGTH * 0.35, ROD_WIDTH * 1.4, ROD_WIDTH * 1.4)
	SceneryParts.Blob("Charge", tail, CHARGE_BLUE, CFrame.new(-ROD_LENGTH / 2, 0, 0), model, {
		material = Enum.Material.Neon,
	})
	model.WorldPivot = CFrame.new()
	model:SetAttribute("NoseAngle", 0)
	return model
end

function Kit.Look(info: FxKitTypes.ShellInfo): FxKitTypes.Look?
	if info.kind ~= "Drop" then
		return nil
	end
	return { build = rod, trailColor = CHARGE_BLUE }
end

function Kit.Ride(info: FxKitTypes.ShellInfo): FxKitTypes.Rider?
	if info.kind ~= "Drop" then
		return nil
	end
	local wave = info.variant or 1
	local charged = false
	return {
		Step = function(_elapsed: number, position: Vector3)
			if charged then
				return
			end
			charged = true
			local now = os.clock()
			if now - lastCharge < FxArena.Real(CHARGE_WAVE_GAP) then
				return
			end
			lastCharge = now
			FxSound.Cue(WEAPON_ID, "Charge", position, 1 + (wave - 1) * CHARGE_PITCH_STEP)
		end,
	}
end

return Kit
