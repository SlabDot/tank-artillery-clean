-- Service/controller framework: Ignite requires every ModuleScript under the folders it
-- scans and caches it by Instance name, then runs Init on all of them, then Start.
local ModuleLoader = {}
local CachedModules = {}

-- Names we've already warned about, so a module accessed a beat before it's
-- cached (a Studio join-vs-Ignite race — the caller's `X = X or Loader.X`
-- re-fetches successfully next tick) doesn't spam the console every access.
-- A genuine typo still surfaces once. Cleared as soon as the name resolves.
local warnedMissing = {}

setmetatable(ModuleLoader, {
	__index = function(_, moduleName)
		local module = CachedModules[moduleName]
		if not module then
			if not warnedMissing[moduleName] then
				warnedMissing[moduleName] = true
				warn(`[ModuleLoader]: '{moduleName}' does not exist or hasn't loaded yet.`)
			end
		elseif warnedMissing[moduleName] then
			warnedMissing[moduleName] = nil -- it loaded after all; allow a fresh warn if it ever vanishes
		end
		return module
	end
})

-- `noload` on a ModuleScript skips that module; `noload` on a Folder above it skips everything
-- inside. Data folders (per-item config modules) use the folder form: they are plain tables
-- their own registry requires, and caching them by Instance name would let an item called
-- "Log" or "Maps" shadow a real module.
local function isNoLoad(instance: Instance, root: Instance): boolean
	local current: Instance? = instance
	while current do
		if current:GetAttribute('noload') then
			return true
		end
		if current == root then
			return false
		end
		current = current.Parent
	end
	return false
end

function ModuleLoader.Ignite(foldersToScan: {Folder})
	for _, folder in foldersToScan do
		for _, instance in folder:GetDescendants() do
			if instance:IsA("ModuleScript") and not isNoLoad(instance, folder) then
				local success, loadedModule = pcall(require, instance)
				if success and type(loadedModule) == "table" then
					CachedModules[instance.Name] = loadedModule
				else
					warn(`[ModuleLoader]: Failed to require '{instance.Name}'. Error: {loadedModule}`)
				end
			end
		end
	end

	-- Sorted so the Init/Start order is stable run-to-run (iterating the hash map made it a per-boot coin flip):
	-- higher `LoadPriority` first (default 0), then alphabetical.
	local ordered: { { name: string, module: any } } = {}
	for name, module in CachedModules do
		table.insert(ordered, { name = name, module = module })
	end
	table.sort(ordered, function(a, b)
		local pa = tonumber(a.module.LoadPriority) or 0
		local pb = tonumber(b.module.LoadPriority) or 0
		if pa ~= pb then return pa > pb end
		return a.name < b.name
	end)

	-- Inits run one after another in one thread: an Init that yields stalls every module after it,
	-- so Inits must never wait on the network, the character, etc.
	for _, entry in ipairs(ordered) do
		local module = entry.module
		if module.Init then
			local success, err = pcall(module.Init, module)
			if not success then
				warn(`[ModuleLoader]: {entry.name} failed to Init: {err}`)
			end
		end
	end

	for _, entry in ipairs(ordered) do
		local module = entry.module
		if module.Start then
			-- We spawn this so if one module yields/waits, it doesn't freeze the others
			task.spawn(function()
				local success, err = pcall(module.Start, module)
				if not success then
					warn(`[ModuleLoader]: {entry.name} failed to Start: {err}`)
				end
			end)
		end
	end

end

return ModuleLoader
