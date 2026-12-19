--!strict
-- Visible cosmetics of a plot (Bauplan.md, sections 3 and 4): what other players see of a plot, as flags. Pure: the
-- caller passes the owned passes, the chosen cosmetics and the plot level; nothing is read from the game, the profile or
-- Roblox. This module only knows ids; the client draws the colours, and the server sends PlotPublic built here.
local Cosmetics = {}

-- The glow colours of the Neon Plants and the plot themes (eight designs and `season`, which follows the date), by id. The first of each is the default.
Cosmetics.NEON_COLOURS = { "green", "cyan", "magenta", "gold", "off" } -- "off" switches the glow off
Cosmetics.THEMES = { "classic", "desert", "night", "spring", "summer", "autumn", "halloween", "christmas", "season" }
-- The slots of SetCosmetic: the glow colour and the theme.
Cosmetics.SLOT_NEON = 1
Cosmetics.SLOT_THEME = 2

-- What a plot shows for the passes its owner has. neon is the chosen glow colour (nil without the pass); theme is the
-- chosen design ("classic" without the pass).
export type Flags = {
	founder: boolean, -- Founder Pack: the founder sign and the copper crank
	premium: boolean, -- Premium Tariff: the golden meter house
	vip: boolean, -- Grid VIP: the name tag and the glowing lines
	fireworks: boolean, -- Upgrade Fireworks: fireworks and a server message at each upgrade
	neon: string?, -- Neon Plants: the glow colour, nil without the pass
	neonOff: boolean, -- Neon Plants owned but the glow chosen off
	theme: string, -- Plot Themes: the design
	themed: boolean, -- Plot Themes owned: the plot shows the design (ground, fence and sign)
}

local function owns(passes: { [string]: any }, id: string): boolean
	return passes[id] == true
end

-- The chosen item of a slot when it is in the list, else nil. Saved keys may come back as text, so both are read.
local function chosen(choice: { [any]: any }, slot: number, list: { string }): string?
	local item = choice[slot]
	if item == nil then
		item = choice[tostring(slot)]
	end
	if type(item) == "string" and table.find(list, item) ~= nil then
		return item
	end
	return nil
end

-- The visual flags of a plot. A chosen colour or theme counts only with its pass and when it is in its list; otherwise
-- the default shows.
function Cosmetics.flags(passes: { [string]: any }, choice: { [any]: any }): Flags
	local neon: string? = nil
	local neonOff = false
	if owns(passes, "neon") then
		neon = chosen(choice, Cosmetics.SLOT_NEON, Cosmetics.NEON_COLOURS) or Cosmetics.NEON_COLOURS[1]
		if neon == "off" then
			neon = nil
			neonOff = true
		end
	end
	local theme = Cosmetics.THEMES[1]
	if owns(passes, "themes") then
		theme = chosen(choice, Cosmetics.SLOT_THEME, Cosmetics.THEMES) or theme
	end
	return {
		founder = owns(passes, "founder"),
		premium = owns(passes, "premium"),
		vip = owns(passes, "grid_vip"),
		fireworks = owns(passes, "fireworks"),
		neon = neon,
		neonOff = neonOff,
		theme = theme,
		themed = owns(passes, "themes"),
	}
end

-- Which crank a plot shows: the golden crank of S6 wins over the copper crank of the Founder Pack; else the plain one.
function Cosmetics.crankLook(founder: boolean, golden: boolean): string
	if golden then
		return "golden"
	end
	return if founder then "copper" else "plain"
end

-- The factor on the walk-in container's footprint and height: the Mega Battery shows a larger one. This is a looks factor
-- of its own (not the 1.5 of the storage): 1.25 leaves 3.25 studs to the control board (Assets.furniture). The
-- door stays the same size.
Cosmetics.MEGA_CONTAINER_SCALE = 1.25

function Cosmetics.containerScale(megaBattery: boolean): number
	return if megaBattery then Cosmetics.MEGA_CONTAINER_SCALE else 1
end

-- The prestige level as a whole number from 0. A missing, negative, NaN or infinite level counts as 0.
local function wholeLevel(value: any): number
	if type(value) ~= "number" or value ~= value or value < 1 or value == math.huge then
		return 0
	end
	return math.floor(value)
end

-- The pass a slot needs and its list of items.
local SLOTS = {
	[Cosmetics.SLOT_NEON] = { pass = "neon", items = Cosmetics.NEON_COLOURS },
	[Cosmetics.SLOT_THEME] = { pass = "themes", items = Cosmetics.THEMES },
}

-- SetCosmetic: the choice with `item` set in `slot`, or nil when the slot is unknown, the pass is not owned or the item
-- is not in the slot's list. Keys are kept as text (what a profile saves); the given choice is not changed.
function Cosmetics.choose(
	passes: { [string]: any },
	choice: { [any]: any },
	slot: number,
	item: string
): { [string]: string }?
	local entry = SLOTS[slot]
	if entry == nil or not owns(passes, entry.pass) or table.find(entry.items, item) == nil then
		return nil
	end
	local result: { [string]: string } = {}
	for key, value in choice do
		if type(value) == "string" then
			result[tostring(key)] = value
		end
	end
	result[tostring(slot)] = item
	return result
