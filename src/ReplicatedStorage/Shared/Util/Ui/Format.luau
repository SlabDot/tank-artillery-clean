--!strict

local Format = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

-- 1500 -> "1.5K", 2500000 -> "2.5M", 12 -> "12"
function Format.Short(n: number): string
	if n == nil then
		return "0"
	end
	local sign = n < 0 and "-" or ""
	n = math.abs(n)
	if n < 1000 then
		if n == math.floor(n) then
			return sign .. tostring(math.floor(n))
		end
		return sign .. string.format("%.1f", n)
	end
	local idx = math.floor(math.log(n, 1000))
	idx = math.clamp(idx, 1, #SUFFIXES - 1)
	local scaled = n / (1000 ^ idx)
	local s = string.format("%.2f", scaled):gsub("%.?0+$", "")
	return sign .. s .. SUFFIXES[idx + 1]
end

-- 1500 -> "$1.5K"
function Format.Money(n: number): string
	return "$" .. Format.Short(n)
end

-- 125 -> "02:05"
function Format.Clock(totalSeconds: number): string
	totalSeconds = math.max(0, math.floor(totalSeconds))
	local m = math.floor(totalSeconds / 60)
	local s = totalSeconds % 60
	return string.format("%02d:%02d", m, s)
end

-- 3725 -> "01:02:05". Use for countdowns that can exceed an hour (daily-reward
-- resets); Format.Clock is the MM:SS form for short timers.
function Format.ClockLong(totalSeconds: number): string
	totalSeconds = math.max(0, math.floor(totalSeconds))
	local h = math.floor(totalSeconds / 3600)
	local m = math.floor((totalSeconds % 3600) / 60)
	local s = totalSeconds % 60
	return string.format("%02d:%02d:%02d", h, m, s)
end

-- 1234567 -> "1,234,567"
function Format.Comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- The Robux icon glyph (U+E002) exists only in Roblox's own UI fonts; FredokaOne, which every label here uses,
-- has none, so it shows as tofu.
Format.RobuxGlyph = utf8.char(0xE002)

-- 79 -> "R$ 79". Plain text on purpose: RobuxGlyph is unreadable in FredokaOne.
function Format.Robux(n: number): string
	return "R$ " .. Format.Comma(n)
end

return Format
