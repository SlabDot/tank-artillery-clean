--!strict
local Workspace = game:GetService("Workspace")

local ArenaScale = require("./ArenaScale")

local FxMover = {}

local parts: { BasePart } = {}
local frames: { CFrame } = {}

-- `cframe` is full size (ArenaScale).
function FxMover.Queue(part: BasePart, cframe: CFrame)
	table.insert(parts, part)
	table.insert(frames, ArenaScale.OutFrame(cframe))
end

-- One BulkMoveTo per tick is far cheaper than a CFrame write per part when dozens of anchored
-- backdrop pieces move together.
function FxMover.Flush()
	if #parts == 0 then
		return
	end
	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	table.clear(parts)
	table.clear(frames)
end

function FxMover.Discard()
	table.clear(parts)
	table.clear(frames)
end

return FxMover
