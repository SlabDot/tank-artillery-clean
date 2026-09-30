--!strict
--[[
	AnimVariant (shared util) — per-PLATFORM animation clips.
	Some clips only behave on one input family: a clip that reads correctly on a
	phone can be broken on PC/console and vice-versa. Rather than pick one and live
	with the bug, an instance can carry BOTH and the client plays the one for the
	device it's on.

	Two authoring routes, matching the two places a clip can live
	(runtime prefers the point attribute and only falls
	back to the folder, so BOTH have to understand variants or the fallback path
	quietly plays the wrong clip):

	1. StartingAnimationPoint attributes
	       AnimId        -- PC + console (and the fallback for everything)
	       AnimIdMobile  -- touch-only devices; optional
	2. Assets.NpcAttractionAnimations.<Rarity>.<DisplayName> folder
	       "SwimmingPool"        -- PC + console
	       "SwimmingPool_Mobile" -- touch-only devices

	The plain/unsuffixed value is always the PC-and-console one, so an instance
	that never got a mobile variant behaves exactly as it did before this existed.
	A "_Mobile" clip is NEVER chosen on PC/console, so a mobile-only fix can't leak
	onto desktop.

	"Mobile" means touch WITHOUT a mouse — the same test the placement/decor/NPC
	controllers already use. Console (ten-foot UI, gamepad) is deliberately NOT
	mobile: it renders like PC, so it takes the PC clip.
--]]

local RunService = game:GetService("RunService")

local AnimVariant = {}

local MOBILE_SUFFIX = "_Mobile"

-- Evaluated per call rather than cached at require time: a device can gain a mouse
-- mid-session (tablet + bluetooth mouse, Windows tablets), and a stale cache would
-- pin that player to the wrong clip for the rest of the session.
function AnimVariant.IsMobile(): boolean
	if not RunService:IsClient() then return false end
	local ok, uis = pcall(function() return game:GetService("UserInputService") end)
	if not ok or not uis then return false end
	return uis.TouchEnabled and not uis.MouseEnabled
end

local function numericId(value: any): number?
	local n = tonumber(value)
	if n and n > 0 then return math.floor(n) end
	return nil
end

-- The clip id authored on a StartingAnimationPoint (or any instance carrying the
-- attributes) for THIS device. Returns nil when the point has no clip at all.
function AnimVariant.AnimIdFor(inst: Instance?): number?
	if not inst then return nil end
	local base = numericId(inst:GetAttribute("AnimId"))
	if AnimVariant.IsMobile() then
		return numericId(inst:GetAttribute("AnimIdMobile")) or base
	end
	return base
end

-- Does this instance carry a clip for ANY platform? Used by the server to decide
-- whether an instance gets a "press E" at all — the server has no device to test,
-- so a mobile-only clip must still count.
function AnimVariant.HasAnimId(inst: Instance?): boolean
	if not inst then return false end
	return numericId(inst:GetAttribute("AnimId")) ~= nil
		or numericId(inst:GetAttribute("AnimIdMobile")) ~= nil
end

function AnimVariant.IsMobileClipName(name: string): boolean
	return string.sub(name, -#MOBILE_SUFFIX) == MOBILE_SUFFIX
end

-- Every usable Animation in a clip folder for this device: the "_Mobile" ones on
-- touch (falling back to the plain ones when none are authored), the plain ones
-- everywhere else.
function AnimVariant.ClipsIn(folder: Instance?): { string }
	local plain: { string } = {}
	local mobile: { string } = {}
	if not folder then return plain end
	for _, c in ipairs(folder:GetChildren()) do
		if c:IsA("Animation") and c.AnimationId ~= "" then
			if AnimVariant.IsMobileClipName(c.Name) then
				table.insert(mobile, c.AnimationId)
			else
				table.insert(plain, c.AnimationId)
			end
		end
	end
	if AnimVariant.IsMobile() and #mobile > 0 then return mobile end
	return plain
end

-- One random clip from `folder` for this device, or nil.
function AnimVariant.RandomClip(folder: Instance?): string?
	local ids = AnimVariant.ClipsIn(folder)
	if #ids == 0 then return nil end
	return ids[math.random(#ids)]
end

-- Server-side "is this folder usable by anyone": counts BOTH variants, since the
-- server can't know which device the player is on.
function AnimVariant.FolderHasAnyClip(folder: Instance?): boolean
	if not folder then return false end
	for _, c in ipairs(folder:GetChildren()) do
		if c:IsA("Animation") and c.AnimationId ~= "" then return true end
	end
	return false
end

return AnimVariant
