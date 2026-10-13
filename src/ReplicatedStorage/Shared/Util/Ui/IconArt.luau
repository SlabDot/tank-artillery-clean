--!strict
-- Icons on the sprite sheets (ImagesConfig.Sheets) travel as one string, "<sheet image>#<x>,<y>". Apply puts any icon
-- string on a label: a sheet icon also sets its crop, a plain image clears it, so a re-used label never keeps an old
-- crop. Setting a sheet string straight into .Image would show nothing, so every icon goes through here.
local ImagesConfig = require("@game/ReplicatedStorage/Shared/Config/Ui/ImagesConfig")

local NO_RECT = Vector2.zero

local IconArt = {}

-- The image to load and, for a sheet icon, the top-left of its square on the sheet.
function IconArt.Split(art: string): (string, Vector2?)
	local image, x, y = string.match(art, "^(.-)#(%d+),(%d+)$")
	if image and x and y then
		return image, Vector2.new(tonumber(x) :: number, tonumber(y) :: number)
	end
	return art, nil
end

-- The image to load (the whole sheet for a sheet icon), for preloading and comparisons.
function IconArt.Image(art: string): string
	return (IconArt.Split(art))
end

function IconArt.Apply(label: ImageLabel | ImageButton, art: string)
	-- Both classes share these properties; Luau can't write through the union, so one is named for the writes.
	local target = label :: ImageLabel
	local image, offset = IconArt.Split(art)
	target.Image = image
	if offset then
		local size = ImagesConfig.SpriteSize
		target.ImageRectOffset = offset
		target.ImageRectSize = Vector2.new(size, size)
	else
		target.ImageRectOffset = NO_RECT
		target.ImageRectSize = NO_RECT
	end
end

return IconArt
