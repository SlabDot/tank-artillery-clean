--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Sfx = require(ReplicatedStorage.Shared.Util.Ui.Sfx)

export type Banner = {
	rays: GuiObject?,
	raysPop: UIScale?,
	stars: { UIScale },
	sweep: UIGradient?,
	spin: RBXScriptConnection?,
	token: number,
}

local STARS = { "star_left", "star_mid", "star_right" }
local RAY_SPIN = 14
local RAY_GROW_SECONDS = 0.7
-- The stars wait for the ribbon to land (ResultSplash slams it in over 0.45 s).
local STAR_DELAY = 0.45
local STAR_STAGGER = 0.14
local STAR_SECONDS = 0.35
local SHINE_DELAY = 0.9
local SHINE_SECONDS = 0.7
local SHINE_EVERY = 2.2
local SWEEP_FROM = Vector2.new(-1, 0)
local SWEEP_TO = Vector2.new(1, 0)

local VictoryBanner = {}

local function tween(target: Instance, seconds: number, props: { [string]: any }, style: Enum.EasingStyle): Tween
	local created = TweenService:Create(target, TweenInfo.new(seconds, style, Enum.EasingDirection.Out), props)
	created:Play()
	return created
end

-- `background` is the splash's Background frame: `victory_rays` (with a `pop` UIScale) sits behind the
-- `Title_image` ribbon, which holds the stars (each with a `pop` UIScale) and `Title_Shine` with its `Sweep`.
function VictoryBanner.Bind(background: Instance): Banner
	local title = background:FindFirstChild("Title_image")
	local rays = background:FindFirstChild("victory_rays")
	local shine = title and title:FindFirstChild("Title_Shine")
	local sweep = shine and shine:FindFirstChild("Sweep")
	local stars: { UIScale } = {}
	for _, name in STARS do
		local star = title and title:FindFirstChild(name)
		local pop = star and star:FindFirstChild("pop")
		if pop and pop:IsA("UIScale") then
			table.insert(stars, pop)
		end
	end
	local raysPop = rays and rays:FindFirstChild("pop")
	return {
		rays = if rays and rays:IsA("GuiObject") then rays else nil,
		raysPop = if raysPop and raysPop:IsA("UIScale") then raysPop else nil,
		stars = stars,
		sweep = if sweep and sweep:IsA("UIGradient") then sweep else nil,
		spin = nil,
		token = 0,
	}
end

function VictoryBanner.Stop(banner: Banner)
	banner.token += 1
	if banner.spin then
		banner.spin:Disconnect()
		banner.spin = nil
	end
	if banner.sweep then
		banner.sweep.Offset = SWEEP_FROM
	end
end

-- The sunburst grows in and keeps turning, the stars pop in one by one once the ribbon lands, and a shine
-- sweeps across the title every few seconds, until Stop.
function VictoryBanner.Play(banner: Banner)
	VictoryBanner.Stop(banner)
	local token = banner.token
	local rays, raysPop = banner.rays, banner.raysPop
	if raysPop then
		raysPop.Scale = 0
		tween(raysPop, RAY_GROW_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
	end
	if rays then
		banner.spin = RunService.RenderStepped:Connect(function(dt: number)
			rays.Rotation = (rays.Rotation + RAY_SPIN * dt) % 360
		end)
	end
	for index, pop in banner.stars do
		pop.Scale = 0
		task.delay(STAR_DELAY + (index - 1) * STAR_STAGGER, function()
			if banner.token == token then
				tween(pop, STAR_SECONDS, { Scale = 1 }, Enum.EasingStyle.Back)
				Sfx.Play("UI_Pop")
			end
		end)
	end
	local sweep = banner.sweep
	if not sweep then
		return
	end
	task.spawn(function()
		task.wait(SHINE_DELAY)
		while banner.token == token do
			sweep.Offset = SWEEP_FROM
			tween(sweep, SHINE_SECONDS, { Offset = SWEEP_TO }, Enum.EasingStyle.Sine)
			task.wait(SHINE_EVERY)
		end
	end)
end

return VictoryBanner
