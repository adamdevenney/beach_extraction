--!strict
-- FakeTypes.luau: what the simulated players and servers of FakeServer.luau look like to a spec.

local Services = game:GetService("ServerScriptService").Server.Services
local Types = require(game:GetService("ReplicatedStorage").Shared.Types)
local ExtractionPlan = require(Services.ExtractionPlan)
local LootTypes = require(Services.LootWorld)
local Profile = require(Services.Profile)
local SpawnTypes = require(Services.SpawnWorld)

export type Signal = {
	Connect: (Signal, () -> ()) -> { Disconnect: () -> () },
	fire: () -> (),
}

export type Player = {
	key: string,
	UserId: number,
	Parent: boolean?,
	Died: Signal,
	CharacterRemoving: Signal,
	Kick: (Player, string) -> (),
	Position: Vector3, -- unset until the character is prepared or a test walks somewhere
	alive: boolean,
	atPier: boolean,
	characterGone: boolean?,
	walledOff: boolean?,
	zone: string?,
	humanoid: unknown,
	kicked: string?,
	result: Types.RaidSummary?,
	seen: { Types.ExtractView }?,
	stash: Types.StashView?,
	RequestStreamAroundAsync: ((Player, Vector3, number) -> ())?,
	requests: number?,
	streamed: Vector3?,
}

export type Spot = SpawnTypes.Spot & { clear: boolean, cover: number? }
export type Container = LootTypes.Container & { opened: boolean }

-- What a role connected to its server, and what it did to players.
export type Host = {
	handled: { [string]: (Player, unknown, unknown) -> (boolean, string?) },
	dismissed: { [Player]: string },
	handlers: { join: (Player) -> (), leave: (Player) -> (), close: (Enum.CloseReason) -> () }?,
	role: Types.ServerRole?,
	refused: string?,
}

type Action = (Player) -> (boolean, string?)
type Request = (Player, unknown, unknown) -> (boolean, string?)

export type Server = {
	modules: any, -- the cloned services, for a test that needs one not listed here
	host: Host,
	profiles: {
		get: (Player) -> Profile.Profile?,
		status: (Player) -> Types.ProfileStatus,
		isIdle: () -> boolean,
	},
	raids: {
		join: (Player) -> (),
		deploy: Action,
		returnToYacht: Action,
		startExtract: Request,
		callExtract: Request,
	},
	exit: {
		finish: (Player, Types.PlayerRaidState, Types.RaidOutcome, string?) -> (),
		close: (Enum.CloseReason) -> (),
	},
	cycle: typeof(require(Services.RaidCycle)),
	characters: {
		load: Action,
		remove: (Player) -> (),
		stream: (Player, Vector3, number) -> boolean,
	},
	stream: (Player, Vector3, number) -> boolean, -- the real request, for streaming tests
	spawns: typeof(require(Services.SpawnService)),
	spawnWorld: { canSee: (Vector3, Vector3) -> boolean },
	extraction: typeof(require(Services.ExtractionService)),
	loot: {
		generate: ({ Container }, number) -> { [string]: { container: Container, itemId: string, claimedBy: number? } },
		openContainer: (Player, Types.PlayerRaidState, unknown, unknown) -> (boolean, string?),
		insureItem: (Player, Types.PlayerRaidState, unknown) -> (boolean, string?),
		resetWorld: () -> (),
	},
	guard: { run: (Player, unknown, string, () -> (), () -> (boolean, string?)) -> () },
	stash: { open: Action },
	overrides: ExtractionPlan.Overrides,
	shown: { [string]: string },
	places: { [string]: Vector3 },
	spots: { Spot },
	containers: { Container },
	events: { { player: Player, id: unknown } },
	results: { Types.RaidSummary },
	loads: number, -- character loads, counted by specs that wrap characters.load
	state: (Player) -> Types.PlayerRaidState,
	join: (string) -> Player,
	removeCharacter: (Player) -> (),
	leave: (Player) -> (),
	startRaid: (string) -> (Player, string),
	open: (Player, string, string?) -> (boolean, string?),
	items: (Player) -> { Types.ItemInstance },
	find: (Player, string) -> string,
	insure: (Player, string?) -> (boolean, string?),
	board: (Player, string?) -> (boolean, string?),
	extract: (Player) -> (),
}

return {}
