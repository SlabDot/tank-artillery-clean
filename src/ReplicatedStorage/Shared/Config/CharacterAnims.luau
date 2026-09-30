--!strict
-- Player locomotion clip ids that CharacterAnimsController writes into the character's
-- Animate script. "" keeps the stock Roblox clip.

local CharacterAnims = {}

CharacterAnims.Idle = ""
CharacterAnims.Walk = ""
CharacterAnims.WalkSlow = ""
CharacterAnims.Run = ""
CharacterAnims.Jump = ""

-- Alternate run takes, so a crowd doesn't move in lockstep.
local RUN_VARIANTS: { string } = {}

CharacterAnims.RunVariants = RUN_VARIANTS

-- Deterministic per-rig pick, so a rig doesn't re-roll its gait every loop.
function CharacterAnims.RunFor(seed: number): string
	if #RUN_VARIANTS == 0 then
		return CharacterAnims.Run
	end
	return RUN_VARIANTS[(math.abs(math.floor(seed)) % #RUN_VARIANTS) + 1]
end

return CharacterAnims
