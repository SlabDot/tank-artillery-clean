--!strict
--!optimize 2

-- // Types

type Controller = {
	Destroy: (self: Controller) -> (),
}

-- // Variables

local controllers: {[Model]: Controller} = setmetatable({}, {__mode = "k"}) :: any
local observers: {(Model, Controller) -> ()} = {}

-- // Main

local ControllerRegistry = {}

-- // Public Methods

function ControllerRegistry.Register(model: Model, controller: Controller)
	local existing = controllers[model]
	if existing and existing ~= controller then
		existing:Destroy()
	end
	controllers[model] = controller
	for _, observer in observers do
		task.defer(observer, model, controller)
	end
end

-- Called for every controller already registered and every one registered later, so a
-- service that starts before or after the Workspace script sees the same controllers.
function ControllerRegistry.Observe(observer: (Model, Controller) -> ())
	table.insert(observers, observer)
	for model, controller in controllers do
		task.defer(observer, model, controller)
	end
end

function ControllerRegistry.Destroy(model: Model)
	local controller = controllers[model]
	if not controller then
		return
	end
	controllers[model] = nil
	controller:Destroy()
end

return ControllerRegistry
