--!strict
-- Format.luau — number/string formatting helpers for UI.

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
		-- whole numbers under 1k show plainly
		if n == math.floor(n) then
			return sign .. tostring(math.floor(n))
		end
		return sign .. string.format("%.1f", n)
	end
	local idx = math.floor(math.log(n, 1000))
	idx = math.clamp(idx, 1, #SUFFIXES - 1)
	local scaled = n / (1000 ^ idx)
	-- 2 sig-figs after the point, trimmed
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

-- The Robux icon glyph — Roblox put it in ITS OWN UI fonts at codepoint U+E002. This
-- kit sets every label to FredokaOne, which has no glyph there, so a price rendered
-- with it came out as blank/tofu followed by the number ("[] 9"). Kept for any label
-- that genuinely uses a Roblox font; nothing does today.
Format.RobuxGlyph = utf8.char(0xE002)

-- 79 -> "R$ 79". Font-safe on purpose — see RobuxGlyph above: every price label in
-- this game is FredokaOne, so the glyph form is unreadable in all of them.
function Format.Robux(n: number): string
	return "R$ " .. Format.Comma(n)
end

return Format
