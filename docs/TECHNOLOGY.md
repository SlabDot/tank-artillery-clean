# Technology

What this repo uses, which problem each part solved, and where to look. The code excerpts are copied from this repo. `Shared/...` is in `src/ReplicatedStorage`, `Server/Services/...` and `Modules/...` are in `src/ServerScriptService`, `Arena/...` is in `src/StarterPlayerScripts/Client/Controllers`.

## Ground that can be destroyed

**Problem.** Every blast changes the ground for shells, tanks and bots. Server and clients have to agree on it without sending the whole map.

**Approach.** The map comes from a seed and exists on both sides. It has up to 2,000 columns of half a stud. A column is a list of solid pieces, from bottom to top, and the gaps between them are caves. A blast cuts a range out of each column it touches. `TerrainLand.Subtract` in `Shared/Util/Match/TerrainShapes/TerrainLand.luau`:

```lua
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
```

Most code only needs the top of the ground. So the height of each column is stored beside the list, and only collisions look at the full rock.

## EditableMesh: drawing the ground

**Problem.** Thousands of parts are slow on phones, and rebuilding the ground after each blast is visible.

**Approach.** `Arena/View/GroundMesh.luau` builds five [editable meshes](https://create.roblox.com/docs/reference/engine/classes/EditableMesh): earth, burnt edge, grass and two for its decoration. One mesh may have 20,000 triangles at most, which is why it is not a single one. After a blast only the points near the crater move. A finished mesh is replaced by a copy that cannot grow, because the engine counts every mesh that can grow as a full one:

```lua
function GroundMesh.Freeze(m: EditableMesh): EditableMesh?
	local ok, frozen = pcall(function()
		return AssetService:CreateEditableMeshAsync(Content.fromObject(m), { FixedSize = true })
	end)
	return if ok and frozen then frozen else nil
end
```

**Limits.** If the engine gives no mesh, the ground is built from parts instead.

## Shots as a timeline

**Problem.** Some weapons split, bounce, dig or drop things for several seconds. The result must be the same for everybody and must come from the server.

**Approach.** The server simulates the whole shot on a copy of the ground and the tanks before anything is shown. The result is a list of flight paths and blasts with times. The server then plays this list for real, and the clients draw it. A weapon picks one of 29 behaviours, and each is a small file in `Modules/Weapons/Behaviors`. `ShotPlan.Build` in `Modules/Weapons/ShotPlan.luau`:

```lua
local ctx = PlanCore.New(input)
local behavior = BEHAVIORS[input.weapon.behavior] or BEHAVIORS[DEFAULT_BEHAVIOR]
behavior(ctx)
local plan = PlanCore.Run(ctx)
```

`Shared/Util/Match/Ballistics.luau` moves shells in fixed steps of 1/60 second and sends every fourth position. A path therefore lasts equally long on every screen.

## Bots that use the real weapons

**Problem.** With wind, caves and 36 weapons there is no formula for a good shot.

**Approach.** A bot tries. `aim` in `Server/Services/Match/Round/BotService.luau` tests a rough grid of angles and powers with the same planner the players use, and then searches around the best result with half the step. That is about 58 simulated shots. All bots on a server share one budget for each frame, so several matches with bots do not make the server stutter:

```lua
local function throttle()
	local frame = frameNumber
	if frame ~= budgetFrame then
		budgetFrame, plansThisFrame, budgetStart = frame, 0, os.clock()
	end
	plansThisFrame += 1
	if plansThisFrame > BotConfig.PlansPerFrame or os.clock() - budgetStart > BotConfig.PlanBudgetSeconds then
		task.wait()
		throttle()
	end
end
```

The aim coach of the first match uses the same search to show a new player a shot that hits.

## A queue for all servers

**Problem.** One lobby rarely has enough players for a team match.

**Approach.** Every party becomes a ticket in [MemoryStoreService](https://create.roblox.com/docs/reference/engine/classes/MemoryStoreService). A ticket disappears on its own when its lobby stops renewing it. Only one lobby at a time may form matches for a mode. It takes a lock that runs out by itself, so a lobby that shuts down blocks nobody. `QueueStore.Lock` in `Modules/Match/QueueStore.luau`:

```lua
locks:UpdateAsync(mode, function(current: any): any
	if type(current) == "table" and current.owner ~= owner and (current.untilAt or 0) > QueueStore.Now() then
		held = false
		return nil
	end
	held = true
	return { owner = owner, untilAt = QueueStore.Now() + GLOBAL.LockSeconds }
end, GLOBAL.LockSeconds)
```

The lobby reserves a server with [TeleportService](https://create.roblox.com/docs/reference/engine/classes/TeleportService) and stores who plays there. The match server reads this list and waits for the players. The rules for forming a match are in `Modules/Match/Matchmaker.luau`, without any engine calls, and are also used for the queue inside one server.

**Limits.** Every call can fail. A failed poll is tried again, but if the list of players cannot be saved, the party has to queue once more.

## PolicyService: closed when in doubt

Paid crates may not be sold to everyone. `Modules/Economy/RandomItemPolicy.luau` allows them only after a clear answer from [PolicyService](https://create.roblox.com/docs/reference/engine/classes/PolicyService). An error counts as "not allowed":

```lua
local result = ok and type(info) == "table" and info.ArePaidRandomItemsRestricted == false
```

These players see a shop where medals buy fixed items.

## Sound mix

`Shared/Config/Core/SoundMixConfig.luau` holds the volume of every sound in one table, with a group for interface, arena, rewards and stickers. The music gets quieter for a moment when something big explodes, and a limiter on the [SoundGroup](https://create.roblox.com/docs/reference/engine/classes/SoundGroup) keeps loud moments from distorting.

## Python: images that can be tinted

`tools/scripts/tintable_image.py` turns a coloured button into a grey one that the game can colour itself, so one upload is enough for all colours. It reads and writes PNG files with the standard library only. The brightest tenth becomes white, otherwise every tint would look dull:

```python
lums = sorted(lum(k * 4) for k in range(w * h) if px[k * 4 + 3] > 200)
hi = lums[max(0, int(len(lums) * 0.9) - 1)] or 1
for k in range(w * h):
    i = k * 4
    px[i] = px[i + 1] = px[i + 2] = int(min(max(lum(i) / hi, 0), 1) ** 0.6 * 255)
```
