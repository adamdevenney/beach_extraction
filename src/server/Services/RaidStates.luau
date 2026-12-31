--!strict
-- RaidStates.luau: the current lifecycle state of each player, and the messages that show it to them.
-- Holds no rules and loads no raid service, so a lobby can use it. RaidService or LobbyService decides every change.

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Occupations = require(Shared:WaitForChild("Configs"):WaitForChild("Occupations"))
local ProfileService = require(script.Parent.ProfileService)

local RaidStates = {}

RaidStates.byPlayer = {} :: { [Player]: Types.PlayerRaidState }

local fillView: (Player, Types.PlayerRaidState) -> () = function(_player, _state) end

-- Set by the service that runs this server. Fills in what the server as a whole knows, just before each message.
function RaidStates.useView(fill: (Player, Types.PlayerRaidState) -> ())
	fillView = fill
end

function RaidStates.new(phase: Types.RaidPhase): Types.PlayerRaidState
	return {
		raidId = HttpService:GenerateGUID(false),
		cycleId = nil,
		cycle = nil,
		deployBlock = nil,
		raidNumber = 0,
		phase = phase,
		profile = "Loading",
		occupation = Occupations.DEFAULT,
		inventory = nil,
		starterAvailable = false,
		extractsRevealed = false,
		extracts = nil,
		raidStartedAt = 0,
		boarding = nil,
		lastRaid = nil,
	}
end

-- Every message to a client goes through here.
function RaidStates.send(remote: RemoteEvent, player: Player, ...: any)
	remote:FireClient(player, ...)
end

function RaidStates.push(player: Player, result: Types.ActionResult?)
	local state = RaidStates.byPlayer[player]
	if state and player.Parent then
		state.profile = ProfileService.status(player)
		fillView(player, state)
		RaidStates.send(Remotes.RaidStateUpdated, player, state, result)
	end
end

function RaidStates.isInPlay(state: Types.PlayerRaidState): boolean
	return state.phase == "Looting" or state.phase == "Boarding"
end

-- Does nothing if the player has already moved on from this raid.
function RaidStates.showResults(player: Player, state: Types.PlayerRaidState, summary: Types.RaidSummary)
	if RaidStates.byPlayer[player] == state and player.Parent then
		state.phase = "Results"
		RaidStates.send(Remotes.RaidResults, player, summary)
		RaidStates.push(player, nil)
	end
end

return RaidStates
