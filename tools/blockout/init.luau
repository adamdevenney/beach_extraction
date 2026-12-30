--!strict
-- ResortBlockout: rebuilds the Sun-Bleached Resort blockout in the open place (Studio edit mode, command bar or MCP).
-- Replaces only instances marked GeneratedBy=ResortBlockout; anything else at a contract path is moved, never deleted.

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Kit = require(script.Kit)
local Beach = require(script.Beach)
local Clearance = require(script.Clearance)
local Arrival = require(script.Arrival)
local Hotel = require(script.Hotel)
local HotelUpper = require(script.HotelUpper)
local Plaza = require(script.Plaza)
local Service = require(script.Service)
local Marina = require(script.Marina)
local Extraction = require(script.Extraction)
local Garden = require(script.Garden)
local Greenery = require(script.Greenery)
local Ground = require(script.Ground)
local Promenade = require(script.Promenade)
local Spa = require(script.Spa)
local Staff = require(script.Staff)
local Survey = require(script.Survey)
local Tunnels = require(script.Tunnels)
local Villas = require(script.Villas)
local Placement = require(script.Placement)
local Validate = require(script.Validate)

local ResortBlockout = {}

ResortBlockout.VERSION = "0.2.0"

-- workspace container -> generated children it must hold (src/server/Services: ExtractionWorld, WorldQuery).
local CONTRACT: { [string]: { string } } = { Spawns = { "Beach" }, Landmarks = { "Yacht" }, Extracts = Extraction.NAMES }
-- Studio Baseplate-template parts that overlap the site (name -> ClassName); moved, never deleted.
local TEMPLATE: { [string]: string } = { Baseplate = "Part", SpawnLocation = "SpawnLocation" }

local function isGenerated(inst: Instance): boolean
	return inst:GetAttribute(Kit.ATTR) == Kit.TAG
end

local function container(name: string): Instance
	local found = workspace:FindFirstChild(name)
	if found then
		return found -- keep whatever the place already uses (Folder or Model)
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = workspace
	return folder
end

-- Moves hand-made objects off a contract path so WorldQuery resolves the generated one.
local function displace(child: Instance)
	local found = ServerStorage:FindFirstChild("ResortBlockoutDisplaced")
	local holder: Instance = if found then found else Instance.new("Folder")
	holder.Name = "ResortBlockoutDisplaced"
	holder.Parent = ServerStorage
	warn(`[ResortBlockout] moved {child:GetFullName()} to ServerStorage.ResortBlockoutDisplaced (not generated)`)
	child.Parent = holder
end

function ResortBlockout.clear(): number
	local removed = 0
	Ground.clear()
	for _, child in workspace:GetChildren() do
		if isGenerated(child) then
			child:Destroy()
			removed += 1
		end
	end
	for folderName, childNames in CONTRACT do
		local folder = workspace:FindFirstChild(folderName)
		for _, child in (if folder then folder:GetChildren() else {}) do
			if table.find(childNames, child.Name) and isGenerated(child) then
				child:Destroy()
				removed += 1
			end
		end
	end
	local spawns = workspace:FindFirstChild("Spawns")
	if spawns then
		Placement.clear(spawns, nil)
	end
	return removed
end

local function construct(): Model
	local removed = ResortBlockout.clear()
	local ctx: Kit.Ctx = {
		root = Instance.new("Model"),
		spawns = container("Spawns"),
		landmarks = container("Landmarks"),
		extracts = container("Extracts"),
	}
	for folderName, childNames in CONTRACT do
		for _, child in container(folderName):GetChildren() do
			if table.find(childNames, child.Name) then
				displace(child)
			end
		end
	end
	-- Template defaults bury the site: Baseplate's top is Y 0 (beach is -6); SpawnLocation sits inside the arcade.
	for name, className in TEMPLATE do
		local child = workspace:FindFirstChild(name)
		if child and child.ClassName == className and not isGenerated(child) then
			displace(child)
		end
	end

	local root = ctx.root
	root.Name = "ResortBlockout"
	root:SetAttribute(Kit.ATTR, Kit.TAG)
	root:SetAttribute("Version", ResortBlockout.VERSION)
	root:SetAttribute("BuiltAt", DateTime.now():ToIsoDate())
	Beach.build(ctx)
	Arrival.build(ctx)
	Hotel.build(ctx)
	HotelUpper.build(ctx)
	Plaza.build(ctx)
	Service.build(ctx)
	Marina.build(ctx)
	Garden.build(ctx)
	Tunnels.build(ctx)
	Promenade.build(ctx)
	Staff.build(ctx)
	Villas.build(ctx)
	Spa.build(ctx)
	Greenery.build(ctx)
	Ground.buildGuards(root)
	Ground.write()
	root.Parent = workspace
	Placement.build(ctx.spawns, root)
	Extraction.build(ctx.extracts)

	local yacht = ctx.landmarks:FindFirstChild("Yacht")
	if yacht and yacht:IsA("Model") then
		yacht.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- framed from spawn, 450 studs away
	end
	print(`[ResortBlockout] v{ResortBlockout.VERSION}: replaced {removed} generated instances`)
	return root
