
-- Written mostly by @jlhklmn
-- Ragdoll is possible with the forum post as reference (I used it as a base and improved it)
-- Link to ragdoll forum: https://devforum.roblox.com/t/ragdoll-module-for-all-character/1747109/22

-- It probably isn't written neatly & most optimized since I just suck at coding overall but you can change stuff

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Module = {}
local RunCounter = {}

local SmoothUnragdoll = true -- Set this to false if you want to disable smooth unragdoll

-- Register collision group for ragdoll

PhysicsService:RegisterCollisionGroup("Ragdoll")
--PhysicsService:CollisionGroupSetCollidable("Ragdoll", "Players", false)

-- >>> FUNCTIONS (You can ignore)

function Ragdoll(Character : Model)
	local Humanoid: Humanoid = Character:WaitForChild("Humanoid", 3)
	assert(Humanoid, Character.Name.." isn't a Humanoid")
	if Humanoid.Health <= 0 then return end

	Character:SetAttribute("Ragdolled", true)
	Humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	Humanoid.AutoRotate = false
	Character.PrimaryPart.Massless = true

	for _, v in ipairs(Character:GetDescendants()) do
		if v:IsA("Motor6D") then
			-- Ignore Motor6Ds inside tools
			if v.Part1 ~= Character.PrimaryPart and v.Part0 ~= Character.PrimaryPart then
				if Humanoid.RigType == Enum.HumanoidRigType.R15 then
					v.Part1.CanCollide = true
				else
					if v.Part1 and Character:FindFirstChild(v.Part1.Name .. " Collider") then
						local Collider: Part = Character[v.Part1.Name .. " Collider"]
						Collider.CanCollide = true
						v.Part1.CollisionGroup = "Ragdoll"
					end
				end

				v.Enabled = false
			else
				local weld = Character.PrimaryPart:FindFirstChild("WeldConstraint")
				if weld then
					weld.Enabled = true
				end
				Character.PrimaryPart.CanCollide = false
			end
		end
	end
end


function Recover(Character : Model, Startup: boolean) -- Basically unragdoll
	local Humanoid: Humanoid = Character:WaitForChild("Humanoid", 3) -- Check if it's a character or not
	local HRP = Character:WaitForChild("HumanoidRootPart", 3)
	assert(Humanoid, Character.Name.." isnt a Humanoid")
	if Humanoid.Health <= 0 then return end -- Avoids error occur when script was ran on a dead character

	for _, v in ipairs(Character:GetDescendants()) do
		if v:IsA("Motor6D") then
			if v.Part1 ~= Character.PrimaryPart and v.Part0 ~= Character.PrimaryPart then
				if Humanoid.RigType == Enum.HumanoidRigType.R15 then -- Detects character rig type
					v.Part1.CanCollide = false
				else
					if v.Part1 and Character:FindFirstChild(v.Part1.Name .. " Collider") then
						local Collider: Part = Character[v.Part1.Name .. " Collider"]

						Collider.CanCollide = false
						v.Part1.CollisionGroup = "Players"
					end

				end
				v.Enabled = true
			else
				Character.PrimaryPart:FindFirstChild("WeldConstraint").Enabled = false
				Character.PrimaryPart.CanCollide = true
			end
		end
	end
	if SmoothUnragdoll == true and Startup ~= true then
		local params = RaycastParams.new() -- Raycast searches for any parts the character landed on
		params.FilterType = Enum.RaycastFilterType.Exclude -- if parts were found, it teleports the HRP upwards for smooth unragdoll
		params.FilterDescendantsInstances = {Character} -- (This may affect possible anticheat in game or cause glitches)

		local Raycast = Workspace:Raycast(HRP.Position, Vector3.new(0, -3.5, 0), params)

		if Raycast then
			local Pos = Raycast.Position + Vector3.new(0, 3, 0)
			HRP.CFrame = CFrame.new(Pos)
		end
	end -- If you want to disable this, you can set the 'SmoothUnragdoll' variable at the top of the script to false

	Humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	Character.PrimaryPart.Massless = false

	Character:SetAttribute("Ragdolled", false)
