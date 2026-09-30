--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local DebugDraw = require(ReplicatedStorage.Shared.Util.DebugDraw)

local JoeDebug = Packet("JoeDebug")
local AdminCommand = Packet("AdminCommand")

local TOGGLE_KEY = Enum.KeyCode.F7
local FONT = Enum.Font.Code
local PANEL_WIDTH = 180
local SUMMARY_SIZE = UDim2.fromOffset(380, 640)
local SUMMARY_OFFSET = Vector3.new(0, 4, 0)
local TAG_SIZE = UDim2.fromOffset(220, 58)
local TAG_OFFSET = Vector3.new(0, 2.6, 0)
local GROUND_LIFT = 0.25
local LABEL_LIFT = Vector3.new(0, 1.2, 0)
local DEFAULT_HIP_DROP = 3
local INK = Color3.fromRGB(12, 14, 20)
local OFF_COLOR = Color3.fromRGB(90, 90, 100)
local WHITE = Color3.new(1, 1, 1)

type Tag = {
	gui: BillboardGui,
	text: TextLabel,
	fill: Frame,
}

local JoeDebugController = {}

local player = Players.LocalPlayer
local draw = DebugDraw.new("JoeDebug")
local frame: { [string]: any }? = nil
local hiddenLayers: { [string]: boolean } = {}
local layerSignature = ""
local screen: ScreenGui? = nil
local layerList: Frame? = nil
local noticeLabel: TextLabel? = nil
local summary: BillboardGui? = nil
local summaryText: TextLabel? = nil
local tags: { [number]: Tag } = {}
local renderConnection: RBXScriptConnection? = nil

local function isAdmin(): boolean
	local admins = GameConfig.Admins
	if RunService:IsStudio() and admins.AllowInStudio then
		return true
	end
	return table.find(admins.UserIds, player.UserId) ~= nil or table.find(admins.Names, player.Name) ~= nil
end

local function escape(text: string): string
	local escaped = string.gsub(text, "&", "&amp;")
	escaped = string.gsub(escaped, "<", "&lt;")
	escaped = string.gsub(escaped, ">", "&gt;")
	return escaped
end

local function colorOf(value: any, fallback: Color3): Color3
	return if typeof(value) == "Color3" then value else fallback
end

local function layerOf(item: { [string]: any }): { [string]: any }?
	local data = frame
	local layers = data and data.layers
	local layer = type(layers) == "table" and layers[item.layer] or nil
	if type(layer) ~= "table" or hiddenLayers[layer.name] then
		return nil
	end
	return layer
end

local function joeRoot(): BasePart?
	local rig = frame and frame.rig
	local root = if typeof(rig) == "Instance" then rig:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root else nil
end

-- The server sends a frame ten times a second; anchoring "joe" shapes to the replicated rig
-- keeps them glued to him between frames instead of stepping behind.
local function joePose(): (CFrame?, number)
	local root = joeRoot()
	if root then
		local humanoid = root.Parent and root.Parent:FindFirstChildOfClass("Humanoid")
		return root.CFrame, root.Size.Y * 0.5 + (if humanoid then humanoid.HipHeight else DEFAULT_HIP_DROP)
	end
	local fallback = frame and frame.joe
	return if typeof(fallback) == "CFrame" then fallback else nil, DEFAULT_HIP_DROP
end

local function resolve(anchor: any, pose: CFrame?, drop: number, onGround: boolean): Vector3?
	if typeof(anchor) == "Vector3" then
		return anchor
	end
	if anchor == "joe" and pose then
		return if onGround then pose.Position - Vector3.new(0, drop - GROUND_LIFT, 0) else pose.Position
	end
	return nil
end

local function render()
	local data = frame
	if not data or type(data.items) ~= "table" then
		draw:Clear()
		return
	end
	local pose, drop = joePose()
	draw:Begin()
	for _, item in data.items do
		if type(item) ~= "table" or item.kind == "text" or item.kind == "tag" then
			continue
		end
		local layer = layerOf(item)
		if not layer then
			continue
		end
		local color = colorOf(item.color, colorOf(layer.color, WHITE))
		local kind = item.kind
		if kind == "ring" then
			local center = resolve(item.center, pose, drop, true)
			if center and type(item.radius) == "number" then
				draw:Ring(center, item.radius, color)
				if type(item.label) == "string" then
					draw:Label(center + Vector3.new(item.radius, 0.6, 0), item.label, color)
				end
			end
		elseif kind == "cone" then
			local origin = resolve(item.origin, pose, drop, true)
			local forward = if typeof(item.forward) == "Vector3" then item.forward elseif pose then pose.LookVector else nil
			if origin and forward and type(item.range) == "number" and type(item.angle) == "number" then
				draw:Cone(origin, forward, item.range, item.angle, color)
			end
		elseif kind == "line" then
			local from = resolve(item.from, pose, drop, false)
			local to = resolve(item.to, pose, drop, false)
			if from and to then
				draw:Line(from, to, color)
			end
		elseif kind == "path" and type(item.points) == "table" then
			draw:Path(item.points, color, if type(item.current) == "number" then item.current else nil)
		elseif kind == "point" and typeof(item.position) == "Vector3" then
			draw:Point(item.position, color)
			if type(item.label) == "string" then
				draw:Label(item.position + LABEL_LIFT, item.label, color)
			end
		end
	end
	draw:End()
