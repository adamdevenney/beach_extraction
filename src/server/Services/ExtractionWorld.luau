--!strict
-- ExtractionWorld.luau: finds the extraction markers in the map and shows their status there. Holds no rules.
-- Changing the marker itself lets every client see it without extra messages.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local WorldQuery = require(script.Parent.WorldQuery)

-- Studio contract: workspace.Extracts.<marker>, whose pivot is the centre of the boarding zone on the ground. Optional
-- parts inside: Beacon (a lamp), StatusBoard (a sign with TextLabels) and Radio (holding a ProximityPrompt).
local ExtractionWorld = {}

local OFF = Color3.fromRGB(70, 74, 76)
local AMBER = Color3.fromRGB(242, 190, 84)
local RESCUE = Color3.fromRGB(255, 90, 31)

local LOOKS: { [Types.ExtractStatus]: { text: string, color: Color3, lit: boolean } } = {
	Later = { text = "⛴ STAND BY", color = OFF, lit = false },
	NeedsRadio = { text = "⛴ CALL BY RADIO", color = OFF, lit = false },
	Incoming = { text = "⛴ ON ITS WAY", color = AMBER, lit = true },
	Open = { text = "⛴ BOARD HERE", color = RESCUE, lit = true },
	Closed = { text = "OUT OF SERVICE", color = OFF, lit = false },
}

function ExtractionWorld.position(marker: string): Vector3?
	return WorldQuery.position("Extracts", marker)
end

function ExtractionWorld.radio(marker: string): (Vector3?, Instance?)
	return WorldQuery.position("Extracts", marker, "Radio"), WorldQuery.part("Extracts", marker, "Radio")
end

function ExtractionWorld.show(marker: string, status: Types.ExtractStatus)
	local folder = workspace:FindFirstChild("Extracts")
	local model = if folder then folder:FindFirstChild(marker) else nil
	if not model then
		return
	end
	local look = LOOKS[status]
	local beacon, board, radio = model:FindFirstChild("Beacon"), model:FindFirstChild("StatusBoard"), model:FindFirstChild("Radio")
	if beacon and beacon:IsA("BasePart") then
		beacon.Color = look.color
		beacon.Material = if look.lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
	for _, label in if board then board:GetDescendants() else {} do
		if label:IsA("TextLabel") then
			label.Text = look.text
		end
	end
	local prompt = if radio then radio:FindFirstChildWhichIsA("ProximityPrompt") else nil
	if prompt then
		prompt.Enabled = status == "NeedsRadio"
	end
end

return ExtractionWorld
