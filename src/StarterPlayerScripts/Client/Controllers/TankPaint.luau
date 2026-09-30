--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SkinConfig = require(ReplicatedStorage.Shared.Config.SkinConfig)

export type Scheme = SkinConfig.Scheme
export type Role = "hull" | "turret" | "tread" | "wheel" | "spoke" | "barrel" | "muzzle" | "accent" | "brow"

local TREAD_COLOR = Color3.fromRGB(50, 50, 58)
local WHEEL_COLOR = Color3.fromRGB(92, 94, 104)
local SPOKE_COLOR = Color3.fromRGB(214, 216, 224)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local PLAIN = Enum.Material.SmoothPlastic

local TankPaint = {}

function TankPaint.FromColor(color: Color3): SkinConfig.Scheme
	local barrel = color:Lerp(BLACK, 0.35)
	return {
		hull = color,
		turret = color:Lerp(WHITE, 0.12),
		tread = TREAD_COLOR,
		wheel = WHEEL_COLOR,
		spoke = SPOKE_COLOR,
		barrel = barrel,
		muzzle = barrel:Lerp(BLACK, 0.3),
		accent = color:Lerp(WHITE, 0.45),
	}
end

function TankPaint.FlagColor(teamColor: Color3): Color3
	return teamColor:Lerp(WHITE, 0.2)
end

function TankPaint.SkinIdOf(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	local id = if player then player:GetAttribute("SkinId") else nil
	return if SkinConfig.Exists(id) then id :: string else SkinConfig.Default
end

function TankPaint.SchemeOf(skinId: string): SkinConfig.Scheme
	local skin = SkinConfig.Get(skinId) or SkinConfig.Get(SkinConfig.Default)
	return (skin :: SkinConfig.Skin).scheme
end

function TankPaint.RoleColor(scheme: SkinConfig.Scheme, role: Role): Color3
	if role == "brow" then
		return scheme.turret:Lerp(BLACK, 0.55)
	end
	return (scheme :: any)[role]
end

function TankPaint.RoleMaterial(scheme: SkinConfig.Scheme, role: Role): Enum.Material
	if role == "accent" and scheme.accentNeon then
		return Enum.Material.Neon
	elseif role == "hull" or role == "turret" then
		return scheme.material or PLAIN
	end
	return PLAIN
end

return TankPaint
