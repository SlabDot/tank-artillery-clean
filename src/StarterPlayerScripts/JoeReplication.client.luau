--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local JoeClient = require(ReplicatedStorage:WaitForChild("SharedModules"):WaitForChild("JoeClient"))
JoeClient.Start()
