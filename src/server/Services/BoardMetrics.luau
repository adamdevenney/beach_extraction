--!strict
-- BoardMetrics.luau: counts what BoardStore does, for matchmaking diagnostics. Nothing is logged or sent anywhere.
-- Names come from fixed sets, never from players, tickets or raids, so the table stays small.

export type Metrics = {
	counts: { [string]: number },
	elapsedTotal: number,
	elapsedMax: number,
	bytes: number, -- RaidBoardState.cost of the last board written
	bytesMax: number,
	transformsMax: number, -- in one request. Above 1 means another server wrote first
}

local ELAPSED_LIMITS = { 0.1, 0.25, 0.5, 1, 2, 5 }

local BoardMetrics = {}

function BoardMetrics.new(): Metrics
	return { counts = {}, elapsedTotal = 0, elapsedMax = 0, bytes = 0, bytesMax = 0, transformsMax = 0 }
end

function BoardMetrics.add(metrics: Metrics, name: string)
	metrics.counts[name] = (metrics.counts[name] or 0) + 1
end

function BoardMetrics.elapsed(metrics: Metrics, seconds: number)
	metrics.elapsedTotal += seconds
	metrics.elapsedMax = math.max(metrics.elapsedMax, seconds)
	for _, limit in ELAPSED_LIMITS do
		if seconds <= limit then
			BoardMetrics.add(metrics, `elapsed.{limit}`)
			return
		end
	end
	BoardMetrics.add(metrics, "elapsed.more")
end

function BoardMetrics.size(metrics: Metrics, bytes: number)
	metrics.bytes = bytes
	metrics.bytesMax = math.max(metrics.bytesMax, bytes)
end

return BoardMetrics
