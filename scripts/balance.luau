--!strict
-- Balance campaign (Bauplan.md, section 2, Z1 to Z11): the bots of sim/Sim over 9 seeds and 3 start times.
-- Writes docs/balance/report.md. Status uses the ranges of docs/balance/tolerances.md (median of each figure);
-- tests/test_balance_report.py fails in make check when a committed value leaves its range.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local stdio = require("@lune/stdio")
local task = require("@lune/task")
local Sim = require("../sim/Sim")

local SEEDS = { 1, 2, 3, 4, 5, 6, 7, 8, 9 }
local STARTS = { { name = "Morgen", time = 0 }, { name = "Abend", time = 400 }, { name = "Nacht", time = 560 } }

-- Median, min and max of the values (nil when there are none).
local function stats(values: { number }): (number?, number?, number?)
	if #values == 0 then
		return nil, nil, nil
	end
	local sorted = table.clone(values)
	table.sort(sorted)
	local middle = math.floor((#sorted + 1) / 2)
	local median = sorted[middle]
	if #sorted % 2 == 0 then
		median = (sorted[middle] + sorted[middle + 1]) / 2
	end
	return median, sorted[1], sorted[#sorted]
end

local function text(values: { number }, unit: string, digits: number?): string
	local median, low, high = stats(values)
	if median == nil or low == nil or high == nil then
		return "not reached"
	end
	local shape = "median %."
		.. (digits or 1)
		.. "f%s (min %."
		.. (digits or 1)
		.. "f, max %."
		.. (digits or 1)
		.. "f, n=%d)"
	return string.format(shape, median, unit, low, high, #values)
end

-- Ranges of docs/balance/tolerances.md, keyed like tests/test_balance_report.py: Z id -> (low, high) per row, in table order.
local RANGES: { [string]: { { number } } } = {}
local okRead, tolerances = pcall(fs.readFile, "docs/balance/tolerances.md")
if not okRead then
	error("balance: cannot read docs/balance/tolerances.md: " .. tostring(tolerances))
end
for line in string.gmatch(tolerances :: string, "[^\r\n]+") do
	local id, low, high = string.match(line, "^| (Z%d+) | [^|]* | [^|]* | (%-?%d+%.?%d*) to (%-?%d+%.?%d*) | [^|]* |$")
	if id ~= nil then
		RANGES[id] = RANGES[id] or {}
		table.insert(RANGES[id], { tonumber(low) :: number, tonumber(high) :: number })
	end
end

-- The n-th range of a Z row; stops the script when tolerances.md has no such row.
local function range(id: string, n: number?): (number, number)
	local found = RANGES[id] and RANGES[id][n or 1]
	if found == nil then
		error(string.format("balance: docs/balance/tolerances.md has no range %d for %s", n or 1, id))
	end
	return found[1], found[2]
end

local function inside(value: number?, low: number, high: number): boolean
	return value ~= nil and value >= low and value <= high
end

-- The measure of every run where it exists.
local function collect(runs: { any }, measure: (any) -> number?): { number }
	local values = {}
	for _, run in runs do
		local value = measure(run)
		if value ~= nil then
			table.insert(values, value)
		end
	end
	return values
end

-- Minutes until `level` was reached in a run, or nil.
local function minutes(run: any, level: number): number?
	local seconds = run.stageAt[level]
	if seconds == nil then
		return nil
	end
	return seconds / 60
end

-- Minutes from stage level - 1 to stage `level`, or nil.
local function gap(run: any, level: number): number?
	local before, after = run.stageAt[level - 1], run.stageAt[level]
	if before == nil or after == nil then
		return nil
	end
	return (after - before) / 60
end

-- Percent more run revenue over one day with the storage of `stage` than without, summed over the seeds.
local function uplift(state: any, stage: number): number?
	local without, with = 0, 0
	for _, seed in SEEDS do
		without += Sim.dayRevenue(Sim.withStorage(state, 0), seed)
		with += Sim.dayRevenue(Sim.withStorage(state, stage), seed)
	end
	if without == 0 then
		return nil
	end
	return (with / without - 1) * 100
end

-- Percent more run revenue over one day with the Mega Battery than without, at storage stage 4 (Sim.MEGA_BATTERY).
local function megaGain(state: any, buy: any): number?
	local plain, mega = 0, 0
	for _, seed in SEEDS do
		plain += Sim.dayRevenue(Sim.withStorage(state, 4), seed)
		mega += Sim.dayRevenue(Sim.withStorage(state, 4), seed, buy)
	end
	if plain == 0 then
		return nil
	end
	return (mega / plain - 1) * 100
end

-- The campaign is 7 bots x 3 start times x 9 seeds of Sim.run, about 14 minutes on one core. Each (bot, start time)
-- block runs in a worker process of its own, as many at once as the machine has cores. A worker is this script started
-- with the environment variable BALANCE_WORKER=<bot>/<start index>: it prints its 9 records as JSON and exits. A
-- process that has the variable never starts a worker, so workers cannot multiply. `pack` keeps number keys and
-- special floats, which plain JSON would lose. Every record takes this path, also when a block is computed in this
-- process (no worker could be started), so the report does not depend on how the work was split.
local function packValue(value: any): any
	local kind = type(value)
	if kind == "table" then
		local entries = {}
		for key, item in value do
			local keyKind = type(key)
			assert(
				keyKind == "number" or keyKind == "string" or keyKind == "boolean",
				"balance: cannot pack a " .. keyKind .. " key"
			)
			table.insert(entries, { k = packValue(key), v = packValue(item) })
		end
		return { t = entries }
	elseif kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return { f = tostring(value) }
		end
		return { n = string.format("%.17g", value) }
	elseif kind == "string" or kind == "boolean" then
		return { s = value }
	end
	error("balance: cannot pack a " .. kind)
end

local function unpackValue(packed: any): any
	if packed.t ~= nil then
		local result = {}
		for _, entry in packed.t do
			result[unpackValue(entry.k)] = unpackValue(entry.v)
		end
		return result
	elseif packed.n ~= nil then
		return tonumber(packed.n)
	elseif packed.f ~= nil then
		return if packed.f == "inf" then math.huge elseif packed.f == "-inf" then -math.huge else 0 / 0
	end
	return packed.s
end

local BOT_NAMES = { "optimal", "occasional", "child", "premium", "turbo", "skips", "permanent" }

-- The 9 records of one bot and one start time, in seed order.
local function block(name: string, startIndex: number): { any }
	local records = {}
	for _, seed in SEEDS do
		table.insert(records, Sim.run(Sim.BOTS[name], seed, STARTS[startIndex].time))
	end
	return records
end

local workerJob = process.env.BALANCE_WORKER
if workerJob ~= nil then
	local name, index = string.match(workerJob, "^(%a+)/(%d+)$")
	local startIndex = tonumber(index)
	if name == nil or Sim.BOTS[name] == nil or startIndex == nil or STARTS[startIndex] == nil then
		error("balance: bad BALANCE_WORKER value")
	end
	stdio.write(serde.encode("json", packValue(block(name, startIndex))))
	process.exit(0)
end

local function cores(): number
	local ok, result = pcall(process.exec, "nproc", {})
	local count = if ok and result.ok then tonumber((string.gsub(result.stdout, "%s", ""))) else nil
	return if count ~= nil and count >= 1 then math.min(count, 8) else 1
end

local blocks: { [string]: { any } } = {}
local queue: { { name: string, startIndex: number } } = {}
for _, name in BOT_NAMES do
	for startIndex in STARTS do
		table.insert(queue, { name = name, startIndex = startIndex })
	end
end
local nextJob, finished = 1, 0
local function work()
	while nextJob <= #queue do
		local job = queue[nextJob]
		nextJob += 1
		local id = job.name .. "/" .. job.startIndex
		local ok, result = pcall(process.exec, "lune", { "run", "scripts/balance" }, { env = { BALANCE_WORKER = id } })
		local encoded: string
		if ok and result.ok then
			encoded = result.stdout
		else -- no worker: compute the block here, through the same pack and JSON path
			encoded = serde.encode("json", packValue(block(job.name, job.startIndex)))
		end
		blocks[id] = unpackValue(serde.decode("json", encoded))
	end
	finished += 1
end
local workers = cores()
for _ = 1, workers do
	task.spawn(work)
end
while finished < workers do
	task.wait(0.05)
end

local runs: { [string]: { any } } = {}
for _, name in BOT_NAMES do
	runs[name] = {}
	for startIndex, start in STARTS do
		for _, record in blocks[name .. "/" .. startIndex] do
			record.start = start.name
			table.insert(runs[name], record)
		end
	end
end
local optimal, occasional, child = runs.optimal, runs.occasional, runs.child
local BUYERS = {
	{ name = "Premium Tariff", key = "premium" },
	{ name = "Premium plus permanent Turbo", key = "turbo" },
	{ name = "three Time Skips", key = "skips" },
	{ name = "3 permanent plants of every type", key = "permanent" },
}

type Row = { id: string, measure: string, target: string, value: string, ok: boolean }
local rows: { Row } = {}

local first = collect(optimal, function(run)
	return minutes(run, 1)
end)
local firstMedian = stats(first)
rows[#rows + 1] = {
	id = "Z1",
	measure = "First expansion, optimal bot",
	target = "median 22-27 min, all runs 18-34 min",
	value = text(first, " min"),
	ok = inside(firstMedian, range("Z1")),
}

local second = collect(occasional, function(run)
	return minutes(run, 1)
end)
local secondMedian = stats(second)
rows[#rows + 1] = {
	id = "Z2",
	measure = "First expansion, occasional bot",
	target = "median 26-32 min",
	value = text(second, " min"),
	ok = inside(secondMedian, range("Z2")),
}

-- Z3 has one range per stage, stage 2 to 6, in table order.
local stageGaps = {}
local z3Ok = true
for level = 2, 6 do
	local values = collect(optimal, function(run)
		return gap(run, level)
	end)
	local median = stats(values)
	stageGaps[#stageGaps + 1] = string.format("stage %d: %s", level, text(values, " min"))
	z3Ok = z3Ok and inside(median, range("Z3", level - 1))
end
rows[#rows + 1] = {
	id = "Z3",
	measure = "Run time per stage 2 to 6, optimal bot",
	target = "each median 12-25 min",
	value = table.concat(stageGaps, "; "),
	ok = z3Ok,
}

local seven = collect(optimal, function(run)
	return gap(run, 7)
end)
local eight = collect(optimal, function(run)
	return gap(run, 8)
end)
local sevenMedian = stats(seven)
local eightMedian = stats(eight)
rows[#rows + 1] = {
	id = "Z4",
	measure = "Run time of stages 7 and 8, optimal bot",
	target = "median at most 60 and 150 min",
	value = "stage 7: " .. text(seven, " min") .. "; stage 8: " .. text(eight, " min"),
	ok = inside(sevenMedian, range("Z4", 1)) and inside(eightMedian, range("Z4", 2)),
}

local six = collect(optimal, function(run)
	return minutes(run, 6)
end)
local sixOccasional = collect(occasional, function(run)
	return minutes(run, 6)
end)
rows[#rows + 1] = {
	id = "Z5",
	measure = "Play time until stage 6",
	target = "100-130 min",
	value = "optimal: " .. text(six, " min") .. "; occasional: " .. text(sixOccasional, " min"),
	ok = inside(stats(six), range("Z5")),
}

local storage1 = collect(optimal, function(run)
	if run.snapshots[1] == nil then
		return nil
	end
	return uplift(run.snapshots[1], 1)
end)
local storage4 = collect(optimal, function(run)
	if run.snapshots[4] == nil then
		return nil
	end
	return uplift(run.snapshots[4], 4)
end)
rows[#rows + 1] = {
	id = "Z6",
	measure = "Extra revenue from storage with rules, mixed park",
	target = "stage 1: +8-12 %, stage 4: +40-50 %",
	value = "stage 1: " .. text(storage1, " %") .. "; stage 4: " .. text(storage4, " %"),
	ok = inside(stats(storage1), range("Z6", 1)) and inside(stats(storage4), range("Z6", 2)),
}

local solar = collect(optimal, function(run)
	if run.snapshots[4] == nil then
		return nil
	end
	return uplift(Sim.onlyPark(run.snapshots[4], { true, false, true, false, true, false }), 4)
end)
local windWater = collect(optimal, function(run)
	if run.snapshots[4] == nil then
		return nil
	end
	return uplift(Sim.onlyPark(run.snapshots[4], { false, true, false, true, false, true }), 4)
end)
rows[#rows + 1] = {
	id = "Z7",
	measure = "Extra revenue from storage by park type, stage 4",
	target = "solar only +60-70 %, wind and water +15-25 %",
	value = "solar: " .. text(solar, " %") .. "; wind and water: " .. text(windWater, " %"),
	ok = inside(stats(solar), range("Z7", 1)) and inside(stats(windWater), range("Z7", 2)),
}

-- Median first expansion of the optimal bot for one start time.
local function firstOf(start: string): number?
	local median = stats(collect(optimal, function(run)
		if run.start == start then
			return minutes(run, 1)
		end
		return nil
	end))
	return median
end
local nightMedian = firstOf("Nacht")
local morningMedian = firstOf("Morgen")
local ratio: number? = nil
if nightMedian ~= nil and morningMedian ~= nil and morningMedian > 0 then
	ratio = (nightMedian / morningMedian - 1) * 100
end
local ratioText = "not measured"
if ratio ~= nil then
	ratioText = string.format("%+.1f %%", ratio)
end
rows[#rows + 1] = {
	id = "Z8",
	measure = "Night start: first expansion against morning start",
	target = "at most +25 %",
	value = ratioText,
	ok = inside(ratio, range("Z8")),
}

local pauses = collect(optimal, function(run)
	return run.pauseLongest
end)
local longestPause = stats(pauses)
rows[#rows + 1] = {
	id = "Z9",
	measure = "Longest pause without an affordable purchase, first 10 min",
	target = "at most 45 s",
	value = text(pauses, " s"),
	ok = inside(longestPause, range("Z9")),
}

local days: { [string]: { number } } = {}
for _, name in { "optimal", "occasional" } do
	days[name] = {}
	for _, seed in SEEDS do
		table.insert(days[name], Sim.day(Sim.BOTS[name], seed))
	end
end
rows[#rows + 1] = {
	id = "Z10",
	measure = "Stage after the first day (sessions and offline)",
	target = "stage 4-5",
	value = "optimal: " .. text(days.optimal, "") .. "; occasional: " .. text(days.occasional, ""),
	ok = inside(stats(days.optimal), range("Z10", 1)) and inside(stats(days.occasional), range("Z10", 2)),
}

-- The largest product of income and generation factor in any buyer run, and with every booster at once.
local factor = Sim.FULL_STACK.income * Sim.FULL_STACK.boost
for _, buyer in BUYERS do
	local buy = Sim.BOTS[buyer.key].buy
	factor = math.max(factor, buy.income * buy.boost)
end
rows[#rows + 1] = {
	id = "Z11",
	measure = "Sum of bought multipliers",
	target = "at most x3",
	value = string.format("x%.1f (largest over the buyer runs and Premium + Turbo + Sunshine Hour together)", factor),
	ok = factor <= 3 + 1e-9,
}

local childFirst = collect(child, function(run)
	return minutes(run, 1)
end)
local childSix = collect(child, function(run)
	return minutes(run, 6)
end)

local hours = math.floor(Sim.LIMIT / 3600)
local runsLine = "Runs: " .. #STARTS .. " start times x " .. #SEEDS .. " seeds per bot"
runsLine = runsLine .. ", play cap " .. hours .. " h per run, one step = 1 s."
local lines: { string } = {
	"# Balance report M1-4 (part 2)",
	"",
	"Generated by `lune run scripts/balance` from sim/Sim.luau. Do not edit by hand.",
	"",
	runsLine,
	"Values are measured, not tuned. The status compares each value with the range in docs/balance/tolerances.md; the Target column is Bauplan section 2.",
	"Tolerances are enforced by tests/test_balance_report.py in make check. Changing a tolerance or the game needs Daniel's decision.",
	"",
	"| Nr. | Measure | Target (Bauplan section 2) | Measured | Status |",
	"| --- | --- | --- | --- | --- |",
}
local outside = 0
for _, item in rows do
	local status = "in target"
	if not item.ok then
		status = "OUT"
		outside += 1
	end
	local cells = { item.id, item.measure, item.target, item.value, status }
	lines[#lines + 1] = "| " .. table.concat(cells, " | ") .. " |"
end
lines[#lines + 1] = ""
lines[#lines + 1] = string.format("Out of target: %d of %d rows.", outside, #rows)
lines[#lines + 1] = ""
lines[#lines + 1] = "## Other values"
lines[#lines + 1] = ""
lines[#lines + 1] = "- Child bot (no target): first expansion "
	.. text(childFirst, " min")
	.. "; stage 6 "
	.. text(childSix, " min")
	.. "."
for _, buyer in BUYERS do
	local bought = runs[buyer.key]
	local firstBought = collect(bought, function(run)
		return minutes(run, 1)
	end)
	local sixBought = collect(bought, function(run)
		return minutes(run, 6)
	end)
	-- Income factor: coins earned in the first hour of play against the optimal bot without purchases (same seed and start).
	local factors = {}
	for index, run in bought do
		local plain = optimal[index].earnedHour
		if run.earnedHour ~= nil and plain ~= nil and plain > 0 then
			table.insert(factors, run.earnedHour / plain)
		end
	end
	lines[#lines + 1] = "- "
		.. buyer.name
		.. " (no target): first expansion "
		.. text(firstBought, " min")
		.. "; stage 6 "
		.. text(sixBought, " min")
		.. "; income factor "
		.. text(factors, "x", 2)
		.. "."
end
-- Mega Battery: the storage capacity factor of the catalogue; the extra income at stage 4 must stay at or below 15 %.
local megaGains = collect(optimal, function(run)
	if run.snapshots[4] == nil then
		return nil
	end
	return megaGain(run.snapshots[4], Sim.MEGA_BATTERY)
end)
local megaMedian = stats(megaGains)
lines[#lines + 1] = "- Mega Battery (limit +15 %, counts toward x3): capacity x"
	.. string.format("%.2f", Sim.MEGA_BATTERY.storageFactor)
	.. ", extra revenue at storage stage 4 "
	.. text(megaGains, " %")
	.. if megaMedian ~= nil and megaMedian <= 15 then "; within the limit." else "; OVER THE LIMIT."
lines[#lines + 1] = ""
lines[#lines + 1] = "## Assumptions of the bots"
lines[#lines + 1] = ""
lines[#lines + 1] =
	"- Step 1 s. Server time = start + elapsed; phase and weather from Core/Env with the seed (9 seeds)."
lines[#lines + 1] =
	"- Optimal: 8 cranks per second. Every second it buys the offer with the shortest payback (cost over coins per second gained, one tick plus crank income). It waits when that offer is not affordable. Prestige as soon as possible."
lines[#lines + 1] =
	"- Occasional: 8 cranks per second for the first 60 s. It buys one offer every 20 s, with the same payback rule."
lines[#lines + 1] =
	"- Child: 8 cranks per second, as the optimal bot. It buys the cheapest affordable offer every second, storage nodes included, and sets no rules."
lines[#lines + 1] =
	"- Land (all bots): a plant needs a prepared site. For each revealed field the bot buys the tool as soon as it is affordable and prepares a row of 4 sites; that costs 3 s of walking plus the hold time per site, without cranks or purchases. The container comes with U17 (child: as an offer), the pliers and the wiring after U21."
lines[#lines + 1] =
	"- Z7 barely varies between runs: solar plants share one phase shape, and wind and Grundlast have no phase factor, so the storage gain depends mostly on the park type."
lines[#lines + 1] =
	"- Storage plan (optimal and occasional): the rules (charge 0.7, sell 1.2) once U21 is owned, then U17, U21, U18, U19, U20, U22, each as soon as it is affordable. The plan is not ranked by payback: the bot does not value the storage gain (known limitation)."
lines[#lines + 1] =
	"- Permanent nodes P1 to P8 in order, as soon as the sparks suffice. Auto-Ausbau and the third rule slot (P8) are not used."
lines[#lines + 1] =
	"- Z6 and Z7: the state before expansion 1 and 4 of each optimal run. One day (720 s from Morgen) averaged over 9 seeds. Stage 1 = U17 with rules, stage 4 = U17 to U20 with rules (no U22)."
lines[#lines + 1] =
	"- Buyers (optimal bot plus purchases from the start): Premium Tariff (income x1.5), Premium plus a permanent Turbo Feed-in (x3, the cap), three Time Skips (20 min of average yield each, paid after 10, 20 and 30 min of play), and permanent plants of every type up to the limit of 3 (every run after an expansion starts with them, on top of the Starter Kit, as far as the ground carries them; no coins are spent on them). Income factor = coins earned in the first hour of play against the optimal bot without purchases, same seed and start; it compounds through the stage resets, so it is far above the income multiplier."
lines[#lines + 1] =
	"- Z11: the largest income x generation factor over the buyer runs, and with Premium, Turbo and Sunshine Hour all on (Core/Shop.envValues caps the product at multiplierCap)."
lines[#lines + 1] =
	"- Mega Battery: one day (720 s from Morgen) at storage stage 4 with rules, with and without the capacity factor, averaged over 9 seeds, from the state before expansion 4 of each optimal run."
lines[#lines + 1] = "- Z8: median first expansion of the optimal bot, Nacht start against Morgen start."
lines[#lines + 1] = "- Z9: longest streak of seconds in the first 10 min with no offer affordable, per run."
lines[#lines + 1] =
	"- Z10: first day per Bauplan section 1: sessions of 35, 25 and 25 min, offline 4 h and 14 h, from Morgen."
lines[#lines + 1] = ""

fs.writeDir("docs/balance")
fs.writeFile("docs/balance/report.md", table.concat(lines, "\n"))
print(table.concat(lines, "\n"))
