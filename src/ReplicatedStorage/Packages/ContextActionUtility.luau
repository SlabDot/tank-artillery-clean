--[[

████████████████████████████████████████████████████████████╗
╚═══════════════════════════════════════════════════════════╝

 ██████╗ ██████╗ ███╗   ██╗████████╗███████╗██╗  ██╗████████╗
██╔════╝██╔═══██╗████╗  ██║╚══██╔══╝██╔════╝╚██╗██╔╝╚══██╔══╝
██║     ██║   ██║██╔██╗ ██║   ██║   █████╗   ╚███╔╝    ██║   
██║     ██║   ██║██║╚██╗██║   ██║   ██╔══╝   ██╔██╗    ██║   
╚██████╗╚██████╔╝██║ ╚████║   ██║   ███████╗██╔╝ ██╗   ██║   
 ╚═════╝ ╚═════╝ ╚═╝  ╚═══╝   ╚═╝   ╚══════╝╚═╝  ╚═╝   ╚═╝   
                                                             
        █████╗  ██████╗████████╗██╗ ██████╗ ███╗   ██╗              
       ██╔══██╗██╔════╝╚══██╔══╝██║██╔═══██╗████╗  ██║              
       ███████║██║        ██║   ██║██║   ██║██╔██╗ ██║              
       ██╔══██║██║        ██║   ██║██║   ██║██║╚██╗██║              
       ██║  ██║╚██████╗   ██║   ██║╚██████╔╝██║ ╚████║              
       ╚═╝  ╚═╝ ╚═════╝   ╚═╝   ╚═╝ ╚═════╝ ╚═╝  ╚═══╝              
                                                             
     ██╗   ██╗████████╗██╗██╗     ██╗████████╗██╗   ██╗           
     ██║   ██║╚══██╔══╝██║██║     ██║╚══██╔══╝╚██╗ ██╔╝           
     ██║   ██║   ██║   ██║██║     ██║   ██║    ╚████╔╝            
     ██║   ██║   ██║   ██║██║     ██║   ██║     ╚██╔╝             
     ╚██████╔╝   ██║   ██║███████╗██║   ██║      ██║              
      ╚═════╝    ╚═╝   ╚═╝╚══════╝╚═╝   ╚═╝      ╚═╝                


████████████████████████████████████████████████████████████╗
╚═══════════════════════════════════════════════════════════╝
 
▪ 𝐂𝐨𝐧𝐭𝐞𝐱𝐭𝐀𝐜𝐭𝐢𝐨𝐧𝐔𝐭𝐢𝐥𝐢𝐭𝐲 𝐀𝐏𝐈
	▪ Properties
		▪ bool Archivable
		▪ string ClassName
		▪ string Name
		▪ Instance Parent
	▪ Functions
		▪ BindAction(string actionName, Function functionToBind, bool createTouchButton, Tuple inputTypes)
		▪ BindActionAtPriority(string actionName, Function functionToBind, bool createTouchButton, int priorityLevel, Tuple inputTypes)
		▪ UnbindAction(String actionName)
		▪ DisableAction(string actionName)
			▪ Disables action and disconnects events. Works the same as UnbindAction but the button stays.
			▪ DisableAction is a bit wonky right now.
		▪ SetTitle(string actionName, string title)
		▪ SetImage(string actionName, string image)
		▪ SetPressedColor(string actionName, Color3 color)
			▪ Sets the pressed color of the button.
		▪ SetReleasedColor(string actionName, Color3 color)
			▪ Sets the released color of the button.
		▪ GetButton(string actionName)
		▪ MakeButtonRound(actionName, amount)
			▪ Changes the shape and interaction area of the button.
		▪ MakeButtonSquare(actionName)
			▪ Changes the shape and interaction area of the button.
	▪ Events
		▪ LocalToolEquipped(Instance toolEquipped)
		▪ LocalToolUnequipped(Instance toolUnequipped)


████████████████████████████████████████████████████████████╗
╚═══════════════════════════════════════════════════════════╝

▪ 𝐈𝐧𝐟𝐨𝐫𝐦𝐚𝐭𝐢𝐨𝐧

	▪ Written by PseudoPerson
		▪ https://www.roblox.com/users/1735621911/profile
	▪ CC BY License (https://creativecommons.org/licenses/by/4.0)
		▪ Summary: Do what ever you want with the module as long as credit is in the code :)
	▪ Developer Forum Post: https://devforum.roblox.com/t/easy-mobile-buttons-contextactionutility/804219
	▪ Cancel UserInputState may not always fire. This is untested.


████████████████████████████████████████████████████████████╗
╚═══════════════════════════════════════════════════════════╝

▪ 𝐕𝐞𝐫𝐬𝐢𝐨𝐧

	▪ v.0.20.10.3


████████████████████████████████████████████████████████████╗
╚═══════════════════════════════════════════════════════════╝

▪ 𝐑𝐞𝐬𝐨𝐮𝐫𝐜𝐞𝐬

	▪ Buttons
		▪ Default Button:   rbxassetid://5713982324
		▪ Read Button:      rbxassetid://5743592925
		▪ Attack Button:    rbxassetid://5743593320
		▪ Target Button:    rbxassetid://5743593654
		▪ Hamburger Button: rbxassetid://5743594013
		▪ ! Button:         rbxassetid://5754149564
		▪ ? Button:         rbxassetid://5754150372
		▪ ... Button:       rbxassetid://5754151192
		▪ - Button:         rbxassetid://5754152113
		▪ + Button:         rbxassetid://5754152510
		▪ Cancel Button:    rbxassetid://5754151652
		▪ Speech Button:    rbxassetid://5754152998
		▪ Star Button:      rbxassetid://5754153324
		▪ Sword Button:     rbxassetid://5754154247
		▪ Sun Button:       rbxassetid://5754154839
	▪ Developer Forum Post With Vector Images
		▪ https://devforum.roblox.com/t/easy-mobile-buttons-contextactionutility/804219


████████████████████████████████████████████████████████████╗
╚═══════════════════════════════════════════════════════════╝

]]


