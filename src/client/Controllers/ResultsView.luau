--!strict
-- ResultsView.luau: words for the results panel and for the last raid in the lobby.
-- Nothing is called saved until the server has confirmed it.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Items = require(Shared:WaitForChild("Configs"):WaitForChild("Items"))
local HudView = require(script.Parent:WaitForChild("HudView"))

local ResultsView = {}

ResultsView.SAVING = "Saving your items…"

local function itemNames(items: { Types.ItemInstance }): string
	local counts: { [string]: number }, order = {}, {}
	for _, item in items do
		if not counts[item.itemId] then
			table.insert(order, item.itemId)
		end
		counts[item.itemId] = (counts[item.itemId] or 0) + 1
	end
	local names = {}
	for _, itemId in order do
		local name = Items.get(itemId).displayName
		table.insert(names, if counts[itemId] > 1 then `{counts[itemId]}× {name}` else name)
	end
	return table.concat(names, ", ")
end

local function finds(count: number): string
	return `{count} {if count == 1 then "find" else "finds"}`
end

-- The title and body for one raid.
function ResultsView.describe(summary: Types.RaidSummary): (string, string)
	local items, extracted = summary.items, summary.outcome == "Extracted"
	local waiting = #items.banked + #items.kept
	if not summary.saved then
		return if extracted then "Extracted, not saved yet" else "Raid over, not saved yet",
			if extracted and #items.banked > 0
				then `Still trying to save {finds(#items.banked)}. They join your stash once that is confirmed.`
				elseif waiting > 0 then "Still trying to save the items you kept. They join your stash once that is confirmed."
				else "Still trying to save the result. You had no items to add to your stash."
	end
	local lines = { `{summary.cause or "Boarded"} after {summary.survivedSeconds}s` }
	if extracted then
		table.insert(
			lines,
			if #items.banked > 0
				then `Saved to your stash: {itemNames(items.banked)}`
				else "No finds this time, so nothing was added to your stash. The recovery kit was only on loan."
		)
		if #items.kept > 0 then
			table.insert(lines, `Equipment kept: {itemNames(items.kept)}`)
		end
		return `{HudView.BOAT} Extracted`, table.concat(lines, "\n")
	end
	if #items.kept > 0 then
		table.insert(lines, `Kept by insurance, saved to your stash: {itemNames(items.kept)}`)
	end
	if #items.lost > 0 then
		table.insert(lines, `Lost: {itemNames(items.lost)}`)
	elseif #items.kept == 0 then
		table.insert(lines, "You carried nothing of your own, so nothing was lost.")
	end
	return if summary.outcome == "MissedExtraction" then "Missed the evacuation" else "Lost at the resort", table.concat(lines, "\n")
end

-- One line for the lobby.
function ResultsView.lastRaid(raid: Types.LastRaid?): string
	if not raid then
		return ""
	elseif not raid.saved then
		return "Last raid not saved yet. Still trying…"
	elseif raid.outcome == "Extracted" then
		return if raid.banked > 0
			then `Last raid: {finds(raid.banked)} saved to your stash`
			else "Last raid: extracted with no finds to save"
	end
	return if raid.kept > 0 then "Last raid: your insured item was saved" else "Last raid: nothing was kept"
end

return ResultsView
