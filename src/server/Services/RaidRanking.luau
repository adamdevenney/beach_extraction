--!strict
-- RaidRanking.luau: which raids a party may join, and which of them suits it best.
-- Pure, and the same board always gives the same answer, whatever order its raids are stored in.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local MatchConfig = require(Shared:WaitForChild("Configs"):WaitForChild("MatchConfig"))
local State = require(script.Parent.RaidBoardState)

local RaidRanking = {}

-- `played` holds the raids any member of the party has entered recently.
function RaidRanking.isEligible(raid: State.Raid, partySize: number, played: { [string]: boolean }, now: number): boolean
	return State.phase(raid, now) ~= "Unlisted" and State.taken(raid) + partySize <= MatchConfig.MAX_OCCUPANTS and not played[raid.id]
end

-- 0 is the best. How far the party sizes in the raid are from this one, on average, in steps of MIX_BAND.
-- A raid with nobody in it comes last, so that nobody is sent somewhere empty for the sake of a perfect match.
function RaidRanking.mixBand(raid: State.Raid, partySize: number): number
	local players, difference = 0, 0
	for size, count in raid.mix do
		players += count
		difference += count * math.abs(size - partySize)
	end
	for _, ticket in raid.tickets do
		local seats = #State.liveUsers(ticket)
		players += seats
		difference += seats * math.abs(#ticket.users - partySize)
	end
	return if players == 0 then math.huge else math.floor(difference / players / MatchConfig.MIX_BAND)
end

-- Similar parties, then fuller, then the latest start, then the oldest, then the lowest id.
local function isBetter(a: State.Raid, b: State.Raid, partySize: number): boolean
	local bandA, bandB = RaidRanking.mixBand(a, partySize), RaidRanking.mixBand(b, partySize)
	if bandA ~= bandB then
		return bandA < bandB
	end
	local takenA, takenB = State.taken(a), State.taken(b)
	if takenA ~= takenB then
		return takenA > takenB
	end
	local startedA, startedB = a.startedAt or math.huge, b.startedAt or math.huge
	if startedA ~= startedB then
		return startedA > startedB
	elseif a.createdAt ~= b.createdAt then
		return a.createdAt < b.createdAt
	end
	return a.id < b.id
end

function RaidRanking.choose(raids: { State.Raid }, partySize: number, played: { [string]: boolean }, now: number): State.Raid?
	local best: State.Raid? = nil
	for _, raid in raids do
		if RaidRanking.isEligible(raid, partySize, played, now) and (not best or isBetter(raid, best, partySize)) then
			best = raid
		end
	end
	return best
end

return RaidRanking
