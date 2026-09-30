--!strict
local GuiTree = {}

function GuiTree.IsSunburstName(name: string): boolean
	return name:lower():find("sunburst") ~= nil
end

-- The frame directly under the ScreenGui is what HUDController/UIAnim toggle when a panel
-- opens; caching it keeps the per-frame visibility test to one property read.
function GuiTree.PanelUnder(obj: Instance, gui: Instance): GuiObject?
	local node: Instance? = obj
	while node and node.Parent and node.Parent ~= gui do
		node = node.Parent
	end
	if node and node ~= gui and node:IsA("GuiObject") then
		return node
	end
	return nil
end

function GuiTree.Resolve(root: Instance, path: { string }): Instance?
	local node: Instance? = root
	for _, name in ipairs(path) do
		if not node then return nil end
		node = node:FindFirstChild(name)
	end
	return node
end

return GuiTree