-- changed by force for UltimateMovementSystem
local ContextActionUtility: any = {}

local ContextActionService: ContextActionService = game:GetService("ContextActionService")
local UserInputService: UserInputService = game:GetService("UserInputService")
local GuiService: GuiService = game:GetService("GuiService")

local Players: Players = game:GetService("Players")

local Player: Player = Players.LocalPlayer
local PlayerGui: PlayerGui = Player:WaitForChild("PlayerGui")
local TouchGui
local TouchControlFrame
local JumpButton

local isMobile: boolean = UserInputService.TouchEnabled
if isMobile then
	TouchGui = PlayerGui:WaitForChild("TouchGui", 5)
	if TouchGui then
		TouchControlFrame = TouchGui:WaitForChild("TouchControlFrame", 3)
		if TouchControlFrame then
			JumpButton = TouchControlFrame:WaitForChild("JumpButton", 3)
			if JumpButton then
				JumpButton.Visible = true
			end
		end
	end
end

ContextActionUtility.Archivable = ContextActionService.Archivable
ContextActionUtility.ClassName = ContextActionService.ClassName
ContextActionUtility.Name = ContextActionService.Name
ContextActionUtility.Parent = ContextActionService.Parent
ContextActionUtility.LocalToolEquipped = ContextActionService.LocalToolEquipped
ContextActionUtility.LocalToolUnequipped = ContextActionService.LocalToolUnequipped

local Buttons = {}


--⚫ This can be changed. The indexes are the fill priority (1 being the highest priority).
--1.1x
local ButtonPositions = {
	[1] = UDim2.new(-0.4169, 0, 0.715, 0);
	[2] = UDim2.new(-0.165, 0, -0.165, 0);
	[3] = UDim2.new(0.715, 0, -0.4169, 0);
	[4] = UDim2.new(-1.1077, 0, -0.0396, 0);
	[5] = UDim2.new(-0.858, 0, -0.858, 0);
	[6] = UDim2.new(-0.0396, 0, -1.1077, 0);
}

local function GetNextSlot()
	local takenSlots: table = {}
	for actionName, buttonData in pairs(Buttons) do takenSlots[buttonData.Slot] = true end
	for i = 1, #ButtonPositions do
		if not takenSlots[i] then
			return i
		end
	end
	return nil