end

function ApplyKnockback(Character: Model, Direction: Vector3, Strength: number)
	local Humanoid: Humanoid = Character:FindFirstChild("Humanoid")
	if not Humanoid then return end

	if not tonumber(Strength) then Strength = 2 end -- Automatically sets knockback strength if not given (Default: 2)
	local PrimaryPart = Character.PrimaryPart
	if Character.Head and PrimaryPart ~= Character.Head then PrimaryPart = Character.Head end -- For smoother knockback looks
	local bv = Instance.new("BodyVelocity", PrimaryPart)
	bv.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
	bv.P = 2400
	bv.Velocity = Direction * Strength * (196.2/Workspace.Gravity) -- Scales with gravity
	bv.Name = "RagdollKnockback"
	game.Debris:AddItem(bv, 0.2) -- Delete BodyVelocity so it doesn't keeps flying
end

-- >>> MODULE FUNCTIONS

function Module:RigCharacter(Character : Model) -- Setups all the joints and stuff for a character (required before ragdolling)
	local Humanoid: Humanoid = Character:WaitForChild("Humanoid", 3) -- Check if it's a character or not
	assert(Humanoid, Character.Name.." isnt a Humanoid")

	if Character:HasTag("Ragdollable") then warn(Character.Name .. "is already rigged") return end -- Check if it's been setup or not

	Humanoid.BreakJointsOnDeath = false -- Makes death ragdoll possible
	Humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)

	RunCounter[Character] = 0

	local Thread

	Thread = Humanoid.Died:Connect(function() -- Death ragdoll
		
		
		
		for _, v in ipairs(Character:GetDescendants()) do
			if v:IsA("Motor6D") then
				if v.Part1 ~= Character.PrimaryPart and v.Part0 ~= Character.PrimaryPart then
					if Humanoid.RigType == Enum.HumanoidRigType.R15 then -- Detects character rig type
						v.Part1.CanCollide = true
					else

						if v.Part1 and Character:FindFirstChild(v.Part1.Name .. " Collider") then
							local Collider: Part = Character[v.Part1.Name .. " Collider"]
							Collider.CanCollide = true
							v.Part1.CollisionGroup = "Ragdoll"
						end

					end
					v:Destroy()
				else
					Character.PrimaryPart:FindFirstChild("WeldConstraint").Enabled = true
					Character.PrimaryPart.CanCollide = false
				end
			end
		end
		pcall(function() Character.PrimaryPart:ApplyImpulse(Vector3.new(0, 0, -45)) end)
		Thread:Disconnect() -- Makes script disable after running to avoid being ran a second time
	end)

	Character:AddTag("Ragdollable")
	Character:SetAttribute("Ragdolled", false)

	local WeldConstranint = Instance.new("WeldConstraint",Character.PrimaryPart)

	for _,v in pairs(Character:GetDescendants()) do
		if v:IsA("Motor6D") then
			local BallSocket = Instance.new("BallSocketConstraint",v.Part0)
			BallSocket.Name = "BC"
			if v.Part1 ~= Character.PrimaryPart and v.Part0 ~= Character.PrimaryPart then
				--v.Part1.CanCollide = false
				--v.Part0.CanCollide = false
			end

			local att1 = Instance.new("Attachment",v.Part0) att1.Name = "AttRag"
			local att2 = Instance.new("Attachment",v.Part1) att1.Name = "AttRag"
			att2.Position = v.C1.Position
			att1.WorldPosition= att2.WorldPosition

			BallSocket.LimitsEnabled = true
			BallSocket.TwistLimitsEnabled = true

			if Humanoid.RigType == Enum.HumanoidRigType.R6 then -- This entire if statement is just to set some limitations
				if string.find(v.Part1.Name, "Arm") then		-- for the arm and leg joints so they don't look too akward
					BallSocket.TwistLowerAngle = -75
					BallSocket.TwistUpperAngle = 75
					BallSocket.UpperAngle = 75
				else
					BallSocket.TwistLowerAngle = -55
					BallSocket.TwistUpperAngle = 55
					BallSocket.UpperAngle = 55
				end
			else
				if string.find(v.Part1.Name, "Hand") or string.find(v.Part1.Name, "Foot") then
					BallSocket.TwistLowerAngle = 0
					BallSocket.TwistUpperAngle = 0
					BallSocket.UpperAngle = 0
				end
			end

			BallSocket.Attachment0 = att1
			BallSocket.Attachment1 = att2

			if Humanoid.RigType == Enum.HumanoidRigType.R6 then -- Custom collider for R6 characters
				local Collider = Instance.new("Part", Character) -- (smoother ragdoll looks, although only R6 avatars)
				Collider.Name = v.Part1.Name .. " Collider"
				Collider.Anchored = false
				Collider.Transparency = 1
				Collider.CanCollide = false
				Collider.Size = v.Part1.Size * 0.6

				Collider.CustomPhysicalProperties = PhysicalProperties.new( -- avoids joints getting stuck on othr joints
					3.2, 0.2, 0.6 -- the low friction lets the body parts slide off each other and avoid stacking
				) -- the high density also kind of helps with avoiding the body parts moving when it's suppose to be stationary

				if v.Part1.Name == "Head" then
					Collider.Size = Vector3.new(1, 1, 1)
				end

				local Weld = Instance.new("Weld", Collider)
				Weld.Part0 = v.Part1
				Weld.Part1 = Collider
			end

			if v.Part0 == Character.PrimaryPart and v.Part1 ~= Character.PrimaryPart then
				WeldConstranint.Part0 = Character.PrimaryPart
				WeldConstranint.Part1 = v.Part1
				WeldConstranint.Enabled = false
			end
		end
	end

	if Players:GetPlayerFromCharacter(Character) then -- Checks if character is a player
		local ClientRagdoll = script.ClientRagdoll:Clone() -- Clones a copy of the client script required to run ragdolls
		ClientRagdoll.Parent = Character
	end

	Recover(Character, true)
