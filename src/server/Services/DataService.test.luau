--!strict
-- DataService on ProfileStore.Mock (Bauplan, "Speichern"). Studio only: TestRunner runs it, Lune does not (it needs server
-- services). Players are plain tables: DataService reads only UserId, Name, LocaleId and Parent, and calls Kick. Covers load, sync, release, a second
-- load with the same run, a profile of a newer version (nil), a run with only the sell rule set, the user ID of the
-- profile, the kick of a session that ends from outside (not on a release by the game), and the saved language.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Data = require(Shared:WaitForChild("Core"):WaitForChild("Data") :: ModuleScript) :: any
local ProfileStore = require(script.Parent.Parent.Vendor.ProfileStore) :: any
local DataService = require(script.Parent.DataService) :: any

local STORE_NAME = "PowerGrid_Profiles" -- the store of DataService; its Mock shares the data by name

local function same(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, item in a do
		if not same(item, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

-- Parent is not nil, so the load is not cancelled.
local function fakePlayer(userId: number): any
	return { UserId = userId, Name = `test{userId}`, Parent = true }
end

return function(t)
	DataService.useMock()
	-- Load, sync, release; a second load gives the run that was synced.
	local player = fakePlayer(9001)
	local run = Data.toState(Data.template())
	run.coins = 42
	run.plants = { 5, 2, 0, 1, 0, 0 }
	run.rules = { charge = { th = 0.7, on = true }, sell = { th = 1.5, on = false } }
	t.truthy(DataService.load(player) ~= nil, "a new profile loads")
	t.truthy(table.find(DataService.profileOf(player).UserIds, 9001) ~= nil, "the profile holds the user ID")
	DataService.sync(player, run)
	DataService.release(player, nil)
	DataService.flush(10)
	local again, away = DataService.load(player)
	t.truthy(again ~= nil, "the profile loads a second time")
	t.truthy(same(again, run), "the second load gives the synced run exactly")
	t.truthy(away >= 0, "the time away is never negative")
	DataService.release(player, nil)
	DataService.flush(10)

	-- A profile of a newer version cannot be loaded: nil, no time away, and no session is left behind.
	local newerId = 9002
	local writer = ProfileStore.New(STORE_NAME, Data.template()).Mock
	local newer = writer:StartSessionAsync(`player-{newerId}`, {})
	t.truthy(newer ~= nil, "the newer-version profile starts")
	newer.Data.v = Data.VERSION + 1
	local saved = false
	local connection = newer.OnAfterSave:Connect(function()
		saved = true
	end)
	newer:EndSession()
	for _ = 1, 200 do
		if saved then
			break
		end
		task.wait()
	end
	connection:Disconnect()
	t.truthy(saved, "the newer-version profile is saved")
	local rejected, rejectedAway = DataService.load(fakePlayer(newerId))
	t.equal(rejected, nil, "a profile of a newer version does not load")
	t.equal(rejectedAway, 0, "and gives no time away")

	-- Only the sell rule set: the save works and the sell rule comes back, the charge rule stays unset.
	local sellPlayer = fakePlayer(9003)
	local sellRun = Data.toState(Data.template())
	sellRun.rules = { sell = { th = 1, on = true } }
	t.truthy(DataService.load(sellPlayer) ~= nil, "a profile loads for the sell rule test")
	DataService.release(sellPlayer, sellRun)
	DataService.flush(10)
	local sellBack = DataService.load(sellPlayer)
	t.truthy(sellBack ~= nil, "the sell rule profile loads again")
	t.equal(sellBack.rules.sell.on, true, "the sell rule is kept")
	t.equal(sellBack.rules.charge, nil, "the charge rule stays unset")
	DataService.release(sellPlayer, nil)
	DataService.flush(10)

	-- A session that ends while the profile is held (not through release) drops it and kicks the player.
	local lostPlayer = fakePlayer(9004)
	lostPlayer.LocaleId = "de-de"
	local kicked: any = nil
	lostPlayer.Kick = function(_, message: string)
		kicked = message
	end
	t.truthy(DataService.load(lostPlayer) ~= nil, "a profile loads for the outside end test")
	DataService.profileOf(lostPlayer):EndSession()
	for _ = 1, 200 do
		if kicked ~= nil then
			break
		end
		task.wait()
	end
	local German = "Dein Spielstand ist auf einen anderen Server gewechselt. Bitte tritt erneut bei."
	t.equal(kicked, German, "the player is kicked in German")
	t.equal(DataService.profileOf(lostPlayer), nil, "the lost profile is dropped")
	t.equal(DataService.setLanguage(lostPlayer, "en"), false, "a dropped profile saves no language")

	-- A release by the game kicks nobody.
	local leftPlayer = fakePlayer(9005)
	local leftKicked = false
	leftPlayer.Kick = function()
		leftKicked = true
	end
	t.truthy(DataService.load(leftPlayer) ~= nil, "a profile loads for the release test")
	DataService.release(leftPlayer, nil)
	DataService.flush(10)
	t.equal(leftKicked, false, "a release by the game kicks nobody")

	-- The language: the account language until a known one is saved, and the saved choice after the next load.
	local reader = fakePlayer(9006)
	reader.LocaleId = "de-de"
	t.equal(DataService.language(reader), "de", "without a profile the account language counts")
	t.equal(DataService.setLanguage(reader, "en"), false, "without a profile no language is saved")
	t.truthy(DataService.load(reader) ~= nil, "a profile loads for the language test")
	t.equal(DataService.setLanguage(reader, "xx"), false, "an unknown language is not saved")
	t.equal(DataService.language(reader), "de", "a new profile keeps the account language")
	t.equal(DataService.setLanguage(reader, "en"), true, "a known language is saved")
	DataService.release(reader, nil)
	DataService.flush(10)
	t.truthy(DataService.load(reader) ~= nil, "the language profile loads again")
	t.equal(DataService.language(reader), "en", "the saved choice beats the account language")
	DataService.profileOf(reader).Data.settings.lang = nil -- settings written by an older version
	t.equal(DataService.language(reader), "de", "settings without the field are no choice")
	DataService.release(reader, nil)
	DataService.flush(10)
end
