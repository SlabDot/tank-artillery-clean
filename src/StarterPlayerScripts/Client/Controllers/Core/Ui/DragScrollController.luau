--!strict
-- Every scrolling list on screen can be dragged with the mouse as well as scrolled (DragScroll), including lists a
-- panel builds or clones later.
local Players = game:GetService("Players")

local DragScroll = require("./DragScroll")

local DragScrollController = {}

local detachers: { [ScrollingFrame]: () -> () } = {}

local function add(item: Instance)
	if item:IsA("ScrollingFrame") and not detachers[item] then
		detachers[item] = DragScroll.Attach(item)
	end
end

local function remove(item: Instance)
	local detach = if item:IsA("ScrollingFrame") then detachers[item] else nil
	if detach then
		detachers[item :: ScrollingFrame] = nil
		detach()
	end
end

function DragScrollController:Init() end

function DragScrollController:Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	playerGui.DescendantAdded:Connect(add)
	playerGui.DescendantRemoving:Connect(remove)
	for _, item in playerGui:GetDescendants() do
		add(item)
	end
end

return DragScrollController
