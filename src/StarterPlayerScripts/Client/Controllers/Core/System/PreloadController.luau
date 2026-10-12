--!strict
-- Deliberately a no-op: PreloadAsync on an Animation pulls its clip data into memory at join.
local PreloadController = {}

function PreloadController:Init() end
function PreloadController:Start() end

return PreloadController
