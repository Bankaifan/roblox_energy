--!strict
-- Economy check (REVIEW.md): `lune run scripts/economy`. Reads the Config tables and plays the bots of sim/Sim on GameCore,
-- prints to the console and writes nothing. It answers: what a plant earns and when it pays back, how long the first grid
-- expansion takes for the campaign bots and for two slower players, what Premium Tariff and the boosters change, and what
-- solar at 10 % in the night is worth. The player bots are assumptions (see PLAYERS), not measurements of people.
local Sim = require("../sim/Sim")
local Formulas = require("../src/shared/Core/Formulas")
local Shop = require("../src/shared/Core/Shop")
local Plants = require("../src/shared/Config/Plants")
local Phases = require("../src/shared/Config/Phases")
local Weather = require("../src/shared/Config/Weather")
local Prestige = require("../src/shared/Config/Prestige")
local Catalogue = require("../src/shared/Config/Shop")

local SEEDS = { 1, 2, 3 }
local STARTS = { 0, 400, 560 } -- Morgen, Abend, Nacht (as scripts/balance)
local CAP = 3 * 3600 -- a run that has no expansion after 3 h counts as "not reached"
local MARKS = { 1e3, 1e4, 1e5, 1e6, 1e7 } -- run revenue marks on the way to the first expansion

-- clicks per second until crankUntil seconds of play, one purchase every `every` seconds, rank = shortest payback first.
local PLAYERS = {
	{ name = "optimal bot (8 clicks/s, buys every 1 s)", bot = Sim.BOTS.optimal },
	{
		name = "brisk player (4 clicks/s for 5 min, buys every 5 s)",
		bot = { clicks = 4, crankUntil = 300, every = 5, rank = true },
	},
	{
		name = "relaxed player (3 clicks/s for 2 min, buys every 10 s)",
		bot = { clicks = 3, crankUntil = 120, every = 10, rank = true },
	},
	{ name = "occasional bot (8 clicks/s for 1 min, buys every 20 s)", bot = Sim.BOTS.occasional },
	{ name = "child bot (8 clicks/s, buys the cheapest every 1 s)", bot = Sim.BOTS.child },
}

