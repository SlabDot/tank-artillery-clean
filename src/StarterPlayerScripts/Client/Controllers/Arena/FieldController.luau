--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Janitor = require(ReplicatedStorage.Packages.Janitor)
local FieldConfig = require(ReplicatedStorage.Shared.Config.FieldConfig)
local UiTheme = require(ReplicatedStorage.Shared.Util.UiTheme)
local ArenaContext = require(script.Parent:WaitForChild("View"):WaitForChild("ArenaContext"))

local FieldState = Packet("FieldState")

local FOLDER_NAME = "Field"
local DEPTH = 2
local SHELL_TRANSPARENCY = 0.55
local AURA_TRANSPARENCY = 0.88
local TUNNEL_TRANSPARENCY = 0.82
local LABEL_SIZE = UDim2.fromOffset(110, 40)
local LABEL_OFFSET = 3
local RETRY_SECONDS = 0.5
local RETRIES = 20

local BADGES: { [string]: string } = {
	GravityOrb = "🌀",
	ReboundBarrier = "🛡",
	WarpGates = "🌀",
	PowerBubble2 = "x2",
	PowerBubble3 = "x3",
	BlastBubble = "+25%",
	FrostBubble = "❄",
	RepairOrb = "+HP",
}
local ARROWS: { [string]: string } = { ["0,1"] = "⬆", ["1,0"] = "➡", ["-1,0"] = "⬅" }

local FieldController = {}

local janitor = Janitor.new()
local latest: { [string]: any }? = nil

local function ball(parent: Instance, x: number, y: number, radius: number, color: Color3, transparency: number): Part
	local part = ArenaContext.MakePart(Vector3.one * radius * 2, color, parent)
	part.Shape = Enum.PartType.Ball
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.Position = ArenaContext.WorldPosition(x, y)
	return part
end

local function label(adornee: BasePart, text: string, offset: number)
	local gui = UiTheme.New("BillboardGui", {
		Name = "Tag",
		Size = LABEL_SIZE,
		StudsOffset = Vector3.new(0, offset, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		Adornee = adornee,
	}) :: BillboardGui
	UiTheme.New("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = text,
		TextScaled = true,
		Font = UiTheme.TitleFont,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.3,
	}, gui)
	gui.Parent = adornee
end

local function roundsText(roundsLeft: number): string
	return if roundsLeft <= 1 then "1 round" else `{roundsLeft} rounds`
end

local function draw(folder: Instance, object: { [string]: any })
	local spec = FieldConfig.Objects[object.kind]
	if not spec or type(object.x) ~= "number" or type(object.y) ~= "number" then
		return
	end
	local rounds = roundsText(tonumber(object.roundsLeft) or 1)
	if object.kind == "WindTunnel" then
		local size = Vector3.new((spec.halfWidth or 0) * 2, (spec.halfHeight or 0) * 2, DEPTH)
		local box = ArenaContext.MakePart(size, spec.color, folder)
		box.Material = Enum.Material.ForceField
		box.Transparency = TUNNEL_TRANSPARENCY
		box.Position = ArenaContext.WorldPosition(object.x, object.y)
		local arrow = ARROWS[`{object.dirX or 0},{object.dirY or 0}`] or "⬆"
		label(box, `{arrow} {rounds}`, 0)
		return
	end
	local radius = spec.radius or 1
	if object.kind == "GravityOrb" then
		ball(folder, object.x, object.y, radius, spec.color, AURA_TRANSPARENCY)
		local core = ball(folder, object.x, object.y, (spec.core or 1) * 1.5, Color3.new(0.05, 0, 0.1), 0)
		label(core, `{BADGES.GravityOrb} {rounds}`, LABEL_OFFSET)
		return
	end
	local main = ball(folder, object.x, object.y, radius, spec.color, SHELL_TRANSPARENCY)
	label(main, `{BADGES[object.kind] or ""} {rounds}`, radius + LABEL_OFFSET)
	if object.kind == "WarpGates" and type(object.x2) == "number" and type(object.y2) == "number" then
		local exit = ball(folder, object.x2, object.y2, radius, spec.color, SHELL_TRANSPARENCY)
		label(exit, BADGES.WarpGates, radius + LABEL_OFFSET)
	end
end

local function render(attempt: number)
	janitor:Cleanup()
	local data = latest
	local arena = ArenaContext.folder
	if not data or type(data.objects) ~= "table" or #data.objects == 0 then
		return
	end
	if not arena then
		if attempt < RETRIES then
			task.delay(RETRY_SECONDS, function()
				if latest == data then
					render(attempt + 1)
				end
			end)
		end
		return
	end
	local folder = janitor:Add(ArenaContext.MakeFolder(FOLDER_NAME, arena), "Destroy")
	for _, object in data.objects do
		if type(object) == "table" and type(object.kind) == "string" then
			draw(folder, object)
		end
	end
end

function FieldController:Init() end

function FieldController:Start()
	FieldState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		latest = data
		render(0)
	end)
end

return FieldController
