--!strict
-- Tunnels.luau: service tunnels under the upper garden terrace, joining the town road, courtyard and staff quarters.
-- The west and east runs are offset through a hub, so no one can see from end to end. Voids are cut by Ground.luau.

local Kit = require(script.Parent.Kit)
local Build = require(script.Parent.Build)
local Props = require(script.Parent.Props)
local Metrics = require(script.Parent.Metrics)

local S = Kit.S
local C = Metrics.Color
local T = 1.5 -- shell thickness
local LID = 14 -- top of the roof slab, which is the ridge walk above

local Tunnels = {}

-- Walls sit outside the walkable box given in Land.VOIDS.
local WALLS = {
	{ "WestS", -104, -262 - T, -20, -262 }, { "WestN", -104, -252, -20 - T, -252 + T },
	{ "HubW", -20 - T, -252, -20, -238 }, { "HubS", -20, -262 - T, 4 + T, -262 },
	{ "HubES", 4, -262, 4 + T, -250 }, { "HubEN", 4, -240, 4 + T, -238 },
	{ "EastS", 4 + T, -250 - T, 80 + T, -250 }, { "EastN", 4 + T, -240, 70, -240 + T },
	{ "RampE", 80, -250, 80 + T, -213 }, { "RampW", 70 - T, -240 + T, 70, -213 },
}
local FLOORS = {
	{ "West", -106, -262, -20, -252 }, { "Hub", -20, -262, 4, -236 }, { "East", 4, -250, 80, -240 }, { "Ramp", 70, -240, 80, -210 },
}
-- Roofs reach past the walls to cover the ground cut away beside them.
local ROOFS = {
	{ "West", -106, -267, -25, -247 }, { "Hub", -25, -267, 9, -238 }, { "East", 9, -255, 85, -235 }, { "Ramp", 65, -235, 85, -211 },
}

function Tunnels.build(ctx: Kit.Ctx)
	local model = Kit.model(ctx.root, "ServiceTunnels")
	for _, w in WALLS do
		Kit.box(model, `Wall{w[1]}`, w[2] :: number, -2, w[3] :: number, w[4] :: number, 10, w[5] :: number, S.Concrete)
	end
	for _, f in FLOORS do
		Kit.box(model, `Floor{f[1]}`, f[2] :: number, -3, f[3] :: number, f[4] :: number, 0, f[5] :: number, S.Concrete)
	end
	for _, r in ROOFS do
		Kit.box(model, `Roof{r[1]}`, r[2] :: number, 10, r[3] :: number, r[4] :: number, LID, r[5] :: number, S.Deck)
	end
	-- Mouths: an arch each, and rails where the roof slab ends above a drop.
	Kit.box(model, "PortalWestS", -106, -2, -267, -104, 10, -262, S.WallShade)
	Kit.box(model, "PortalWestN", -106, -2, -252, -104, 10, -247, S.WallShade)
	Build.arch(model, "z", -105.8, -104, -262, -252, 10, 5, S.WallShade)
	Kit.box(model, "PortalEastW", 65, -2, -213, 70, 10, -211, S.WallShade)
	Kit.box(model, "PortalEastE", 80, -2, -213, 85, 10, -211, S.WallShade)
	Build.arch(model, "x", -213, -211.2, 70, 80, 10, 5, S.WallShade)
	Kit.box(model, "RailWest", -106, LID, -267, -105, LID + Metrics.LOW_COVER, -247, S.Wall)
	Kit.box(model, "RailEastN", 65, LID, -212, 85, LID + Metrics.LOW_COVER, -211, S.Wall)
	Kit.box(model, "RailEastE", 84, LID, -235, 85, LID + Metrics.LOW_COVER, -212, S.Wall)
	Kit.box(model, "RailEastW", 65, LID, -233, 66, LID + Metrics.LOW_COVER, -212, S.Wall)

	Props.crate(model, "LaundryCarts", -78, -262, -72, -258.5, 0, Metrics.LOW_COVER, C.Steel)
	Props.crate(model, "Lockers", -48, -255, -42, -252, 0, 7, C.Petrol)
	Props.crate(model, "Boiler", -19, -261, -13, -255, 0, 8, C.Steel)
	Props.crate(model, "CrateStack", 30, -250, 36, -246.5, 0, Metrics.LOW_COVER, nil)
	Props.crate(model, "Generator", 54, -243.5, 61, -240, 0, 5, C.Concrete)
	for i, p in { { -90, -257 }, { -58, -257 }, { -8, -248 }, { 20, -245 }, { 46, -245 }, { 75, -232 } } do
		local lamp = Kit.box(model, `Lamp{i}`, p[1] - 1, 9.6, p[2] - 1, p[1] + 1, 10, p[2] + 1, { color = C.Ivory, collide = false, query = false, shadow = false, overlap = true })
		lamp.Material = Enum.Material.Neon
		local light = Instance.new("PointLight")
		light.Range, light.Brightness, light.Color, light.Shadows = 24, 1.1, Color3.fromRGB(255, 226, 180), false
		light.Parent = lamp
	end
	Build.site(ctx, "Loot", "TunnelHub", 0, 0.2, -259)
	Build.site(ctx, "Loot", "TunnelLockers", -45, 0.2, -258)
end

return Tunnels
