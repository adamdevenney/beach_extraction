--!strict
-- ProfileSchema.spec.luau: saved form, migration and validation.
-- Damaged data must be refused with a reason, never replaced with defaults.

local Services = game:GetService("ServerScriptService").Server.Services
local Inventory = require(Services.Inventory)
local Profile = require(Services.Profile)
local ProfileSchema = require(Services.ProfileSchema)

local function sample(): (Profile.Profile, string)
	local profile = Profile.new()
	profile.currency, profile.raidsStarted, profile.occupation = 75, 3, "Bellhop"
	local knife = Inventory.create("BasicKnife", "Personal")
	profile.holdings.stash = { knife, Inventory.create("GoldWatch", "Personal") }
	assert(Inventory.selectLoadout(profile.holdings, { knife.uid }))
	return profile, knife.uid
end

local function refuses(data: any, part: string)
	local profile, reason = ProfileSchema.decode(data)
	assert(profile == nil and reason and string.find(reason, part, 1, true), `expected "{part}", got {reason}`)
end

return {
	["saving and loading keeps every field"] = function()
		local profile, knife = sample()
		local loaded = assert(ProfileSchema.decode(ProfileSchema.encode(profile)))
		assert(loaded.currency == 75 and loaded.raidsStarted == 3 and loaded.occupation == "Bellhop")
		assert(#loaded.holdings.stash == 2 and loaded.holdings.stash[1].uid == knife)
		assert(loaded.holdings.loadout[1] == knife)
	end,
	["an active raid saves only the reserved personal equipment"] = function()
		local profile, knife = sample()
		assert(Inventory.beginRaid(profile.holdings, "raid"))
		assert(Inventory.addFind(profile.holdings, Inventory.create("SignetRing", "Scavenged")))
		local data = ProfileSchema.encode(profile)
		assert(#data.raid.committed == 1 and data.raid.committed[1].uid == knife)
		assert(#data.stash == 1 and data.stash[1].itemId == "GoldWatch")
		assert(ProfileSchema.validate(data) == nil)
	end,
	["a loaned item in the stash cannot be saved"] = function()
		local profile = Profile.new()
		table.insert(profile.holdings.stash, Inventory.create("Bandage", "Loaner"))
		assert(not pcall(ProfileSchema.encode, profile))
	end,
	["migrations run in order from the saved version"] = function()
		local data = ProfileSchema.encode((sample()))
		data.version, data.currency, data.coins = 1, nil, 10
		local loaded, reason = ProfileSchema.decode(data, {
			function(old)
				old.gold, old.coins = old.coins * 2, nil
				return old
			end,
			function(old)
				old.currency, old.gold = old.gold + 1, nil
				return old
			end,
		})
		assert(loaded and loaded.currency == 21, `migration failed: {reason}`)
		assert(#loaded.holdings.stash == 2, "migration lost items")
	end,
	["fields added later get defaults"] = function()
		local data = ProfileSchema.encode((sample()))
		data.currency, data.settledRaids = nil, nil
		local loaded = assert(ProfileSchema.decode(data))
		assert(loaded.currency == 0 and #loaded.holdings.settledRaids == 0 and #loaded.holdings.stash == 2)
	end,
	["damaged data is refused"] = function()
		refuses("text", "not a table")
		refuses({}, "missing schema version")
		refuses({ version = 999 }, "newer")
		refuses({ version = 1 }, "item list is missing")
		local function damaged(change: (any) -> ())
			local data = ProfileSchema.encode((sample()))
			change(data)
			return data
		end
		refuses(
			damaged(function(d)
				d.currency = -1
			end),
			"currency"
		)
		refuses(
			damaged(function(d)
				d.currency = 0 / 0
			end),
			"currency"
		)
		refuses(
			damaged(function(d)
				d.stash[1].itemId = "Nonsense"
			end),
			"unknown item"
		)
		refuses(
			damaged(function(d)
				d.stash[2].uid = d.stash[1].uid
			end),
			"owned twice"
		)
		refuses(
			damaged(function(d)
				d.raid = { raidId = "r", committed = { d.stash[1] } }
			end),
			"owned twice"
		)
		refuses(
			damaged(function(d)
				d.raid, d.settledRaids = { raidId = "r", committed = {} }, { "r" }
			end),
			"both active and settled"
		)
	end,
}