end

local function count(roots: { Instance }): (number, number)
	local parts, solid = 0, 0
	for _, root in roots do
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				parts += 1
				solid += if d.CanCollide then 1 else 0
			end
		end
	end
	return parts, solid
end

function ResortBlockout.validate(): number
	local roots: { Instance } = {}
	for _, name in { "ResortBlockout", "Spawns", "Landmarks", "Extracts" } do
		local inst = workspace:FindFirstChild(name)
		if inst then
			table.insert(roots, inst)
		end
	end
	local parts, solid = count(roots)
	local report = Validate.run(roots)
	local function add(passed: { string }, issues: { string })
		table.move(passed, 1, #passed, #report.passed + 1, report.passed)
		table.move(issues, 1, #issues, #report.issues + 1, report.issues)
	end
	add(Placement.validate())
	add(Extraction.validate(Placement.walkable))
	add(Clearance.run(workspace:FindFirstChild("ResortBlockout") or workspace))
	print(`[ResortBlockout] {parts} parts ({solid} collidable)`)
	for _, line in report.passed do
		print(`[ResortBlockout] ok  {line}`)
	end
	for _, line in report.issues do
		warn(`[ResortBlockout] ISSUE {line}`)
	end
	return #report.issues
end

function ResortBlockout.build(): number
	assert(not RunService:IsRunning(), "[ResortBlockout] stop the playtest: build runs in edit mode")
	local started, recording = pcall(function()
		return ChangeHistoryService:TryBeginRecording("ResortBlockout rebuild")
	end)
	local ok, err = pcall(construct)
	if started and recording then
		ChangeHistoryService:FinishRecording(
			recording,
			if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
		)
	end
	if not ok then
		error(`[ResortBlockout] build failed: {err}`)
	end
	return ResortBlockout.validate()
end

-- Rebuilds only the arrival points and loot containers. Yields while it checks that each can be reached.
function ResortBlockout.place(): number
	assert(not RunService:IsRunning(), "[ResortBlockout] stop the playtest: place runs in edit mode")
	local root = workspace:FindFirstChild("ResortBlockout")
	assert(root and isGenerated(root), "[ResortBlockout] build the resort first")
	local recording = ChangeHistoryService:TryBeginRecording("ResortBlockout placement")
	Placement.build(container("Spawns"), root)
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	return ResortBlockout.validate()
end

-- Rebuilds only the extraction markers other than Pier 3. Yields while it checks that each can be reached.
function ResortBlockout.extracts(): number
	assert(not RunService:IsRunning(), "[ResortBlockout] stop the playtest: extracts runs in edit mode")
	local recording = ChangeHistoryService:TryBeginRecording("ResortBlockout extractions")
	Extraction.build(container("Extracts"))
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end
	return ResortBlockout.validate()
end

-- Measures the finished island. Yields for several seconds while it finds walking routes.
function ResortBlockout.survey(): number
	local root = workspace:FindFirstChild("ResortBlockout")
	assert(root and isGenerated(root), "[ResortBlockout] build the resort first")
	local lines, issues = Survey.run(root)
	for _, line in lines do
		print(`[ResortBlockout] survey  {line}`)
	end
	for _, line in issues do
		warn(`[ResortBlockout] ISSUE {line}`)
	end
	return #issues
end

return ResortBlockout
