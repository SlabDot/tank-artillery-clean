--!strict
-- Short number copy for UI labels: 1200 -> "1.2K".

local Abbreviate = {}

local SUFFIXES = {
	"", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc",
	"Ud", "Dd", "Td", "Qad", "Qid", "Sxd", "Spd", "Ocd", "Nod", "Vg",
}

function Abbreviate.Format(value: number): string
	if value < 1000 then
		return tostring(math.floor(value))
	end

	local index = math.floor(math.log10(math.abs(value)) / 3)
	index = math.clamp(index, 1, #SUFFIXES - 1)

	local shortened = value / 10 ^ (index * 3)
	if shortened == math.floor(shortened) then
		return string.format("%d%s", shortened, SUFFIXES[index + 1])
	end
	return string.format("%.1f%s", shortened, SUFFIXES[index + 1])
end

return Abbreviate
