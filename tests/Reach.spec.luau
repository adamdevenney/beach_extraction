--!strict
-- Reach.spec.luau: loot and radio obstruction, on real parts and rays high above the map.

local CollectionService = game:GetService("CollectionService")
local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)
local Shared = game:GetService("ReplicatedStorage").Shared
local Reach = require(Shared.Reach)

local BASE = Vector3.new(0, 3000, 0) -- the floor
local STAND = 3

type Room = {
	folder: Folder,
	block: (Vector3, Vector3) -> Part,
	container: Model,
	character: (Vector3) -> Model,
}

local function part(parent: Instance, size: Vector3, at: Vector3): Part
	local p = Instance.new("Part")
	p.Anchored, p.Size, p.Position, p.Parent = true, size, BASE + at, parent
	return p
end

-- A floor with a container at its centre. Positions are relative to the floor.
local function room(run: (Room) -> ())
	local folder = Instance.new("Folder")
	folder.Parent = workspace
	part(folder, Vector3.new(60, 1, 60), Vector3.new(0, -0.5, 0))
	local container = Instance.new("Model")
	local body = part(container, Vector3.new(2.4, 1.6, 1.6), Vector3.new(0, 0.8, 0))
	Instance.new("ProximityPrompt").Parent = body
	container.PrimaryPart, container.Parent = body, folder
	local ok, err = pcall(
		run,
		{
			folder = folder,
			container = container,
			block = function(size: Vector3, at: Vector3)
				return part(folder, size, at)
			end,
			character = function(at: Vector3)
				local model = Instance.new("Model")
				local root = part(model, Vector3.new(2, 2, 1), at + Vector3.new(0, STAND, 0))
				root.Name = "HumanoidRootPart"
				model.Parent = folder
				return model
			end,
		} :: Room
	)
	folder:Destroy()
	assert(ok, tostring(err))
end

local function wall(r: Room): Part
	return r.block(Vector3.new(1, 12, 40), Vector3.new(4, 6, 0))
end