end

local function UpdateButtonVisualState(actionName: string)
	local data: table = Buttons[actionName]
	if not data or not data.Button then return end
	local button: GuiObject = data.Button
	local isPressed: boolean = false

	if data.IsToggle then
		isPressed = data.ToggleState or false
	else
		isPressed = false
	end

	if isPressed then
		button.ImageColor3 = button.BorderColor3
		local title: TextLabel = button:FindFirstChild("title")
		if title then
			title.TextColor3 = button.BorderColor3
		end
	else
		button.ImageColor3 = button.BackgroundColor3
		local title: TextLabel = button:FindFirstChild("title")
		if title then
			title.TextColor3 = button.BackgroundColor3
		end
	end
	button.Visible = true
end

local function ConnectButton(actionName: string, functionToBind: GuiButton)
	local data: table = Buttons[actionName]
	local button: GuiObject = data.Button
	local connections: table = data.Connections or {}

	local function inputBeganHandler(inputObject: InputObject)
		if data.IsToggle then
			data.ToggleState = not (data.ToggleState or false)
			UpdateButtonVisualState(actionName)
			functionToBind(actionName, Enum.UserInputState.Begin, inputObject)
		else
			functionToBind(actionName, Enum.UserInputState.Begin, inputObject)
			button.ImageColor3 = button.BorderColor3
			local title: TextLabel = button:FindFirstChild("title")
			if title then
				title.TextColor3 = button.BorderColor3
			end
		end
		button.Visible = true
	end
	connections.Begin = button.InputBegan:Connect(inputBeganHandler)
	local function inputChangedHandler(inputObject: InputObject)
		if not data.IsToggle then
			functionToBind(actionName, Enum.UserInputState.Change, inputObject)
		end
		button.Visible = true
	end
	connections.Changed = button.InputChanged:Connect(inputChangedHandler)
	local function inputEndedHandler(inputObject)
		if data.IsToggle then return else
			functionToBind(actionName, Enum.UserInputState.End, inputObject)
			button.ImageColor3 = button.BackgroundColor3
			local title = button:FindFirstChild("title")
			if title then
				title.TextColor3 = button.BackgroundColor3
			end
		end
		button.Visible = true
	end
	connections.End = button.InputEnded:Connect(inputEndedHandler)
	local function mouseLeaveHandler()
		if data.IsToggle then
			UpdateButtonVisualState(actionName)
		else
			button.ImageColor3 = button.BackgroundColor3
			local title: TextLabel = button:FindFirstChild("title")
			if title then
				title.TextColor3 = button.BackgroundColor3
			end
		end
		button.Visible = true
	end
	connections.MouseLeave = button.MouseLeave:Connect(mouseLeaveHandler)
end

local function DisconnectButton(actionName: string)
	local data: table = Buttons[actionName]
	if not data.Connections then return end
	for i, p in pairs(data.Connections) do
		if p then
			p:Disconnect()
		end
	end
	data.Connections = {}
end

local function newDefaultButton(actionName: string, slot: number)
	local newButton: GuiObject = nil
	newButton = Instance.new("ImageButton")
	newButton.Name = actionName.."Button"
	newButton.BackgroundTransparency = 1
	newButton.Size = UDim2.new(0.8, 0, 0.8, 0)
	newButton.Image = "rbxassetid://5713982324"
	newButton.ImageTransparency = 0.5
	newButton.AnchorPoint = Vector2.new(0.5, 0.5)
	newButton.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	newButton.BorderColor3 = Color3.fromRGB(125, 125, 125)
	newButton.Visible = true
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = newButton
	newButton.Position = ButtonPositions[slot]
	return newButton
end

