--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
require(ReplicatedStorage.Shared.PacketSync)
local Packet = require(ReplicatedStorage.Packages.Packet)
local Format = require(ReplicatedStorage.Shared.Util.Format)

local PlaytimeRewardUpdatePacket = Packet("PlaytimeRewardUpdate", Packet.Any)
local ClaimPlaytimeRewardPacket = Packet("ClaimPlaytimeReward", Packet.Any)
local RequestPlaytimeDataPacket = Packet("RequestPlaytimeData", Packet.Any)

local player = Players.LocalPlayer

local PlaytimeRewardController = {}

local rewardData: any = nil
local entry: Instance? = nil
local isClaiming = false


local function updateEntry()
	if not entry or not rewardData then return end
	local e = entry :: Instance

	local taskLabel = e:FindFirstChild("Task")
	local progress = e:FindFirstChild("Progress")
	local rewardIcon = e:FindFirstChild("RewardIcon")

	if rewardData.Completed then
		if taskLabel and taskLabel:IsA("TextLabel") then taskLabel.Text = "Playtime rewards complete!" end
		if progress and progress:IsA("TextLabel") then progress.Text = "Done" end
		return
	end

	if taskLabel and taskLabel:IsA("TextLabel") then
		taskLabel.Text = "Play for " .. tostring(math.floor((rewardData.TotalTime or 0) / 60)) .. " min"
	end
	if progress and progress:IsA("TextLabel") then
		if rewardData.CanClaim then
			progress.Text = "CLAIM!"
		else
			progress.Text = Format.Clock(rewardData.ElapsedTime or 0) .. " / " .. Format.Clock(rewardData.TotalTime or 0)
		end
	end
	if rewardIcon and rewardIcon:IsA("ImageLabel") then
		if rewardData.Icon and rewardData.Icon ~= "" then
			rewardIcon.Image = rewardData.Icon
		end
		local amt = rewardIcon:FindFirstChild("TextLabel")
		if amt and amt:IsA("TextLabel") and rewardData.AmountText then
			amt.Text = rewardData.AmountText
		end
	end
end

local function setupEntry()
	local playerGui = player:WaitForChild("PlayerGui", 30)
	if not playerGui then return end
	local hud = playerGui:WaitForChild("HUD", 30)
	if not hud then return end

	local quests = hud:FindFirstChild("Quests", true)
	local template = quests and quests:FindFirstChild("QuestTemplate", true)
	if not quests or not template or not template:IsA("GuiObject") then
		warn("[PlaytimeRewardController] No Quests/QuestTemplate UI found — running headless (listen + :Claim() only).")
		return
	end

	local existing = quests:FindFirstChild("PlaytimeQuest")
	if existing then
		entry = existing
	else
		local clone = template:Clone()
		clone.Name = "PlaytimeQuest"
		clone.Visible = true
		clone.LayoutOrder = -1
		clone.Parent = quests
		entry = clone
	end

	local e = entry :: Instance
	if e:IsA("GuiButton") then
		(e :: GuiButton).Activated:Connect(function()
			PlaytimeRewardController:Claim()
		end)
	else
		local btn = e:FindFirstChildWhichIsA("GuiButton", true)
		if btn then
			btn.Activated:Connect(function()
				PlaytimeRewardController:Claim()
			end)
		end
	end
end

function PlaytimeRewardController:GetData()
	return rewardData
end

function PlaytimeRewardController:CanClaim(): boolean
	return rewardData ~= nil and rewardData.CanClaim == true and rewardData.Completed ~= true
end

function PlaytimeRewardController:Claim()
	if isClaiming then return end
	if not self:CanClaim() then return end
	isClaiming = true
	ClaimPlaytimeRewardPacket:Fire({})

	local SFXController = Loader.SFXController
	if SFXController and typeof(SFXController.Play) == "function" then
		pcall(function() SFXController:Play("Claim") end)
	end
	task.delay(2, function()
		isClaiming = false
	end)
end

function PlaytimeRewardController:Init() end

function PlaytimeRewardController:Start()
	PlaytimeRewardUpdatePacket.OnClientEvent:Connect(function(data)
		rewardData = data
		isClaiming = false
		updateEntry()
	end)

	pcall(setupEntry)

	-- Pull so we never miss the initial push on a laggy join.
	task.defer(function()
		pcall(function()
			RequestPlaytimeDataPacket:Fire({})
		end)
	end)
end

return PlaytimeRewardController