return {
	["a container in the open can be reached from every side, past its own geometry"] = function()
		room(function(r)
			part(r.container, Vector3.new(2.6, 0.4, 1.8), Vector3.new(0, 1.8, 0)).Name = "Lid"
			for angle = 0, 315, 45 do
				local at = CFrame.Angles(0, math.rad(angle), 0) * Vector3.new(6, 0, 0)
				assert(Reach.canReach(r.character(at), r.container), `{angle}`)
			end
		end)
	end,
	["a container behind a wall cannot be reached, however close"] = function()
		room(function(r)
			wall(r)
			for _, x in { 5.6, 7, 10 } do
				assert(not Reach.canReach(r.character(Vector3.new(x, 0, 0)), r.container), `{x}`)
			end
			assert(Reach.canReach(r.character(Vector3.new(2.5, 0, 0)), r.container), "the same room was refused")
		end)
	end,
	["an open doorway lets the player through, but not past its edge"] = function()
		room(function(r)
			r.block(Vector3.new(1, 12, 20), Vector3.new(4, 6, 13))
			r.block(Vector3.new(1, 12, 20), Vector3.new(4, 6, -13))
			r.block(Vector3.new(1, 3, 6), Vector3.new(4, 10.5, 0))
			assert(Reach.canReach(r.character(Vector3.new(7, 0, 0)), r.container))
			assert(not Reach.canReach(r.character(Vector3.new(5.6, 0, 10)), r.container))
		end)
	end,
	["floors separate storeys in both directions"] = function()
		room(function(r)
			r.block(Vector3.new(60, 1, 60), Vector3.new(0, 7, 0))
			assert(not Reach.canReach(r.character(Vector3.new(1, 7.5, 0)), r.container), "from above")
			assert(not Reach.canReach(r.character(Vector3.new(1, -8, 0)), r.container), "from below")
		end)
	end,
	["low cover does not block, but cover above the eyes does"] = function()
		room(function(r)
			local cover = r.block(Vector3.new(2, 3.5, 40), Vector3.new(2.7, 1.75, 0))
			local character = r.character(Vector3.new(5, 0, 0))
			assert(Reach.canReach(character, r.container))
			cover.Size, cover.Position = Vector3.new(2, 5.5, 40), BASE + Vector3.new(2.7, 2.75, 0)
			assert(not Reach.canReach(character, r.container))
		end)
	end,
	["decor, invisible guards and other people's bodies do not block"] = function()
		room(function(r)
			local solid = wall(r)
			local character = r.character(Vector3.new(7, 0, 0))
			solid.CanCollide = false
			assert(Reach.canReach(character, r.container), "decor")
			solid.CanCollide, solid.Transparency = true, 1
			assert(Reach.canReach(character, r.container), "guard")
			solid.Transparency = 0.5
			assert(not Reach.canReach(character, r.container), "a visible solid pane")
		end)
	end,
	["terrain blocks"] = function()
		room(function(r)
			local at = CFrame.new(BASE + Vector3.new(8, 6, 0))
			workspace.Terrain:FillBlock(at, Vector3.new(4, 12, 24), Enum.Material.Rock)
			task.wait() -- new terrain can be hit from the next frame
			local reached = Reach.canReach(r.character(Vector3.new(14, 0, 0)), r.container)
			workspace.Terrain:FillBlock(at, Vector3.new(12, 20, 32), Enum.Material.Air)
			assert(not reached)
		end)
	end,
	["a target without a prompt or a character without a body is refused"] = function()
		room(function(r)
			local character = r.character(Vector3.new(5, 0, 0))
			assert(not Reach.canReach(Instance.new("Model"), r.container))
			r.container:ClearAllChildren()
			assert(not Reach.canReach(character, r.container))
		end)
	end,
	["the server refuses loot through a wall and leaves it for someone who can reach it"] = function()
		local server = FakeServer.new(FakeStore.new())
		local a, b = server.startRaid("A"), server.startRaid("B")
		a.walledOff = true
		for _, id in { "Hotel", "Starter" } do
			local ok, reason = server.open(a, id)
			assert(not ok and reason == "Obstructed", `{id}: {reason}`)
		end
		assert(#server.items(a) == 0 and not server.containers[4].opened and server.state(a).starterAvailable)
		assert(server.open(b, "Hotel"))
		a.walledOff = false
		local ok, reason = server.open(a, "Hotel")
		assert(not ok and reason == "TakenByOther" and #server.items(b) == 1)
	end,
	["simultaneous valid claims on one container still have one owner"] = function()
		local server = FakeServer.new(FakeStore.new())
		local players = {}
		for i = 1, 6 do
			table.insert(players, (server.startRaid(`P{i}`)))
		end
		local won = 0
		for _, player in players do
			task.spawn(function()
				won += if server.open(player, "Hotel") then 1 else 0
			end)
		end
		local held = 0
		for _, player in players do
			held += #server.items(player)
		end
		assert(won == 1 and held == 1, `{won} claims, {held} items`)
	end,
	["every container and radio in the map can be reached from somewhere nearby"] = function()
		local ray = RaycastParams.new()
		ray.RespectCanCollide, ray.IgnoreWater = true, true
		local checked = 0
		for _, tag in Reach.TAGS do
			for _, target in CollectionService:GetTagged(tag) do
				local body = Reach.body(target) :: BasePart
				local reachable = false
				for angle = 0, 345, 15 do
					for _, distance in { 3.5, 5, 7 } do
						local at = body.Position + CFrame.Angles(0, math.rad(angle), 0) * Vector3.new(distance, 2, 0)
						local ground = workspace:Raycast(at, Vector3.new(0, -8, 0), ray)
						reachable = reachable
							or (ground ~= nil and Reach.isClear(ground.Position + Vector3.new(0, STAND, 0), body, { target }))
					end
				end
				assert(reachable, target:GetFullName())
				checked += 1
			end
		end
		assert(checked >= 62, `{checked} targets`)
	end,
}
