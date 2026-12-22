--!strict
-- Departure.luau: decides what leaving mid-raid costs. Roblox may remove players before or after BindToClose runs,
-- so an unexplained departure waits briefly for a shutdown notice before it counts as a disconnect.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))

export type Departure = {
	closeReason: Enum.CloseReason?,
	sleep: (number) -> (),
}

local GRACE_SECONDS = 5
local POLL_SECONDS = 0.25

local Departure = {}

function Departure.new(sleep: (number) -> ()): Departure
	return { closeReason = nil, sleep = sleep }
end

function Departure.close(departure: Departure, reason: Enum.CloseReason)
	departure.closeReason = reason
end

-- Yields for up to GRACE_SECONDS.
function Departure.outcome(departure: Departure, phase: Types.RaidPhase): Types.RaidOutcome
	if phase == "Deploying" then
		return "DeployFailed"
	end
	local waited = 0
	while not departure.closeReason and waited < GRACE_SECONDS do
		departure.sleep(POLL_SECONDS)
		waited += POLL_SECONDS
	end
	-- ServerEmpty means the last player chose to leave. Treating it as a shutdown would let solo players dodge losses.
	if not departure.closeReason or departure.closeReason == Enum.CloseReason.ServerEmpty then
		return "Died"
	end
	return "Shutdown"
end

return Departure
