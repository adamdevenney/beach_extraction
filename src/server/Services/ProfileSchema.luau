--!strict
-- ProfileSchema.luau: converts profiles to and from their saved form, with migration and validation.
-- Pure. Bad data is rejected with a reason, never repaired by guessing or replaced with defaults.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Configs = Shared:WaitForChild("Configs")
local Types = require(Shared:WaitForChild("Types"))
local Items = require(Configs:WaitForChild("Items"))
local Occupations = require(Configs:WaitForChild("Occupations"))
local Profile = require(script.Parent.Profile)

type SavedItem = { uid: string, itemId: string }
export type Data = { [string]: any }
export type Migration = (Data) -> Data

local MAX_ID_LENGTH = 64

-- MIGRATIONS[n] upgrades version n to n + 1. Append only: a shipped migration must never change.
local MIGRATIONS: { Migration } = {}

local ProfileSchema = {}

ProfileSchema.VERSION = #MIGRATIONS + 1

local function encodeItems(items: { Types.ItemInstance }): { SavedItem }
	local saved = {}
	for _, item in items do
		assert(item.ownership == "Personal", `{item.itemId} is {item.ownership} and must not be saved`)
		table.insert(saved, { uid = item.uid, itemId = item.itemId })
	end
	return saved
end

local function decodeItems(saved: { SavedItem }): { Types.ItemInstance }
	local items: { Types.ItemInstance } = {}
	for _, item in saved do
		table.insert(items, { uid = item.uid, itemId = item.itemId, ownership = "Personal" })
	end
	return items
end

local function isCount(value: unknown): boolean
	return type(value) == "number" and value >= 0 and value < 2 ^ 53 and value % 1 == 0
end

local function isId(value: unknown): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_ID_LENGTH
end

local function isIdList(value: unknown): boolean
	if type(value) ~= "table" then
		return false
	end
	for _, id in value :: { unknown } do
		if not isId(id) then
			return false
		end
	end
	return true
end

-- `seen` is shared between lists, so an item in both the stash and a raid is caught.
local function checkItems(value: unknown, seen: { [string]: boolean }): string?
	if type(value) ~= "table" then
		return "item list is missing"
	end
	for _, item in value :: { any } do
		if type(item) ~= "table" or not isId(item.uid) or type(item.itemId) ~= "string" then
			return "malformed item"
		elseif not Items.find(item.itemId) then
			return `unknown item {item.itemId}`
		elseif seen[item.uid] then
			return `item {item.uid} is owned twice`
		end
		seen[item.uid] = true
	end
	return nil
end

function ProfileSchema.validate(data: Data): string?
	if data.version ~= ProfileSchema.VERSION then
		return "wrong schema version"
	elseif not (isCount(data.currency) and isCount(data.raidsStarted) and isCount(data.successfulExtracts)) then
		return "bad currency or statistics"
	elseif not Occupations.parse(data.occupation) then
		return "unknown occupation"
	elseif not isIdList(data.loadout) or not isIdList(data.settledRaids) then
		return "bad id list"
	end
	local seen: { [string]: boolean } = {}
	local problem = checkItems(data.stash, seen)
	if problem or data.raid == nil then
		return problem
	elseif type(data.raid) ~= "table" or not isId(data.raid.raidId) then
		return "malformed raid"
	elseif table.find(data.settledRaids, data.raid.raidId) then
		return "raid is both active and settled"
	end
	local raidProblem = checkItems(data.raid.committed, seen)
	local insured = data.raid.insured
	if raidProblem or insured == nil then
		return raidProblem
	end
	for _, item in data.raid.committed do
		if type(insured) == "table" and item.uid == insured.uid then
			return if item.itemId == insured.itemId then nil else "insured item does not match its reservation"
		end
	end
	return checkItems({ insured }, seen)
end

-- One item, either among the reserved equipment or found in the raid.
local function encodeInsured(inventory: Types.RaidInventory): SavedItem?
	local uid = inventory.pendingInsuredUid or inventory.insuredUid
	for _, item in inventory.items do
		if item.uid == uid then
			assert(item.ownership ~= "Loaner", "a loaned item cannot be insured")
			return { uid = item.uid, itemId = item.itemId }
		end
	end
	return nil
end

-- Loaned items and uninsured finds are left out, so they never survive a crash.
function ProfileSchema.encode(profile: Profile.Profile): Data
	local holdings = profile.holdings
	local raid = holdings.raid
	return {
		version = ProfileSchema.VERSION,
		currency = profile.currency,
		occupation = profile.occupation,
		raidsStarted = profile.raidsStarted,
		successfulExtracts = profile.successfulExtracts,
		stash = encodeItems(holdings.stash),
		loadout = table.clone(holdings.loadout),
		settledRaids = table.clone(holdings.settledRaids),
		raid = if raid
			then {
				raidId = raid.raidId,
				committed = encodeItems(raid.committed),
				insured = encodeInsured(raid.inventory),
			}
			else nil,
	}
end

local function migrate(saved: Data, migrations: { Migration }): (Data?, string?)
	local version = saved.version
	if not isCount(version) or version < 1 then
		return nil, "missing schema version"
	elseif version > #migrations + 1 then
		return nil, `schema version {version} is newer than this server`
	end
	for i = version, #migrations do
		saved = migrations[i](saved)
		saved.version = i + 1
	end
	return saved, nil
end

-- `saved` is not kept, but migrations may change it. `migrations` is replaced only by tests.
function ProfileSchema.decode(saved: unknown, migrations: { Migration }?): (Profile.Profile?, string?)
	if type(saved) ~= "table" then
		return nil, "data is not a table"
	end
	local data, reason = migrate(saved :: Data, migrations or MIGRATIONS)
	if not data then
		return nil, reason
	end
	data.version = ProfileSchema.VERSION
	-- Fields added without a migration get defaults. A missing stash is damage, so it is not on this list.
	local defaults = ProfileSchema.encode(Profile.new())
	for _, field in { "currency", "occupation", "raidsStarted", "successfulExtracts", "loadout", "settledRaids" } do
		if data[field] == nil then
			data[field] = defaults[field]
		end
	end
	local problem = ProfileSchema.validate(data)
	if problem then
		return nil, problem
	end
	local profile = Profile.new()
	profile.currency = data.currency
	profile.occupation = data.occupation
	profile.raidsStarted = data.raidsStarted
	profile.successfulExtracts = data.successfulExtracts
	profile.holdings.stash = decodeItems(data.stash)
	profile.holdings.loadout = table.clone(data.loadout)
	profile.holdings.settledRaids = table.clone(data.settledRaids)
	if data.raid then
		local committed = decodeItems(data.raid.committed)
		local items, insured = table.clone(committed), data.raid.insured
		local reserved = false
		for _, item in committed do
			reserved = reserved or (insured ~= nil and item.uid == insured.uid)
		end
		if insured and not reserved then
			table.insert(items, { uid = insured.uid, itemId = insured.itemId, ownership = "Scavenged" })
		end
		profile.holdings.raid = {
			raidId = data.raid.raidId,
			committed = committed,
			inventory = { items = items, bagSlots = 0, insuredUid = if insured then insured.uid else nil },
		}
	end
	return profile, nil
end

return ProfileSchema
