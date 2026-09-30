--!strict
-- Weighted rolls for crates and coin gifts. Every roll uses a fresh Random so no player can predict
-- or replay a sequence, and the chance of each index is exactly weight / total.

local CrateRoller = {}

function CrateRoller.PickIndex(weights: { number }): number?
	local total = 0
	for _, weight in weights do
		total += math.max(0, weight)
	end
	if total <= 0 then
		return nil
	end
	local roll = Random.new():NextNumber() * total
	local last: number? = nil
	for index, weight in weights do
		if weight > 0 then
			last = index
			roll -= weight
			if roll < 0 then
				return index
			end
		end
	end
	return last
end

function CrateRoller.Pick<T>(entries: { T }, weightOf: (T) -> number): T?
	local weights = {}
	for index, entry in entries do
		weights[index] = weightOf(entry)
	end
	local index = CrateRoller.PickIndex(weights)
	return if index then entries[index] else nil
end

return CrateRoller
