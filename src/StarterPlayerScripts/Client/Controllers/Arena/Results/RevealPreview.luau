--!strict
-- The reward reveal's PREVIEW: which new item a reveal can show off, and opening the garage on it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Loader = require(ReplicatedStorage:WaitForChild("ModuleLoader"))
local LobbyPanels = require(script.Parent.Parent.Parent:WaitForChild("Lobby"):WaitForChild("LobbyPanels"))
local ArenaContext = require(script.Parent.Parent:WaitForChild("View"):WaitForChild("ArenaContext"))

export type Target = { kind: string, id: string }

local PREVIEWABLE: { [string]: boolean } = { Skin = true, Weapon = true, Explosion = true }
local GUIDE_ATTRIBUTE = "LobbyGuide"

local RevealPreview = {}

local player = Players.LocalPlayer

-- The first new skin, weapon or explosion among `rewards` (a duplicate arrives as Medals instead).
function RevealPreview.Target(rewards: { any }): Target?
	for _, reward in rewards do
		if type(reward) == "table" and PREVIEWABLE[reward.kind] and type(reward.id) == "string" then
			return { kind = reward.kind, id = reward.id }
		end
	end
	return nil
end

-- The garage only opens in the lobby, so a reveal over a match's results has no PREVIEW. The lobby guide walks a
-- new player to the garage itself, so its reveals keep a plain collect.
function RevealPreview.Available(): boolean
	return not ArenaContext.inArena
		and player:GetAttribute("InMatch") ~= true
		and player:GetAttribute(GUIDE_ATTRIBUTE) == nil
end

-- The panel the reveal tucked away closes first, so it never flashes back in under the garage.
function RevealPreview.Open(target: Target)
	local garage = Loader.WeaponsPanelController
	if not garage or not RevealPreview.Available() then
		LobbyPanels.SetHidden(false)
		return
	end
	if LobbyPanels.Current() then
		LobbyPanels.Close()
	end
	if target.kind == "Skin" then
		garage:ShowSkin(target.id)
	elseif target.kind == "Weapon" then
		garage:ShowWeapon(target.id)
	else
		garage:ShowExplosion(target.id)
	end
end

return RevealPreview
