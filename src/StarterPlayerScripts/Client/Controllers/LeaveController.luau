--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local HudKit = require(ReplicatedStorage.Shared.Util.HudKit)
local Log = require(ReplicatedStorage.Shared.Util.Log)
local UIAnim = require(script.Parent:WaitForChild("UIAnim"))

local QueueState = Packet("QueueState")
local RequestQueue = Packet("RequestQueue")
local LeaveQueue = Packet("LeaveQueue")

local LeaveController = {}

local log = Log.new("LeaveController")

local queued = false
local refreshChrome: () -> () = function() end

function LeaveController:Leave()
	if not queued then
		return
	end
	LeaveQueue:Fire({})
end

function LeaveController:Init() end

function LeaveController:Start()
	local leave = HudKit.Panel("Leave")
	if not leave then
		log:Warn("Main.Leave not found; controller idle")
		return
	end
	leave.Visible = false
	refreshChrome = UIAnim.Chrome(leave, function()
		return queued
	end)

	HudKit.Button(leave, function()
		self:Leave()
	end)

	-- The queue is cleared server-side when a round starts, so the button hides itself on that
	-- same broadcast and never shows during a match.
	QueueState.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		queued = data.inQueue == true
		refreshChrome()
	end)

	RequestQueue:Fire({})
end

return LeaveController
