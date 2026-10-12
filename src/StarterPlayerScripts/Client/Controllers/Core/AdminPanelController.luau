--!strict
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local SceneryConfig = require(ReplicatedStorage.Shared.Config.SceneryConfig)
local LobbyPanels = require(script.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))

local AdminCommandPacket = Packet("AdminCommand", Packet.Any)

local player = Players.LocalPlayer

local AdminPanelController = {}

-- Only decides whether to SHOW the panel; CommandService.isAdmin re-checks every command. Keep the two in sync.
local function isAdmin(): boolean
	local admins = GameConfig.Admins or {}
	if RunService:IsStudio() and admins.AllowInStudio then return true end
	for _, id in ipairs(admins.UserIds or {}) do
		if player.UserId == id then return true end
	end
	for _, name in ipairs(admins.Names or {}) do
		if player.Name == name then return true end
	end
	return false
end

local function run(cmd: string)
	pcall(function() AdminCommandPacket:Fire({ text = cmd }) end)
end

local GREEN = Color3.fromRGB(56, 168, 86)
local PURPLE = Color3.fromRGB(135, 86, 220)
local ORANGE = Color3.fromRGB(220, 140, 40)
local RED = Color3.fromRGB(200, 60, 60)
local BLUE = Color3.fromRGB(60, 120, 210)

local ITEMS = {
	{ kind = "header", text = "CURRENCY" },
	{ kind = "cmd", text = "💰  +1K",   cmd = "/currency 1000",   color = GREEN },
	{ kind = "cmd", text = "💰  +10K",  cmd = "/currency 10000",  color = GREEN },
	{ kind = "cmd", text = "💰  +100K", cmd = "/currency 100000", color = GREEN },

	{ kind = "header", text = "INVENTORY" },
	{ kind = "cmd", text = "🎁  +1 Every Item", cmd = "/item all 1", color = PURPLE },
	{ kind = "cmd", text = "🔑  +10 Keys",      cmd = "/keys 10",    color = PURPLE },
	{ kind = "cmd", text = "⚡  +10 Min Boost",  cmd = "/boost 10",   color = PURPLE },
	{ kind = "cmd", text = "🧹  Clear Items",    cmd = "/clearitems", color = PURPLE },
	{ kind = "cmd", text = "🎰  Starter Rolls",  cmd = "/starter",    color = PURPLE },

	{ kind = "header", text = "PARTY (SIMULATED)" },
	{ kind = "cmd", text = "👥  +3 Lobby Players", cmd = "/party fake 3", color = BLUE },
	{ kind = "cmd", text = "🎉  Fill My Party",     cmd = "/party fill",   color = BLUE },
	{ kind = "cmd", text = "📨  Get An Invite",     cmd = "/party invite", color = BLUE },
	{ kind = "cmd", text = "🧹  Clear Simulated",   cmd = "/party clear",  color = BLUE },

	{ kind = "header", text = "LOOT BOXES (POLICY)" },
	{ kind = "cmd", text = "🎁  Crates ON (allowed)",     cmd = "/lootbox on",   color = GREEN },
	{ kind = "cmd", text = "🚫  Crates OFF (restricted)", cmd = "/lootbox off",  color = RED },
	{ kind = "cmd", text = "🌐  Crates AUTO (policy)",    cmd = "/lootbox auto", color = BLUE },

	{ kind = "header", text = "DAILY REWARDS" },
	{ kind = "cmd", text = "⏩  Skip Daily Cooldown", cmd = "/skipdaily",  color = ORANGE },
	{ kind = "cmd", text = "🔁  Reset Daily Streak",  cmd = "/resetdaily", color = ORANGE },

	{ kind = "header", text = "MAP" },
	{ kind = "cmd", text = "📜  List Maps", cmd = "/maps", color = BLUE },
	{ kind = "cmd", text = "🎲  Random", cmd = "/map random", color = BLUE },
}
for _, name in SceneryConfig.Rotation do
	table.insert(ITEMS, { kind = "cmd", text = "🗺  " .. name, cmd = "/map " .. name, color = BLUE })
end
table.insert(ITEMS, { kind = "header", text = "DANGER" })
table.insert(ITEMS, { kind = "cmd", text = "♻  RESET DATA (kick)", cmd = "/reset", color = RED, confirm = true })

local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end

