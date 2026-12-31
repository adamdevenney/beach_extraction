--!strict
-- MatchIndex.luau: which request each player of this server is in. A player is in one at most.
-- A request stays here until nothing about it can matter to that player any more.

local MatchRequest = require(script.Parent.MatchRequest)

type Request = MatchRequest.Request

export type Index = {
	add: (Request) -> (),
	of: (userId: number) -> Request?,
	find: (requestId: string) -> Request?,
	remove: (Request, userId: number) -> (), -- does nothing to a newer request of that player
	all: () -> { Request },
}

local MatchIndex = {}

function MatchIndex.new(): Index
	local byUser: { [number]: Request } = {}

	return {
		add = function(request)
			for _, userId in request.users do
				assert(not byUser[userId], "a player is already in a request")
				byUser[userId] = request
			end
		end,
		of = function(userId)
			return byUser[userId]
		end,
		find = function(requestId)
			for _, request in byUser do
				if request.id == requestId then
					return request
				end
			end
			return nil
		end,
		remove = function(request, userId)
			if byUser[userId] == request then
				byUser[userId] = nil
			end
		end,
		all = function()
			local seen: { [Request]: boolean }, requests: { Request } = {}, {}
			for _, request in byUser do
				if not seen[request] then
					seen[request] = true
					table.insert(requests, request)
				end
			end
			return requests
		end,
	}
end

return MatchIndex
