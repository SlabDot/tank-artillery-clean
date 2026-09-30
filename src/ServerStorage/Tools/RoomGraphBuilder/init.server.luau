--!strict

-- Studio plugin for the room layer that sits over Joe's route network. Install it by
-- right-clicking this Script and choosing "Save as Local Plugin". Scripts in ServerStorage
-- never run in a live game, and the plugin guard below keeps it inert anywhere else.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local Selection = game:GetService("Selection")

if not plugin then
	return
end

local Contract = require(script.Contract)
local Corridors = require(script.Corridors)
local Doors = require(script.Doors)
local Export = require(script.Export)
local Rooms = require(script.Rooms)
local Validate = require(script.Validate)

local BACKGROUND = Color3.fromRGB(46, 46, 46)
local BUTTON = Color3.fromRGB(66, 66, 66)
local HEADING = Color3.fromRGB(150, 190, 235)
local TEXT = Color3.fromRGB(235, 235, 235)
local MAX_PROBLEMS_SHOWN = 8

local pluginHandle: Plugin = plugin

local toolbar = pluginHandle:CreateToolbar("Joe")
local toggleButton = toolbar:CreateButton("Room Graph", "Draw rooms, link doors, export RoomGraph", "")
toggleButton.ClickableWhenViewportHidden = true

local widget = pluginHandle:CreateDockWidgetPluginGui(
	"JoeRoomGraphBuilder",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 300, 520, 260, 360)
)
widget.Title = "Joe Room Graph"

local background = Instance.new("Frame")
background.Size = UDim2.fromScale(1, 1)
background.BackgroundColor3 = BACKGROUND
background.BorderSizePixel = 0
background.Parent = widget

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -16, 0, 120)
status.Position = UDim2.new(0, 8, 1, -128)
status.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
status.BorderSizePixel = 0
status.Font = Enum.Font.Code
status.TextSize = 12
status.TextColor3 = TEXT
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextYAlignment = Enum.TextYAlignment.Top
status.TextWrapped = true
status.Text = "Ready."
status.Parent = background

local list = Instance.new("ScrollingFrame")
list.Size = UDim2.new(1, -16, 1, -144)
list.Position = UDim2.new(0, 8, 0, 8)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 6
list.CanvasSize = UDim2.new()
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.Parent = background

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local order = 0

local function report(message: string)
	status.Text = message
	print("[RoomGraph] " .. message)
end

local function cameraFocus(): CFrame
	local camera = workspace.CurrentCamera
	if not camera then
		return CFrame.new()
	end
	return camera.CFrame + camera.CFrame.LookVector * 30
end

local function selectedRoom(): BasePart?
	for _, instance in Selection:Get() do
		if instance:IsA("BasePart") and CollectionService:HasTag(instance, Contract.RoomTag) then
			return instance
		end
	end
	return nil
end

-- Every mutating action is one undo step, and is cancelled rather than half-applied if it errors.
local function addButton(text: string, recordName: string?, handler: () -> string)
	order += 1
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, -6, 0, 28)
	button.BackgroundColor3 = BUTTON
	button.BorderSizePixel = 0
	button.Font = Enum.Font.SourceSans
	button.TextSize = 14
	button.TextColor3 = TEXT
	button.Text = text
	button.LayoutOrder = order
	button.Parent = list

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = button

	button.Activated:Connect(function()
		local recording = if recordName then ChangeHistoryService:TryBeginRecording(recordName) else nil
		local ok, result = pcall(handler)
		if recording then
			ChangeHistoryService:FinishRecording(
				recording,
				if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
			)
		end
		report(if ok then result else "failed: " .. tostring(result))
	end)
end

local function addHeading(text: string)
	order += 1
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -6, 0, 20)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.SourceSansBold
	label.TextSize = 12
	label.TextColor3 = HEADING
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = string.upper(text)
	label.LayoutOrder = order
	label.Parent = list
end

local function runChecks(): string
	local problems = Validate.Run()
	if #problems == 0 then
		return "clean - no problems found"
	end
	for _, problem in problems do
		warn("[RoomGraph] " .. problem)
	end
	local shown = table.move(problems, 1, math.min(#problems, MAX_PROBLEMS_SHOWN), 1, {})
	if #problems > MAX_PROBLEMS_SHOWN then
		table.insert(shown, string.format("... and %d more (see Output)", #problems - MAX_PROBLEMS_SHOWN))
	end
	return string.format("%d problems:\n%s", #problems, table.concat(shown, "\n"))
end

local function writeExport(): string
	local module, summary = Export.Write()
	if not module then
		return summary
	end
	Selection:Set({ module })
	return summary .. "\nwritten to ServerStorage.RoomGraphExport"
end

addHeading("Rooms")

addButton("Create rooms from " .. table.concat(Contract.RoomSourcePath, "/"), "Joe: rooms from folders", Rooms.FromSourceFolders)

addButton("New room from selection", "Joe: new room", function()
	local room, message = Rooms.Create(Selection:Get(), cameraFocus())
	Selection:Set({ room })
	return message
end)

addButton("Fit selected room to selection", "Joe: fit room", function()
	local room = selectedRoom()
	if not room then
		return "select a room plus the geometry to fit around"
	end
	return Rooms.FitToSelection(room, Selection:Get())
end)

addButton("Resync names, floors, folders", "Joe: resync rooms", Rooms.Resync)

addButton("Generate rooms for uncovered space", "Joe: generate rooms", Corridors.Generate)

addButton("Remove generated rooms", "Joe: remove generated rooms", Corridors.Clear)

addHeading("Route nodes")

addButton("Stamp nodes with RoomId", "Joe: stamp nodes", Rooms.StampNodes)

addHeading("Doors")

addButton("Auto-link doors to rooms", "Joe: auto-link doors", Doors.AutoLink)

addButton("Link selected door to 2 rooms", "Joe: link door", function()
	return Doors.LinkSelection(Selection:Get())
end)

addButton("Rename doors by rooms", "Joe: rename doors", Doors.RenameByRooms)

addButton("Door report", nil, Doors.Report)

addHeading("Output")

addButton("Validate", nil, runChecks)

addButton("Export RoomGraph", nil, writeExport)

addButton("Rebuild all (resync, stamp, link, export, validate)", "Joe: rebuild room graph", function()
	return table.concat({
		Rooms.Resync(),
		Rooms.StampNodes(),
		Doors.AutoLink(),
		writeExport(),
		runChecks(),
	}, "\n")
end)

toggleButton.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