end

function Module:Ragdoll(Character: Model, Knockback, Time: number) -- Put 'Time' as 0 to unragdoll instantly, put nil to ragdoll forever (until unragdoll)
	local Humanoid: Humanoid = Character:WaitForChild("Humanoid", 3) -- Check if it's a character or not
	assert(Humanoid, Character.Name.." isnt a Humanoid")
	if not Character:HasTag("Ragdollable") then return end -- Check if the character has already been rigged
	local PrimaryPart = Character.PrimaryPart
	if Time == 0 then
		Recover(Character)
	else
		Ragdoll(Character)
		if Knockback then -- put nil for 'Knockback' if you don't want ragdoll knockback
			ApplyKnockback(Character, Knockback.Direction, Knockback.Strength)
		end
		
		if tonumber(Time) then
			RunCounter[Character] += 1
			local RunCount = RunCounter[Character]
			if Time > 0 then -- Normal ragdoll countdown
				task.wait(Time)
			else -- Ragdoll countdown only starts when player is fully still and not moving
				repeat task.wait() until PrimaryPart.Velocity.Magnitude >= 0.5
				repeat task.wait() until PrimaryPart.Velocity.Magnitude < 0.5
				task.wait(math.abs(Time))
			end
			if RunCount == RunCounter[Character] then -- To avoid overlapping other ragdolls
				Recover(Character)
			end
		end
	end
end



function Module:Unragdoll(Character: Model) -- Put 'Time' as 0 to unragdoll instantly, put nil to ragdoll forever (until unragdoll)

	Recover(Character)

end

return Module