local function BindButton(actionName: string, functionToBind: GuiButton)
	local data: table = Buttons[actionName]
	local button
	local slot
	if data then
		if data.Connections then
			DisconnectButton(actionName)
		end
		if data.Slot then
			slot = data.Slot
		else
			slot = GetNextSlot()
		end
		if data.Button then
			button = data.Button
			button.ImageColor3 = button.BackgroundColor3
			local title: TextLabel = button:FindFirstChild("title")
			if title then
				title.TextColor3 = button.BackgroundColor3
			end
			button.Visible = true
		else
			button = newDefaultButton(actionName, slot)
		end
	else
		slot = GetNextSlot()
		button = newDefaultButton(actionName, slot)
	end
	if JumpButton then
		button.Parent = JumpButton
		button.Visible = true
	else
		button:Destroy()
		return
	end
	local isToggle: boolean = data and data.IsToggle or false
	local toggleState: boolean = data and data.ToggleState or false

	Buttons[actionName] = {
		["Name"] = actionName, 
		["Button"] = button, 
		["Slot"] = slot, 
		["Connections"] = {},
		["IsToggle"] = isToggle,
		["ToggleState"] = toggleState
	}
	ConnectButton(actionName, functionToBind)

	if isToggle then
		UpdateButtonVisualState(actionName)
	end

	button.Visible = true
end

local function UnbindButton(actionName: string)
	local data: table = Buttons[actionName]
	if not data then return end
	DisconnectButton(actionName)
	if data.Button then
		data.Button:Destroy()
	end
	Buttons[actionName] = nil
end

local function DisableButton(actionName: string)
	local data: table = Buttons[actionName]
	if not data then return end
	DisconnectButton(actionName)

	local button: GuiObject = data.Button
	local title: TextLabel = button:FindFirstChild("title")
	button.ImageColor3 = button.BackgroundColor3
	if title then
		title.TextColor3 = button.BackgroundColor3
	end
	button.Visible = true
end

local function FixDefaultJumpButton()
	if not JumpButton then return end
	local uiCorner = Instance.new("UICorner")
	uiCorner.CornerRadius = UDim.new(0.5, 0)
	uiCorner.Parent = JumpButton

	JumpButton.Visible = true

	local connection: RBXScriptConnection = nil
	connection = JumpButton:GetPropertyChangedSignal("Visible"):Connect(function()
		if not JumpButton.Visible then
			JumpButton.Visible = true
		end
	end)

	task.spawn(function()
		while JumpButton and JumpButton.Parent and connection.Connected do
			if not JumpButton.Visible then
				JumpButton.Visible = true
			end
			task.wait(0.1)
		end
	end)
end

function ContextActionUtility:BindAction(actionName: string, functionToBind: GuiButton, createTouchButton: boolean, ...)
	if JumpButton then JumpButton.Visible = true end
	ContextActionService:BindAction(actionName, functionToBind, false, ...)
	if JumpButton then JumpButton.Visible = true end
	if createTouchButton and isMobile then
		BindButton(actionName, functionToBind)
	end
	if JumpButton then JumpButton.Visible = true end
end

function ContextActionUtility:BindActionAtPriority(actionName: string, functionToBind: GuiButton, createTouchButton: boolean, priorityLevel, ...)
	if JumpButton then JumpButton.Visible = true end
	ContextActionService:BindAction(actionName, functionToBind, false, priorityLevel, ...)
	if JumpButton then JumpButton.Visible = true end
	if createTouchButton and isMobile then
		BindButton(actionName, functionToBind)
	end
	if JumpButton then JumpButton.Visible = true end
end

function ContextActionUtility:UnbindAction(actionName: string)
	if JumpButton then JumpButton.Visible = true end
	ContextActionService:UnbindAction(actionName)
	if JumpButton then JumpButton.Visible = true
	if isMobile then UnbindButton(actionName) end end
	if JumpButton then JumpButton.Visible = true end
end

function ContextActionUtility:DisableAction(actionName, effectList: table)
	ContextActionService:UnbindAction(actionName)
	if isMobile then
		DisableButton(actionName, effectList)
	end
end

