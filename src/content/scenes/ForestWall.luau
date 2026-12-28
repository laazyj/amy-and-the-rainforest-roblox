--!strict
-- scene:ForestWall: giant trunks standing shoulder to shoulder, topped with
-- two-tone canopies, nests and eggs, with one narrow gap just Amy's size.

local Story = require("../../core/Story")
local layout = require("../layout")

local at = layout.at

local zones: { [string]: Story.Zone } = {
	-- just inside the narrow gap between the giant trunks
	ForestGap = layout.zone(at(0, 5, 160), at(14, 12, 8)),
}

return {
	id = "ForestWall",
	spots = {} :: { [string]: Story.Spot },
	zones = zones,
	props = {} :: { [string]: Story.Prop },
	music = "music:field",
	ambience = "cue:ambience_field",
	-- the trunks and the gap through them
	bounds = layout.zone(at(0, 40, 155), at(190, 100, 20)),
	z = 150,
	gapHalfWidth = 6,
	-- which trees, counted out from the gap, carry nests on each side
	nests = { right = { 2, 5 }, left = { 5 } },
}