end

local function refreshSummary()
	local gui = summary
	local label = summaryText
	local data = frame
	if not gui or not label or not data then
		return
	end
	local root = joeRoot()
	gui.Adornee = root :: any
	gui.Enabled = root ~= nil

	local sections: { [number]: { string } } = {}
	for _, item in (if type(data.items) == "table" then data.items else {}) :: { any } do
		if type(item) ~= "table" or item.kind ~= "text" or type(item.text) ~= "string" then
			continue
		end
		local layer = layerOf(item)
		if not layer then
			continue
		end
		local lines = sections[item.layer]
		if not lines then
			lines = {}
			sections[item.layer] = lines
		end
		local color = colorOf(item.color, colorOf(layer.color, WHITE))
		table.insert(lines, `<font color="#{color:ToHex()}">  {escape(item.text)}</font>`)
	end

	local out: { string } = {}
	for index, layer in (if type(data.layers) == "table" then data.layers else {}) :: { any } do
		local lines = sections[index]
		if lines then
			local color = colorOf(layer.color, WHITE)
			table.insert(out, `<b><font color="#{color:ToHex()}">{escape(tostring(layer.name))}</font></b>`)
			table.move(lines, 1, #lines, #out + 1, out)
		end
	end
	label.Text = table.concat(out, "\n")
end

local function newTag(): Tag
	local gui = Instance.new("BillboardGui")
	gui.Name = "JoeDebugTag"
	gui.Size = TAG_SIZE
	gui.StudsOffsetWorldSpace = TAG_OFFSET
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false

	local text = Instance.new("TextLabel")
	text.Size = UDim2.new(1, 0, 1, -6)
	text.BackgroundTransparency = 0.4
	text.BackgroundColor3 = INK
	text.Font = FONT
	text.TextSize = 13
	text.TextColor3 = WHITE
	text.TextStrokeTransparency = 0.4
	text.Parent = gui

	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 5)
	bar.Position = UDim2.new(0, 0, 1, -5)
	bar.BackgroundColor3 = INK
	bar.BorderSizePixel = 0
	bar.Parent = gui

	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BorderSizePixel = 0
	fill.Parent = bar

	gui.Parent = player:WaitForChild("PlayerGui")
	return { gui = gui, text = text, fill = fill }
end

local function refreshTags()
	local data = frame
	local merged: { [number]: { lines: { string }, color: Color3, fill: number? } } = {}
	for _, item in (if data and type(data.items) == "table" then data.items else {}) :: { any } do
		if type(item) ~= "table" or item.kind ~= "tag" or type(item.userId) ~= "number" then
			continue
		end
		local layer = layerOf(item)
		if not layer then
			continue
		end
		local entry = merged[item.userId]
		if not entry then
			entry = { lines = {}, color = WHITE, fill = nil }
			merged[item.userId] = entry
		end
		table.insert(entry.lines, tostring(item.text))
		entry.color = colorOf(item.color, entry.color)
		if type(item.fill) == "number" then
			entry.fill = math.max(entry.fill or 0, item.fill)
		end
	end

	for userId, entry in merged do
		local target = Players:GetPlayerByUserId(userId)
		local character = target and target.Character
		local head = character and character:FindFirstChild("Head")
		if not head or not head:IsA("BasePart") then
			continue
		end
		local existing = tags[userId]
		local tag: Tag = if existing and existing.gui.Parent then existing else newTag()
		tags[userId] = tag
		tag.gui.Adornee = head
		tag.text.Text = table.concat(entry.lines, "\n")
		tag.text.TextColor3 = entry.color
		tag.fill.BackgroundColor3 = entry.color
		tag.fill.Size = UDim2.fromScale(entry.fill or 0, 1)
	end
	for userId, tag in tags do
		if not merged[userId] then
			tag.gui:Destroy()
			tags[userId] = nil
		end
	end
end