function ContextActionUtility:SetTitle(actionName: string, title: string)
	local data: table = Buttons[actionName]
	if not data then return end
	if not title then title = actionName end
	local button: GuiObject = data.Button
	if not button then return end
	local textLabel: TextLabel = button:FindFirstChild("title")
	if not textLabel then
		textLabel = Instance.new("TextLabel")
		textLabel.Name = "title"
		textLabel.AnchorPoint = Vector2.new(0.5, 0.5)
		textLabel.Position = UDim2.new(0.5, 0, 0.5, 0)
		textLabel.BackgroundTransparency = 1
		textLabel.Size = UDim2.new(0.75, 0, 0.45, 0)
		textLabel.Font = Enum.Font.SourceSansBold
		textLabel.TextScaled = true
		textLabel.TextTransparency = 0.5
		textLabel.TextColor3 = Color3.new(255, 255, 255)
		textLabel.TextXAlignment = Enum.TextXAlignment.Center
		textLabel.TextYAlignment = Enum.TextYAlignment.Center
	end
	textLabel.Visible = true
	textLabel.Text = title
	textLabel.Parent = button
	button.Visible = true
end

function ContextActionUtility:SetImage(actionName: string, image: string)
	local data: table = Buttons[actionName]
	if not data then return end
	data.Button.Image = image
	data.Button.Visible = true
end

function ContextActionUtility:SetPressedColor(actionName: string, color: Color3)
	local data: table = Buttons[actionName]
	if not data then return end
	local button: GuiObject = data.Button
	if not button then return end
	button.BorderColor3 = color
	if data.IsToggle then UpdateButtonVisualState(actionName) end
	button.Visible = true
end

function ContextActionUtility:SetReleasedColor(actionName: string , color: Color3)
	local data: table = Buttons[actionName]
	if not data then return end
	local button: GuiObject = data.Button
	if not button then return end
	button.ImageColor3 = color
	button.BackgroundColor3 = color
	local title: TextLabel = button:FindFirstChild("title")
	if title then title.TextColor3 = color end
	if data.IsToggle then UpdateButtonVisualState(actionName) end
	button.Visible = true
end

function ContextActionUtility:SetToggleMode(actionName: string, isToggle: boolean)
	local data: table = Buttons[actionName]
	if not data then return end
	data.IsToggle = isToggle
	if not isToggle then data.ToggleState = false end
	UpdateButtonVisualState(actionName)
	data.Button.Visible = true
end

function ContextActionUtility:SetToggleState(actionName: string, isToggled: boolean)
	local data: table = Buttons[actionName]
	if not data or not data.IsToggle then return end
	data.ToggleState = isToggled
	UpdateButtonVisualState(actionName)
	data.Button.Visible = true
end

function ContextActionUtility:IsToggled(actionName: string)
	local data: table = Buttons[actionName]
	if not data or not data.IsToggle then return false end
	return data.ToggleState or false
end

function ContextActionUtility:MakeButtonSquare(actionName: string)
	local data: table = Buttons[actionName]
	if not data then return end
	local button: GuiObject = data.Button
	if not button then return end
	local corner: UICorner = button:FindFirstChildOfClass("UICorner")
	if corner then corner.CornerRadius = UDim.new(0, 0) end
	button.Visible = true
end

function ContextActionUtility:MakeButtonRound(actionName: string, amount: number)
	local data: table = Buttons[actionName]
	if not data then return end
	local button: GuiObject = data.Button
	if not button then return end
	local corner: UICorner = button:FindFirstChildOfClass("UICorner")
	if not corner then local corner = Instance.new("UICorner", button) end
	if not amount then amount = 0.5 end
	corner.CornerRadius = UDim.new(amount, 0)
	button.Visible = true
end

function ContextActionUtility:GetButton(actionName: string)
	local data: table = Buttons[actionName]
	if not data then return nil end
	if data.Button then data.Button.Visible = true end
	return data.Button
end

function ContextActionUtility:ForceAllButtonsVisible()
	if JumpButton then JumpButton.Visible = true end
	for actionName, data in pairs(Buttons) do
		if data.Button then
			data.Button.Visible = true
		end
	end
end

if isMobile and JumpButton then
	task.spawn(function()
		while task.wait(0.02) do
			if JumpButton and not JumpButton.Visible then
				JumpButton.Visible = true
			end
			for actionName, data in pairs(Buttons) do
				if data.Button and not data.Button.Visible then
					data.Button.Visible = true
				end
			end
		end
	end)
end

FixDefaultJumpButton()

return ContextActionUtility