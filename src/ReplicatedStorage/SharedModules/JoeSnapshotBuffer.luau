--!strict
export type Snapshot = {
	serverTime: number,
	sequence: number,
	cframe: CFrame,
	velocity: Vector3,
}

local MAX_SNAPSHOTS = 32
local MAX_EXTRAPOLATION = 0.1

local JoeSnapshotBuffer = {}

local snapshots: { Snapshot } = {}
local lastSequence = -1
local lastPacketAt = -math.huge

function JoeSnapshotBuffer.IsPayload(data: any): boolean
	return type(data) == "table"
		and typeof(data.cframe) == "CFrame"
		and typeof(data.velocity) == "Vector3"
		and type(data.serverTime) == "number"
		and type(data.sequence) == "number"
end

function JoeSnapshotBuffer.Add(snapshot: Snapshot)
	if snapshot.sequence <= lastSequence then
		return
	end
	lastSequence = snapshot.sequence
	lastPacketAt = os.clock()
	table.insert(snapshots, snapshot)
	while #snapshots > MAX_SNAPSHOTS do
		table.remove(snapshots, 1)
	end
end

-- A bootstrap replaces the history, so its snapshot is accepted even if the sequence went backwards.
function JoeSnapshotBuffer.Restart(snapshot: Snapshot)
	table.clear(snapshots)
	lastSequence = snapshot.sequence - 1
	JoeSnapshotBuffer.Add(snapshot)
end

function JoeSnapshotBuffer.Clear()
	table.clear(snapshots)
	lastSequence = -1
end

function JoeSnapshotBuffer.Count(): number
	return #snapshots
end

function JoeSnapshotBuffer.SecondsSincePacket(): number
	return os.clock() - lastPacketAt
end

function JoeSnapshotBuffer.Sample(renderTime: number): (CFrame?, Vector3)
	if #snapshots == 0 then
		return nil, Vector3.zero
	end

	local first = snapshots[1]
	if renderTime <= first.serverTime then
		return first.cframe, first.velocity
	end

	for index = 2, #snapshots do
		local to = snapshots[index]
		if renderTime <= to.serverTime then
			local from = snapshots[index - 1]
			local duration = to.serverTime - from.serverTime
			local alpha = duration > 0 and math.clamp((renderTime - from.serverTime) / duration, 0, 1) or 1
			return from.cframe:Lerp(to.cframe, alpha), from.velocity:Lerp(to.velocity, alpha)
		end
	end

	local newest = snapshots[#snapshots]
	local extrapolation = math.min(renderTime - newest.serverTime, MAX_EXTRAPOLATION)
	return newest.cframe + newest.velocity * math.max(extrapolation, 0), newest.velocity
end

return JoeSnapshotBuffer
