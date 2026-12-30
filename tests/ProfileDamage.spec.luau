--!strict
-- ProfileDamage.spec.luau: malformed saved profiles, loaded through the real session and profile services.
-- Each one must be refused, and the record must stay exactly as it was, also after the player leaves.

local Services = game:GetService("ServerScriptService").Server.Services
local ProfileSchema = require(Services.ProfileSchema)
local ProfileSession = require(Services.ProfileSession)
local FakeServer = require(script.Parent.FakeServer)
local FakeStore = require(script.Parent.FakeStore)

local KEY = "Test"

-- A profile as version 1 saves it, in the middle of a raid. Written out by hand, so a change of format shows.
local function savedData(): any
	return {
		version = 1,
		currency = 75,
		occupation = "Bellhop",
		raidsStarted = 3,
		successfulExtracts = 2,
		stash = { { uid = "ring", itemId = "SignetRing" } },
		loadout = { "knife" },
		settledRaids = { "old" },
		raid = {
			raidId = "raid",
			committed = { { uid = "knife", itemId = "BasicKnife" } },
			insured = { uid = "watch", itemId = "GoldWatch" },
		},
	}
end

local function same(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in a do
		if not same(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local DAMAGE: { [string]: (any) -> () } = {
	["raid is not a table"] = function(d)
		d.raid = "raid"
	end,
	["raid is false"] = function(d)
		d.raid = false
	end,
	["raid has no id"] = function(d)
		d.raid.raidId = nil
	end,
	["raid id is a number"] = function(d)
		d.raid.raidId = 7
	end,
	["reserved equipment is missing"] = function(d)
		d.raid.committed = nil
	end,
	["a reserved item has no uid"] = function(d)
		d.raid.committed[1].uid = nil
	end,
	["a reserved item is unknown"] = function(d)
		d.raid.committed[1].itemId = "Nonsense"
	end,
	["insured item is false"] = function(d)
		d.raid.insured = false
	end,
	["insured item is empty"] = function(d)
		d.raid.insured = {}
	end,
	["insured item disagrees with its reservation"] = function(d)
		d.raid.insured = { uid = "knife", itemId = "GoldWatch" }
	end,
	["insured item is also in the stash"] = function(d)
		d.raid.insured = { uid = "ring", itemId = "SignetRing" }
	end,
	["the raid has already been settled"] = function(d)
		d.settledRaids = { "raid" }
	end,
	["settled raids are keyed by name, which hides the active one"] = function(d)
		d.settledRaids = { first = "raid" }
	end,
	["the stash is keyed by name"] = function(d)
		d.stash = { ring = d.stash[1] }
	end,
	["the stash is missing"] = function(d)
		d.stash = nil
	end,
	["the loadout holds a number"] = function(d)
		d.loadout = { 5 }
	end,
	["the occupation is unknown"] = function(d)
		d.occupation = "Pirate"
	end,
	["the version is a string"] = function(d)
		d.version = "1"
	end,
	["the version is newer than this server"] = function(d)
		d.version = ProfileSchema.VERSION + 1
	end,
}

return {
	["a version 1 profile loads and saves back unchanged"] = function()
		local profile, reason = ProfileSchema.decode(savedData())
		assert(profile, reason)
		assert(same(ProfileSchema.encode(profile), savedData()), "the saved format changed")
		local raid = assert(profile.holdings.raid)
		assert(raid.committed[1].ownership == "Personal" and raid.inventory.insuredUid == "watch")
		assert(#raid.inventory.items == 2 and raid.inventory.items[2].ownership == "Scavenged")
	end,
	["an interrupted version 1 raid is recovered once"] = function()
		local store = FakeStore.new()
		store.write(KEY, { revision = 4, writer = "gone", data = savedData() })
		for _ = 1, 2 do
			local session = store.mustOpen(KEY)
			assert(session.profile.currency == 75 and session.profile.successfulExtracts == 2)
			assert(FakeServer.stashIs(store.read(KEY), { "ring", "knife", "watch" }))
			assert(store.read(KEY).data.raid == nil and table.find(store.read(KEY).data.settledRaids, "raid"))
			assert(ProfileSession.save(store.deps, session, true))
		end
	end,
	["a malformed profile is refused and never overwritten"] = function()
		for name, damage in DAMAGE do
			local store = FakeStore.new()
			local record = { revision = 4, writer = "gone", data = savedData() }
			damage(record.data)
			store.write(KEY, record)
			local before = store.read(KEY)
			local session, reason, refused = ProfileSession.open(store.deps, KEY, "me", FakeStore.USER_ID)
			assert(session == nil and reason and refused, `{name}: expected a refusal, got {reason}`)
			assert(same(store.read(KEY), before), `{name}: the refused record was changed`)

			local server = FakeServer.new(store)
			local player = server.join(KEY)
			assert(server.profiles.status(player) == "Invalid" and server.profiles.get(player) == nil, name)
			assert(not server.raids.deploy(player), `{name}: deployed without a profile`)
			store.advance(60)
			server.leave(player)
			store.advance(60)
			assert(server.profiles.isIdle() and same(store.read(KEY), before), `{name}: leaving changed the record`)
		end
	end,
	["a malformed record or lock is never replaced with a new profile"] = function()
		local records: { [string]: unknown } = {
			text = "text",
			["no revision"] = { data = savedData() },
			["no data"] = { revision = 4 },
			["lock without a time"] = { revision = 4, data = savedData(), lock = { id = "other" } },
			["lock is a flag"] = { revision = 4, data = savedData(), lock = true },
		}
		for name, record in records do
			local store = FakeStore.new()
			store.write(KEY, record)
			local before = store.read(KEY)
			assert(store.open(KEY) == nil, `{name}: opened`)
			assert(same(store.read(KEY), before), `{name}: the record was changed`)
		end
	end,
}
