--!strict

local ArenaConfig = require("@game/ReplicatedStorage/Shared/Config/Match/ArenaConfig")

-- One column's solid rock as ascending { bottom1, top1, bottom2, top2, ... } in studs above the floor; the gaps
-- between pairs are caves, tunnels and the air under overhangs.
export type Spans = { number }
export type Land = { Spans }
export type Span = { lo: number, hi: number }
export type Params = ArenaConfig.LandParams

local TerrainLand = {}

local EPSILON = 1e-4

local function smoothstep(t: number): number
	local clamped = math.clamp(t, 0, 1)
	return clamped * clamped * (3 - 2 * clamped)
end

function TerrainLand.Top(spans: Spans): number
	return spans[#spans] or ArenaConfig.MinHeight
end

-- The top of the rock standing on the floor, or the floor when the column's bottom has been blown away: the ground
-- drawn as one piece, with everything above it drawn as loose rock.
function TerrainLand.BaseTop(spans: Spans): number
	if spans[1] and spans[1] <= ArenaConfig.MinHeight + EPSILON then
		return spans[2]
	end
	return ArenaConfig.MinHeight
end

function TerrainLand.Solid(spans: Spans, y: number): boolean
	for index = 1, #spans, 2 do
		if y < spans[index] then
			return false
		end
		if y <= spans[index + 1] then
			return true
		end
	end
	return false
end

-- The top of the rock a thing at height `y` rests on: the highest span starting at or below `y` (a thing sunk into
-- rock pops up to that rock's top), or the floor when there is none.
function TerrainLand.Below(spans: Spans, y: number): number
	for index = #spans - 1, 1, -2 do
		if spans[index] <= y + EPSILON then
			return spans[index + 1]
		end
	end
	return ArenaConfig.MinHeight
end

-- The highest surface no more than `climb` above `y` with at least `headroom` of air over it: where something
-- walking at `y` can step to. Nil when even that surface has no room (a wall or a low ceiling).
function TerrainLand.Reach(spans: Spans, y: number, climb: number, headroom: number): number?
	for index = #spans - 1, 1, -2 do
		local top = spans[index + 1]
		if top <= y + climb then
			local ceiling = spans[index + 2] or math.huge
			return if ceiling - top >= headroom then top else nil
		end
	end
	return ArenaConfig.MinHeight
end

-- Removes rock between `lo` and `hi`. Returns whether anything changed.
function TerrainLand.Subtract(spans: Spans, lo: number, hi: number): boolean
	if hi <= lo then
		return false
	end
	local kept: Spans = {}
	local changed = false
	for index = 1, #spans, 2 do
		local bottom, top = spans[index], spans[index + 1]
		if top <= lo or bottom >= hi then
			table.insert(kept, bottom)
			table.insert(kept, top)
		else
			changed = true
			if bottom < lo then
				table.insert(kept, bottom)
				table.insert(kept, lo)
			end
			if top > hi then
				table.insert(kept, hi)
				table.insert(kept, top)
			end
		end
	end
	if changed then
		table.clear(spans)
		table.move(kept, 1, #kept, 1, spans)
	end
	return changed
end

-- Makes `height` the column's top: rock above it goes, and a lower top is built up to it.
function TerrainLand.SetTop(spans: Spans, height: number)
	local top = TerrainLand.Top(spans)
	if height > top then
		if #spans == 0 then
			spans[1], spans[2] = ArenaConfig.MinHeight, height
		else
			spans[#spans] = height
		end
	elseif height < top then
		TerrainLand.Subtract(spans, height, math.huge)
	end
end

function TerrainLand.Clone(land: Land): Land
	local copy = table.create(#land)
	for column, spans in land do
		copy[column] = table.clone(spans)
	end
	return copy
end

-- Drops slivers of rock thinner than `thickness` and fills cracks narrower than `gap`.
local function tidy(spans: Spans, thickness: number, gap: number)
	local merged: Spans = {}
	for index = 1, #spans, 2 do
		local bottom, top = spans[index], spans[index + 1]
		local count = #merged
		if count > 0 and bottom - merged[count] < gap then
			merged[count] = math.max(merged[count], top)
		else
			table.insert(merged, bottom)
			table.insert(merged, top)
		end
	end
	table.clear(spans)
	for index = 1, #merged, 2 do
		if merged[index + 1] - merged[index] >= thickness or index == 1 then
			table.insert(spans, merged[index])
			table.insert(spans, merged[index + 1])
		end
	end
end

-- Loose chunks of rock smaller than `minArea` square studs (noise crumbs) are removed; big floating islands stay.
local function dropCrumbs(land: Land, minArea: number)
	local parent: { number } = {}
	local area: { number } = {}
	local ids: { { number } } = {}
	local function find(id: number): number
		while parent[id] ~= id do
			parent[id] = parent[parent[id]]
			id = parent[id]
		end
		return id
	end
	local nextId = 0
	for column, spans in land do
		local row = {}
		for index = 1, #spans, 2 do
			nextId += 1
			parent[nextId] = nextId
			area[nextId] = (spans[index + 1] - spans[index]) * ArenaConfig.ColumnWidth
			table.insert(row, nextId)
		end
		ids[column] = row
		local before = land[column - 1]
		if before then
			for a = 1, #before, 2 do
				for b = 1, #spans, 2 do
					if before[a] < spans[b + 1] and spans[b] < before[a + 1] then
						local rootA, rootB = find(ids[column - 1][(a + 1) // 2]), find(row[(b + 1) // 2])
						if rootA ~= rootB then
							parent[rootB] = rootA
							area[rootA] += area[rootB]
						end
					end
				end
			end
		end
	end
	for column, spans in land do
		local kept: Spans = {}
		for index = 1, #spans, 2 do
			local touchesFloor = spans[index] <= ArenaConfig.MinHeight + EPSILON
			if touchesFloor or area[find(ids[column][(index + 1) // 2])] >= minArea then
				table.insert(kept, spans[index])
				table.insert(kept, spans[index + 1])
			end
		end
		land[column] = kept
	end
end

local function heightAt(base: { number }, x: number): number
	local position = math.clamp(x / ArenaConfig.ColumnWidth + 0.5, 1, #base)
	local left = math.floor(position)
	local right = math.min(left + 1, #base)
	return base[left] + (base[right] - base[left]) * (position - left)
end

type Island = { x: number, y: number, rx: number, ry: number }

local function padWeight(pads: { Span }, x: number, blend: number): number
	local weight = 0
	for _, pad in pads do
		local outside = math.max(pad.lo - x, x - pad.hi, 0)
		weight = math.max(weight, 1 - smoothstep(outside / blend))
	end
	return weight
end

-- Builds rock from a solid density: the landform's ground (`base`, one height per column) bent sideways by warped
-- noise into overhangs and arches, wormed through by spaghetti tunnels and cheese pockets, with floating islands
-- over it. Spawn pads keep exactly the landform's ground with solid rock under them.
function TerrainLand.Build(base: { number }, rng: Random, params: Params, pads: { Span }): Land
	local cell = params.Cell
	local width = #base * ArenaConfig.ColumnWidth
	local gridColumns = math.ceil(width / cell) + 1
	local gridRows = math.ceil(ArenaConfig.MaxHeight / cell) + 1
	local offsets = table.create(10, 0)
	for index = 1, 10 do
		offsets[index] = rng:NextNumber(-5000, 5000)
	end

	local islands: { Island } = {}
	local islandSpec = params.Islands
	local islandCount = if islandSpec.PerStuds > 0 then math.round(width / islandSpec.PerStuds) else 0
	for _ = 1, islandCount do
		local x = rng:NextNumber(width * 0.08, width * 0.92)
		if padWeight(pads, x, params.PadClear) < 0.01 then
			local radius = rng:NextNumber(islandSpec.Radius[1], islandSpec.Radius[2])
			local lift = rng:NextNumber(islandSpec.Lift[1], islandSpec.Lift[2])
			local y = math.min(heightAt(base, x) + lift, ArenaConfig.TerrainCeiling - radius)
			table.insert(islands, { x = x, y = y, rx = radius * islandSpec.Stretch, ry = radius })
		end
	end

	local warp, warpScale = params.Warp, params.WarpScale
	local rough, roughScale = params.Overhang, params.OverhangScale
	local tunnels, pockets = params.Tunnels, params.Pockets
	local density = table.create(gridColumns)
	for gx = 1, gridColumns do
		local x = (gx - 1) * cell
		local pad = padWeight(pads, x, params.PadBlend)
		local ground = heightAt(base, x)
		local roof = params.Roof
		local column = table.create(gridRows, 0)
		for gy = 1, gridRows do
			local y = (gy - 1) * cell
			local bend = warp * math.noise(x / warpScale + offsets[1], y / warpScale + offsets[2], 0.5)
			local d = heightAt(base, math.clamp(x + bend, 0, width)) - y
			d += rough * math.noise(x / roughScale + offsets[3], y / roughScale + offsets[4], 0.5)
			-- Caves stay under a solid roof: they fade in from Roof.Cover studs below the ground over Roof.Fade.
			local underground = smoothstep((ground - y - roof.Cover) / roof.Fade)
			if tunnels.Width > 0 and underground > 0 then
				local n = math.noise(x / tunnels.Scale + offsets[5], y / tunnels.Scale * tunnels.Squash + offsets[6], 0.5)
				local open = (math.abs(n) - tunnels.Width) * tunnels.Scale + (1 - underground) * tunnels.Scale
				d = math.min(d, open)
			end
			if pockets.Threshold < 1 and underground > 0 then
				local n = math.noise(x / pockets.Scale + offsets[7], y / pockets.Scale + offsets[8], 0.5)
				d = math.min(d, (pockets.Threshold - n) * pockets.Scale + (1 - underground) * pockets.Scale)
			end
			for _, island in islands do
				local dx, dy = (x - island.x) / island.rx, (y - island.y) / island.ry
				local lumpy = island.ry * 0.35 * math.noise(x / 12 + offsets[9], y / 12 + offsets[10], 0.5)
				d = math.max(d, island.ry * (1 - math.sqrt(dx * dx + dy * dy)) + lumpy)
			end
			if pad > 0 then
				d += (ground - y - d) * pad
			end
			d = math.max(d, params.Bedrock - y)
			d = math.min(d, ArenaConfig.TerrainCeiling - y)
			column[gy] = d
		end
		density[gx] = column
	end

	local land: Land = table.create(#base)
	for c = 1, #base do
		local x = (c - 0.5) * ArenaConfig.ColumnWidth
		local position = x / cell + 1
		local gx = math.clamp(math.floor(position), 1, gridColumns - 1)
		local t = position - gx
		local left, right = density[gx], density[gx + 1]
		local spans: Spans = {}
		local previous = left[1] + (right[1] - left[1]) * t
		if previous > 0 then
			table.insert(spans, ArenaConfig.MinHeight)
		end
		for gy = 2, gridRows do
			local value = left[gy] + (right[gy] - left[gy]) * t
			if (previous > 0) ~= (value > 0) then
				local crossing = (gy - 2 + previous / (previous - value)) * cell
				table.insert(spans, crossing)
			end
			previous = value
		end
		if #spans % 2 == 1 then
			table.insert(spans, (gridRows - 1) * cell)
		end
		tidy(spans, params.MinThickness, params.MinGap)
		land[c] = spans
	end
	dropCrumbs(land, params.MinChunk)
	return land
end

return TerrainLand