end

-- The item after `current` in the slot's list (the first when `current` is not in it); nil for an unknown slot.
function Cosmetics.nextItem(slot: number, current: string?): string?
	local entry = SLOTS[slot]
	if entry == nil then
		return nil
	end
	local at = if current ~= nil then table.find(entry.items, current) else nil
	return entry.items[((at or 0) % #entry.items) + 1]
end

-- RGB (0 to 255) of each glow colour.
local NEON_RGB = {
	green = { 60, 255, 120 },
	cyan = { 60, 230, 255 },
	magenta = { 255, 60, 220 },
	gold = { 255, 200, 40 },
}

function Cosmetics.neonRgb(id: string): { number }
	return NEON_RGB[id] or NEON_RGB[Cosmetics.NEON_COLOURS[1]]
end

-- The designs of Plot Themes: ground (the border strip, with the name of its Roblox material), fence (posts and rails) and
-- sign (the name board), RGB.
local THEME_LOOKS = {
	classic = { material = "Grass", ground = { 96, 150, 70 }, fence = { 150, 110, 70 }, sign = { 190, 150, 100 } },
	desert = { material = "Sand", ground = { 214, 180, 120 }, fence = { 170, 100, 60 }, sign = { 232, 120, 70 } },
	night = { material = "Grass", ground = { 40, 56, 96 }, fence = { 70, 80, 120 }, sign = { 20, 28, 56 } },
	spring = { material = "LeafyGrass", ground = { 110, 190, 80 }, fence = { 240, 240, 235 }, sign = { 230, 150, 180 } },
	summer = { material = "Sand", ground = { 230, 210, 150 }, fence = { 240, 240, 240 }, sign = { 40, 170, 190 } },
	autumn = { material = "Grass", ground = { 150, 120, 50 }, fence = { 120, 80, 50 }, sign = { 200, 110, 40 } },
	halloween = { material = "Ground", ground = { 70, 52, 40 }, fence = { 40, 36, 44 }, sign = { 90, 40, 120 } },
	christmas = { material = "Snow", ground = { 240, 244, 250 }, fence = { 235, 235, 240 }, sign = { 180, 30, 40 } },
}

function Cosmetics.themeLook(id: string): { material: string, ground: { number }, fence: { number }, sign: { number } }
	return THEME_LOOKS[id] or THEME_LOOKS[Cosmetics.THEMES[1]]
end

-- S5 blade tips: the tip cap of one blade (length along its local X axis, sizeX). `hubAlong` is where the hub lies on the
-- blade's X axis, measured from the blade centre (studs, positive = towards +X). The cap sits on the end that is farther
-- from the hub and is a tenth of the blade long. The blade mesh tapers to a thin wing that sits off the centre of its
-- bounding box (measured on the wind turbine blade: thickness 0.33 and chord 0.36 of the box, centre at -0.15 / +0.30 of
-- it), so the cap hugs that tip instead of filling the box. Returns the cap size and its offset on X, Y and Z.
function Cosmetics.bladeTip(
	sizeX: number,
	sizeY: number,
	sizeZ: number,
	hubAlong: number
): { size: { number }, offset: number, offsetY: number, offsetZ: number }
	local length = sizeX * 0.1
	local sign = if hubAlong > 0 then -1 else 1
	return {
		size = { length, sizeY * 0.33, sizeZ * 0.36 },
		offset = sign * (sizeX / 2 - length / 2),
		offsetY = -0.15 * sizeY,
		offsetZ = 0.3 * sizeZ,
	}
end

-- Upgrade Fireworks: true when a grid expansion happened (the level went up) and the owner has the pass.
function Cosmetics.fireworksDue(before: any, after: any, fireworks: boolean): boolean
	return fireworks and wholeLevel(after) > wholeLevel(before)
end

-- The Notice payload of an expansion with fireworks: a Locale key and its values, each client words it in its language.
function Cosmetics.expansionNotice(owner: string, level: any): { key: string, args: { owner: string, level: number } }
	return { key = "notice.expansion", args = { owner = owner, level = wholeLevel(level) } }
end

-- The PlotPublic payload of one plot: the owner's name (the plot model carries it), the level, the count of each plant
-- (only numbers are copied) and the visual flags. Nothing else of the run leaves the server.
function Cosmetics.publicState(
	owner: string,
	level: any,
	plants: { [any]: any },
	passes: { [string]: any },
	choice: { [any]: any }
): { [string]: any }
	local counts: { [number]: number } = {}
	for index, count in plants do
		if type(index) == "number" and type(count) == "number" and count == count then
			counts[index] = math.floor(count)
		end
	end
	return {
		owner = owner,
		level = wholeLevel(level),
		plants = counts,
		cosmetics = Cosmetics.flags(passes, choice),
	}
end

-- PlotPublic goes out at most once per plot in `every` seconds (Effects.plotPublicSeconds). True when `last`, the time
-- of the previous send, is nil (none yet) or `every` seconds or more before `now`.
function Cosmetics.publicDue(last: number?, now: number, every: number): boolean
	return last == nil or now - last >= every
end

return Cosmetics
