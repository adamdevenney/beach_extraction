--!strict
-- RaidView.luau: every part of the HUD that only means something on an island. A lobby builds none of it.

local Types = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Types"))
local BoardButton = require(script.Parent:WaitForChild("BoardButton"))
local ExtractView = require(script.Parent:WaitForChild("ExtractView"))
local HudView = require(script.Parent:WaitForChild("HudView"))
local LootView = require(script.Parent:WaitForChild("LootView"))
local PromptReach = require(script.Parent:WaitForChild("PromptReach"))
local RaidClock = require(script.Parent:WaitForChild("RaidClock"))

export type RaidView = {
	update: (state: Types.PlayerRaidState?) -> (), -- nil while out of a raid
	zone: () -> string?, -- the open extraction the player stands in
}

type Actions = { open: (containerId: string) -> (), call: (extractId: string) -> () }

local RaidView = {}

function RaidView.build(hud: HudView.Hud, notify: (string) -> (), actions: Actions): RaidView
	local showClock = RaidClock.build(hud.gui)
	local extracts = ExtractView.build(hud.gui, notify)
	local showBoard = BoardButton.build(hud.extractButton, extracts)
	ExtractView.onRadio(actions.call)
	LootView.start(actions.open)
	return {
		update = function(state)
			PromptReach.update(state ~= nil)
			showClock(if state and state.cycle then state.cycle.endsAt else nil)
			LootView.showStarter(state ~= nil and state.starterAvailable)
			extracts.update(state)
			showBoard(state)
		end,
		zone = extracts.zone,
	}
end

function RaidView.none(hud: HudView.Hud): RaidView
	hud.extractButton.Visible = false
	return {
		update = function() end,
		zone = function()
			return nil
		end,
	}
end

return RaidView
