--!strict
-- RaidConfig.luau: timings, capacity and timeline of the shared raid. Read by the server and the HUD.
-- Every time is in seconds. Events are ordered from first to last.

export type RaidEvent = {
	id: string,
	remaining: number, -- fires once when this much time is left
	message: string,
}

local RaidConfig = {}

RaidConfig.DURATION = 480
RaidConfig.ADMISSION_WINDOW = 90
RaidConfig.MAX_PARTICIPANTS = 12
RaidConfig.MIN_PARTICIPANTS = 1

RaidConfig.PIER_REVEAL_SECONDS = 50 -- GDD: a clear Pier 3 route by 60s
RaidConfig.BOARDING_SECONDS = 5
RaidConfig.EXTRACT_RADIUS = 14

-- HUD escalation, by time left.
RaidConfig.WARNING_REMAINING = 120
RaidConfig.FINAL_REMAINING = 60
RaidConfig.CRITICAL_REMAINING = 30

RaidConfig.EVENTS = {
	{ id = "DeploymentOpen", remaining = RaidConfig.DURATION, message = "The last boat leaves in 8 minutes" },
	{
		id = "DeploymentClosed",
		remaining = RaidConfig.DURATION - RaidConfig.ADMISSION_WINDOW,
		message = "Deployment closed. No one else is coming",
	},
	{ id = "WeatherDeteriorating", remaining = 240, message = "The weather is turning" },
	{ id = "EvacuationWarning", remaining = RaidConfig.WARNING_REMAINING, message = "Emergency evacuation. Head for Pier 3" },
	{ id = "FinalEvacuation", remaining = RaidConfig.FINAL_REMAINING, message = "Final evacuation. One minute left" },
	{ id = "CriticalBoarding", remaining = RaidConfig.CRITICAL_REMAINING, message = "Board now" },
	{ id = "RaidExpired", remaining = 0, message = "The last boat has left" },
} :: { RaidEvent }

return RaidConfig