local function build(playerGui: Instance)
	local sg = Instance.new("ScreenGui")
	sg.Name = "AdminPanel"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = true
	sg.DisplayOrder = 9999
	sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	sg.Parent = playerGui

	local toggle = Instance.new("TextButton")
	toggle.Name = "Toggle"
	toggle.Size = UDim2.fromOffset(104, 30)
	toggle.Position = UDim2.fromOffset(8, 80)
	toggle.BackgroundColor3 = Color3.fromRGB(24, 26, 34)
	toggle.Text = "🛠 ADMIN"
	toggle.Font = Enum.Font.GothamBold
	toggle.TextSize = 14
	toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
	toggle.AutoButtonColor = true
	toggle.Parent = sg
	corner(toggle, 6)
	local ts = Instance.new("UIStroke")
	ts.Color = Color3.fromRGB(80, 90, 120)
	ts.Thickness = 1
	ts.Parent = toggle

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.Size = UDim2.fromOffset(250, 400)
	frame.Position = UDim2.fromOffset(8, 116)
	frame.BackgroundColor3 = Color3.fromRGB(18, 20, 28)
	frame.BackgroundTransparency = 0.05
	frame.Visible = false
	frame.Parent = sg
	corner(frame, 10)
	local fs = Instance.new("UIStroke")
	fs.Color = Color3.fromRGB(70, 80, 110)
	fs.Thickness = 1.5
	fs.Parent = frame

	-- The toggle sits in Roblox's top bar, just right of its menu buttons, so it never covers a panel's title.
	local function dock()
		local bar = GuiService.TopbarInset
		local top = bar.Min.Y + math.max(0, (bar.Height - toggle.Size.Y.Offset) / 2)
		toggle.Position = UDim2.fromOffset(bar.Min.X + 8, top)
		frame.Position = UDim2.fromOffset(bar.Min.X + 8, bar.Max.Y + 6)
	end
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(dock)
	dock()
	-- A full-screen panel uses the top bar's band; RightShift still opens the admin panel there.
	LobbyPanels.Changed:Connect(function(name: string?)
		toggle.Visible = not LobbyPanels.IsFullScreen(name)
	end)

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -16, 0, 28)
	title.Position = UDim2.fromOffset(8, 6)
	title.BackgroundTransparency = 1
	title.Text = "🛠  ADMIN PANEL"
	title.Font = Enum.Font.GothamBold
	title.TextSize = 16
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.Parent = frame

	local scroll = Instance.new("ScrollingFrame")
	scroll.Size = UDim2.new(1, -12, 1, -42)
	scroll.Position = UDim2.fromOffset(6, 36)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 4
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 5)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local order = 0
	for _, item in ipairs(ITEMS) do
		order += 1
		if item.kind == "header" then
			local h = Instance.new("TextLabel")
			h.Size = UDim2.new(1, -8, 0, 18)
			h.BackgroundTransparency = 1
			h.Text = item.text
			h.Font = Enum.Font.GothamBold
			h.TextSize = 11
			h.TextXAlignment = Enum.TextXAlignment.Left
			h.TextColor3 = Color3.fromRGB(150, 160, 190)
			h.LayoutOrder = order
			h.Parent = scroll
		else
			local b = Instance.new("TextButton")
			b.Size = UDim2.new(1, -8, 0, 34)
			b.BackgroundColor3 = item.color
			b.Text = item.text
			b.Font = Enum.Font.GothamMedium
			b.TextSize = 14
			b.TextColor3 = Color3.fromRGB(255, 255, 255)
			b.AutoButtonColor = true
			b.LayoutOrder = order
			b.Parent = scroll
			corner(b, 6)

			local baseText = item.text
			local armed = false
			b.Activated:Connect(function()
				if item.confirm and not armed then
					armed = true
					b.Text = "⚠ TAP AGAIN TO CONFIRM"
					task.delay(3, function()
						if armed then armed = false; b.Text = baseText end
					end)
					return
				end
				armed = false
				b.Text = baseText
				run(item.cmd)
			end)
		end
	end

	local function setOpen(open: boolean)
		frame.Visible = open
		toggle.Text = open and "🛠 CLOSE" or "🛠 ADMIN"
	end
	toggle.Activated:Connect(function() setOpen(not frame.Visible) end)

	-- No button on screen: it crowded the top bar. RightShift opens the panel; chat commands work everywhere.
	toggle.Visible = false
	player:GetAttributeChangedSignal("InMatch"):Connect(function()
		if player:GetAttribute("InMatch") == true then
			setOpen(false)
		end
	end)

	UserInputService.InputBegan:Connect(function(input, gpe)
		if gpe then return end
		if input.KeyCode == Enum.KeyCode.RightShift then
			setOpen(not frame.Visible)
		end
	end)
end

function AdminPanelController:Init() end

function AdminPanelController:Start()
	if not isAdmin() then return end
	local playerGui = player:WaitForChild("PlayerGui", 30)
	if not playerGui then return end
	pcall(function() build(playerGui) end)
end

return AdminPanelController