local function refreshLayerButtons()
	local list = layerList
	local data = frame
	if not list or not data or type(data.layers) ~= "table" then
		return
	end
	local names: { string } = {}
	for _, layer in data.layers do
		table.insert(names, tostring(layer.name))
	end
	local signature = table.concat(names, "|")
	if signature == layerSignature then
		return
	end
	layerSignature = signature

	for _, child in list:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	for order, layer in data.layers do
		local name = tostring(layer.name)
		local color = colorOf(layer.color, WHITE)
		local button = Instance.new("TextButton")
		button.Name = name
		button.LayoutOrder = order
		button.Size = UDim2.new(1, 0, 0, 22)
		button.BackgroundTransparency = 1
		button.Font = FONT
		button.TextSize = 14
		button.TextXAlignment = Enum.TextXAlignment.Left
		local function paint()
			local shown = not hiddenLayers[name]
			button.Text = (if shown then "[x] " else "[ ] ") .. name
			button.TextColor3 = if shown then color else OFF_COLOR
		end
		paint()
		button.Activated:Connect(function()
			if hiddenLayers[name] then
				hiddenLayers[name] = nil
			else
				hiddenLayers[name] = true
			end
			paint()
			refreshSummary()
			refreshTags()
		end)
		button.Parent = list
	end
end

local function buildPanel()
	local gui = Instance.new("ScreenGui")
	gui.Name = "JoeDebug"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 9998

	local panel = Instance.new("Frame")
	panel.AnchorPoint = Vector2.new(1, 0)
	panel.Position = UDim2.new(1, -10, 0, 90)
	panel.Size = UDim2.fromOffset(PANEL_WIDTH, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.BackgroundColor3 = INK
	panel.BackgroundTransparency = 0.2
	panel.Parent = gui

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 6)
	padding.PaddingBottom = UDim.new(0, 6)
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 2)
	layout.Parent = panel

	local title = Instance.new("TextLabel")
	title.LayoutOrder = -2
	title.Size = UDim2.new(1, 0, 0, 22)
	title.BackgroundTransparency = 1
	title.Font = FONT
	title.TextSize = 15
	title.TextColor3 = WHITE
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = "JOE DEBUG  [F7]"
	title.Parent = panel

	local notice = Instance.new("TextLabel")
	notice.LayoutOrder = -1
	notice.Size = UDim2.new(1, 0, 0, 0)
	notice.AutomaticSize = Enum.AutomaticSize.Y
	notice.BackgroundTransparency = 1
	notice.Font = FONT
	notice.TextSize = 13
	notice.TextWrapped = true
	notice.TextColor3 = Color3.fromRGB(255, 170, 80)
	notice.TextXAlignment = Enum.TextXAlignment.Left
	notice.Visible = false
	notice.Parent = panel

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "JoeDebugSummary"
	billboard.Size = SUMMARY_SIZE
	billboard.StudsOffsetWorldSpace = SUMMARY_OFFSET
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = 100000
	billboard.ResetOnSpawn = false

	local text = Instance.new("TextLabel")
	text.AnchorPoint = Vector2.new(0.5, 1)
	text.Position = UDim2.fromScale(0.5, 1)
	text.Size = UDim2.fromScale(1, 0)
	text.AutomaticSize = Enum.AutomaticSize.Y
	text.BackgroundColor3 = INK
	text.BackgroundTransparency = 0.35
	text.Font = FONT
	text.TextSize = 14
	text.RichText = true
	text.TextWrapped = true
	text.TextColor3 = WHITE
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Top
	text.Parent = billboard

	local playerGui = player:WaitForChild("PlayerGui")
	gui.Parent = playerGui
	billboard.Parent = playerGui

	screen = gui
	layerList = panel
	noticeLabel = notice
	summary = billboard
	summaryText = text
	layerSignature = ""
end

local function activate()
	if renderConnection then
		return
	end
	buildPanel()
	renderConnection = RunService.RenderStepped:Connect(render)
end

local function deactivate()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	frame = nil
	draw:Destroy()
	for userId, tag in tags do
		tag.gui:Destroy()
		tags[userId] = nil
	end
	if screen then
		screen:Destroy()
		screen = nil
	end
	if summary then
		summary:Destroy()
		summary = nil
	end
	layerList, noticeLabel, summaryText = nil, nil, nil
end

function JoeDebugController:Init() end

function JoeDebugController:Start()
	JoeDebug.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		if data.enabled ~= true then
			deactivate()
			return
		end
		activate()
		frame = data
		if noticeLabel then
			noticeLabel.Visible = type(data.notice) == "string"
			noticeLabel.Text = if type(data.notice) == "string" then data.notice else ""
		end
		refreshLayerButtons()
		refreshSummary()
		refreshTags()
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.KeyCode ~= TOGGLE_KEY or not isAdmin() then
			return
		end
		AdminCommand:Fire({ text = "/joedebug" })
	end)
end

return JoeDebugController
