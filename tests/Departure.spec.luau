--!strict
-- Departure.spec.luau: leaving and shutdown can be reported in either order.
-- `sleep` is simulated, so shutdown can be announced at an exact moment.

local Departure = require(game:GetService("ServerScriptService").Server.Services.Departure)

-- Announces `reason` after `afterSeconds` of waiting. Returns the outcome and the time waited.
local function leave(phase: any, reason: Enum.CloseReason?, afterSeconds: number): (string, number)
	local waited = 0
	local departure
	departure = Departure.new(function(seconds)
		waited += seconds
		if reason and waited >= afterSeconds then
			Departure.close(assert(departure), reason)
		end
	end)
	if reason and afterSeconds == 0 then
		Departure.close(departure, reason)
	end
	return Departure.outcome(departure, phase), waited
end

return {
	["a disconnect with no shutdown counts as death"] = function()
		local outcome, waited = leave("Looting", nil, 0)
		assert(outcome == "Died" and waited == 5, `{outcome} after {waited}s`)
	end,
	["shutdown announced before the player is removed"] = function()
		local outcome, waited = leave("Boarding", Enum.CloseReason.DeveloperUpdate, 0)
		assert(outcome == "Shutdown" and waited == 0)
	end,
	["shutdown announced just after the player is removed"] = function()
		assert(leave("Looting", Enum.CloseReason.DeveloperShutdown, 2) == "Shutdown")
	end,
	["the last player leaving is not a shutdown"] = function()
		assert(leave("Looting", Enum.CloseReason.ServerEmpty, 1) == "Died")
	end,
	["leaving during deployment never costs equipment"] = function()
		local outcome, waited = leave("Deploying", nil, 0)
		assert(outcome == "DeployFailed" and waited == 0)
	end,
}