local function median(values: { number }): number
	local sorted = table.clone(values)
	table.sort(sorted)
	local middle = math.floor((#sorted + 1) / 2)
	return if #sorted % 2 == 0 then (sorted[middle] + sorted[middle + 1]) / 2 else sorted[middle]
end

-- What a buyer owns from the start, as the server would pass it into the env (Core/Shop.envValues).
local function bought(passes: { [string]: boolean }, sunshine: boolean, turbo: boolean): any
	local values = Shop.envValues({ passes = passes, boosters = {}, permanent = nil }, Catalogue, sunshine, turbo)
	return { income = values.income, boost = values.boost, skips = 0, storageFactor = values.storageFactor }
end

-- Minutes until the first grid expansion and until each revenue mark, over the seeds and start times (median; nil = not
-- reached within CAP in at least half of the runs).
local function firstExpansion(bot: any, buy: any?): (number?, number, number, { number? })
	local player = table.clone(bot)
	player.buy = buy
	local times: { number } = {}
	local marks: { { number } } = {}
	for index in MARKS do
		marks[index] = {}
	end
	for _, seed in SEEDS do
		for _, start in STARTS do
			local record = Sim.record()
			local state, time = Sim.fresh(), start
			local reached = 1
			while record.clock < CAP and state.level < 1 do
				state, time = Sim.play(player, state, seed, time, 10, record)
				while reached <= #MARKS and (state.level > 0 or state.runEarned >= MARKS[reached]) do
					table.insert(marks[reached], record.clock / 60)
					reached += 1
				end
			end
			table.insert(times, if state.level >= 1 then record.clock / 60 else math.huge)
		end
	end
	local markMedians: { number? } = {}
	for index, values in marks do
		markMedians[index] = if #values > #times / 2 then median(values) else nil
	end
	local middle = median(times)
	table.sort(times)
	return if middle < math.huge then middle else nil, times[1], times[#times], markMedians
end

local function minutes(value: number?): string
	return if value == nil or value == math.huge then "not reached" else string.format("%.1f min", value)
end

print("== 1. Average income per unit of nominal power (coins/s) ==")
local plan = { Solar = 0.382, Wind = 1.151, Grundlast = 1.129 }
for _, kind in { "Solar", "Wind", "Grundlast" } do
	local value = Formulas.expectedIncome(kind, Phases, Weather)
	print(string.format("%-10s %.3f (Bauplan %.3f)", kind, value, plan[kind]))
end

print("\n== 2. Plants: price, average income and payback of unit 1, 10 and 25 ==")
for _, plant in Plants do
	local income = plant.nominalPower * Formulas.expectedIncome(plant.kind, Phases, Weather)
	local line = string.format("%-14s %9d coins, %8.2f coins/s", plant.name, plant.baseCost, income)
	for _, owned in { 0, 9, 24 } do
		-- Milestones double the plant from unit 10 and 25 on; the payback counts the unit's own income at that point.
		local factor = 2 ^ Formulas.milestones(owned + 1)
		local seconds = Formulas.cost(plant.baseCost, owned) / (income * factor)
		line ..= string.format(", unit %d pays back in %.0f s", owned + 1, seconds)
	end
	print(line)
end

print("\n== 3. Solar in the night ==")
local day, energy, revenue, nightEnergy, nightRevenue = 0, 0, 0, 0, 0
for _, phase in Phases do
	day += phase.duration
	energy += phase.duration * phase.solar
	revenue += phase.duration * phase.solar * phase.price
	if phase.id == "Nacht" then
		nightEnergy = phase.duration * phase.solar
		nightRevenue = phase.duration * phase.solar * phase.price
	end
end
print(
	string.format(
		"night share of a solar day: %.1f %% of the energy, %.1f %% of the revenue",
		nightEnergy / energy * 100,
		nightRevenue / revenue * 100
	)
)

print(
	"\n== 4. First grid expansion ("
		.. Prestige[1].requiredRevenue
		.. " coins run revenue), median of "
		.. #SEEDS * #STARTS
		.. " runs =="
)
for _, player in PLAYERS do
	local middle, low, high, marks = firstExpansion(player.bot, nil)
	local line =
		string.format("%-56s %s (%s to %s); revenue marks", player.name, minutes(middle), minutes(low), minutes(high))
	for index, mark in MARKS do
		line ..= string.format(" %.0e: %s", mark, minutes(marks[index]))
	end
	print(line)
end

print("\n== 5. Purchases and the night rule: first expansion, median ==")
local night = Phases[#Phases]
local nightSolar = night.solar
for _, player in { PLAYERS[1], PLAYERS[3] } do
	print(player.name)
	local base = firstExpansion(player.bot, nil)
	local cases = {
		{ name = "Premium Tariff (sale x1.5)", buy = bought({ premium = true }, false, false) },
		{ name = "Turbo Feed-in running all the time (x2)", buy = bought({}, false, true) },
		{ name = "Sunshine Hour running all the time (x2)", buy = bought({}, true, false) },
		{ name = "Turbo and Sunshine Hour together, no Premium", buy = bought({}, true, true) },
		{ name = "Premium, Turbo and Sunshine Hour (the cap)", buy = bought({ premium = true }, true, true) },
	}
	print(string.format("  %-48s %s", "nothing bought", minutes(base)))
	for _, case in cases do
		local middle = firstExpansion(player.bot, case.buy)
		local factor = case.buy.income * case.buy.boost
		print(string.format("  %-48s %s (income x generation = x%.2f)", case.name, minutes(middle), factor))
	end
	night.solar = 0
	print(
		string.format(
			"  %-48s %s",
			"solar 0 % in the night instead of 10 %",
			minutes((firstExpansion(player.bot, nil)))
		)
	)
	night.solar = nightSolar
end

-- sim/Sim counts crankUntil from the start of play, so a bot that stops cranking never restarts after an expansion (0 coins,
-- no plants). Here the crank time starts again with every run, as a player would crank again.
print("\n== 6. Stages 1 to 6: minutes of play when each stage is reached (seed 1, Morgen start, cap 6 h) ==")
for _, player in { PLAYERS[1], PLAYERS[2], PLAYERS[3], PLAYERS[4] } do
	local bot = table.clone(player.bot)
	local record = Sim.record()
	local state, time = Sim.fresh(), 0
	local level = 0
	while record.clock < Sim.LIMIT and state.level < 6 do
		state, time = Sim.play(bot, state, 1, time, 10, record)
		if state.level > level then
			level = state.level
			bot.crankUntil = record.clock + player.bot.crankUntil
		end
	end
	local line = string.format("%-56s", player.name)
	for stage = 1, 6 do
		line ..= string.format(
			" %d: %s",
			stage,
			minutes(if record.stageAt[stage] then record.stageAt[stage] / 60 else nil)
		)
	end
	print(line)
end
