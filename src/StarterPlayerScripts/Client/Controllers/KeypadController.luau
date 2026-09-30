--!strict
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local WorldLabel = require(ReplicatedStorage.Shared.Util.WorldLabel)

local SubmitCode = Packet("SubmitCode")
local ObjectiveResult = Packet("ObjectiveResult")

local PROMPT_NAME = "ObjectivePrompt"
local MAX_DIGITS = 8
local KEY_COLOR = Color3.fromRGB(45, 50, 65)
local ENTER_COLOR = Color3.fromRGB(60, 130, 90)
local CLEAR_COLOR = Color3.fromRGB(130, 60, 60)
-- Walking this far from the keypad closes it; the server would reject the answer anyway.
local CLOSE_DISTANCE = 16
local INPUT_ACTION = "KeypadInput"
-- Above the hotbar's number-key binding, so typing a code does not also swap the held item.
local INPUT_PRIORITY = Enum.ContextActionPriority.High.Value + 100
local DIGIT_NAMES = { "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" }

local keyToInput: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.Return] = "OK",
	[Enum.KeyCode.KeypadEnter] = "OK",
	[Enum.KeyCode.Backspace] = "Back",
	[Enum.KeyCode.Escape] = "Close",
}
for index, name in DIGIT_NAMES do
	keyToInput[(Enum.KeyCode :: any)[name]] = tostring(index - 1)
	keyToInput[(Enum.KeyCode :: any)["Keypad" .. name]] = tostring(index - 1)
end

local KeypadController = {}

local player = Players.LocalPlayer
local panel: Frame? = nil
local display: TextLabel? = nil
local objectiveId: string? = nil
local anchor: BasePart? = nil
local entry = ""

local function paint()
	if display then
		display.Text = if entry == "" then "_ _ _" else entry
	end
end

local function close()
	objectiveId = nil
	anchor = nil
	entry = ""
	ContextActionService:UnbindAction(INPUT_ACTION)
	if panel then
		panel.Visible = false
	end
end

local function press(key: string)
	if key == "Close" then
		close()
		return
	elseif key == "Back" then
		entry = string.sub(entry, 1, -2)
	elseif key == "C" then
		entry = ""
	elseif key == "OK" then
		if objectiveId and entry ~= "" then
			SubmitCode:Fire({ objectiveId = objectiveId, code = entry })
		end
		entry = ""
	elseif #entry < MAX_DIGITS then
		entry ..= key
	end
	paint()
end

local function open(prompt: ProximityPrompt)
	local id = prompt:GetAttribute("ObjectiveId")
	local parent = prompt.Parent
	if type(id) ~= "string" or not panel or not parent or not parent:IsA("BasePart") then
		return
	end
	objectiveId = id
	anchor = parent
	entry = ""
	paint()
	panel.Visible = true

	local keys = {}
	for keyCode in keyToInput do
		table.insert(keys, keyCode)
	end
	ContextActionService:BindActionAtPriority(INPUT_ACTION, function(_, state: Enum.UserInputState, input: InputObject)
		if state == Enum.UserInputState.Begin then
			local key = keyToInput[input.KeyCode]
			if key then
				press(key)
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, INPUT_PRIORITY, table.unpack(keys))
end

local function build()
	local screen = Instance.new("ScreenGui")
	screen.Name = "Keypad"
	screen.ResetOnSpawn = false
	screen.DisplayOrder = 20

	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromOffset(240, 330)
	frame.BackgroundColor3 = WorldLabel.Ink
	frame.BackgroundTransparency = 0.05
	frame.Visible = false
	frame.Parent = screen
	Instance.new("UICorner").Parent = frame

	local screenLabel = Instance.new("TextLabel")
	screenLabel.Position = UDim2.fromOffset(12, 12)
	screenLabel.Size = UDim2.new(1, -24, 0, 44)
	screenLabel.BackgroundColor3 = Color3.fromRGB(20, 40, 25)
	screenLabel.TextColor3 = WorldLabel.Good
	screenLabel.Font = Enum.Font.Code
	screenLabel.TextScaled = true
	screenLabel.Parent = frame
	Instance.new("UICorner").Parent = screenLabel
	display = screenLabel

	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.Position = UDim2.fromOffset(12, 64)
	grid.Size = UDim2.new(1, -24, 1, -110)
	grid.Parent = frame
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(1 / 3, -6, 0.25, -6)
	layout.CellPadding = UDim2.fromOffset(6, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	for order, key in { "1", "2", "3", "4", "5", "6", "7", "8", "9", "C", "0", "OK" } do
		local button = Instance.new("TextButton")
		button.LayoutOrder = order
		button.Text = key
		button.Font = WorldLabel.Font
		button.TextScaled = true
		button.TextColor3 = WorldLabel.Face
		button.BackgroundColor3 = if key == "OK" then ENTER_COLOR elseif key == "C" then CLEAR_COLOR else KEY_COLOR
		button.Parent = grid
		Instance.new("UICorner").Parent = button
		button.Activated:Connect(function()
			press(key)
		end)
	end

	local closeButton = Instance.new("TextButton")
	closeButton.AnchorPoint = Vector2.new(0.5, 1)
	closeButton.Position = UDim2.new(0.5, 0, 1, -10)
	closeButton.Size = UDim2.new(1, -24, 0, 30)
	closeButton.Text = "Close"
	closeButton.Font = WorldLabel.Font
	closeButton.TextScaled = true
	closeButton.TextColor3 = WorldLabel.Face
	closeButton.BackgroundColor3 = KEY_COLOR
	closeButton.Parent = frame
	Instance.new("UICorner").Parent = closeButton
	closeButton.Activated:Connect(close)

	panel = frame
	screen.Parent = player:WaitForChild("PlayerGui")
end

function KeypadController:Init() end

function KeypadController:Start()
	build()

	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt.Name == PROMPT_NAME and prompt:GetAttribute("ObjectiveKind") == "Code" then
			open(prompt)
		end
	end)

	ObjectiveResult.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and data.ok == true and data.objectiveId == objectiveId then
			close()
		end
	end)

	task.spawn(function()
		while true do
			task.wait(0.5)
			local target = anchor
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if target and root and root:IsA("BasePart") and (root.Position - target.Position).Magnitude > CLOSE_DISTANCE then
				close()
			end
		end
	end)
end

return KeypadController
