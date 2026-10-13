--!strict
-- The reward reveal's PREVIEW: which new item a reveal can show off, and opening the garage on it.
local Players = game:GetService("Players")

local Loader = require("@game/ReplicatedStorage/ModuleLoader")
local LobbyPanels = require("../../Lobby/LobbyPanels")
local ArenaContext = require("../View/ArenaContext")

export type Target = { kind: string, id: string }

local PREVIEWABLE: { [string]: boolean } = { Skin = true, Weapon = true, Explosion = true }
local GUIDE_ATTRIBUTE = "LobbyGuide"
-- The garage is the Weapons panel: a reveal opened from inside it shows the new item there instead of reopening it.
local GARAGE_PANEL = "Weapons"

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
-- In a battle (or on its way to one): a reveal would cover the arena, so it waits for the lobby.
function RevealPreview.InMatch(): boolean
	return ArenaContext.inArena or player:GetAttribute("InMatch") == true
end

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
	-- Closing the garage and opening it again in the same moment left it hidden with nothing to click.
	local current = LobbyPanels.Current()
	if current == GARAGE_PANEL then
		LobbyPanels.SetHidden(false)
	elseif current then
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
