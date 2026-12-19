--!strict
-- PurchaseService on the server (Bauplan.md, sections 4 and 5), on ProfileStore.Mock. Studio only: TestRunner runs it,
-- Lune does not (it needs server services). The Sunshine Hour, the Turbo Feed-in and the Time Skip get test Roblox IDs
-- for the run only, and they are put back at the end. Players are plain tables: the services read only UserId, Name and
-- Parent; the test names the players of the server itself (setPlayerList).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Catalogue = require(Shared:WaitForChild("Config"):WaitForChild("Shop") :: ModuleScript) :: any
local DataService = require(script.Parent.DataService) :: any
local PurchaseService = require(script.Parent.PurchaseService) :: any
local PolicyService = require(script.Parent.PolicyService) :: any
local BoostService = require(script.Parent.BoostService) :: any

local PRODUCT_ID = 880001 -- stands in for the Sunshine Hour's Roblox ID, during this test only
local TURBO_PRODUCT_ID = 880003 -- the same for the Turbo Feed-in
local SKIP_PRODUCT_ID = 880004 -- the same for the Time Skip (its yield is the hook a test sees a receipt through)
local Granted = Enum.ProductPurchaseDecision.PurchaseGranted
local NotYet = Enum.ProductPurchaseDecision.NotProcessedYet

return function(t)
	BoostService.reset()
	local sunshine: any
	for _, offer in Catalogue.offers do
		if offer.id == "sunshine" then
			sunshine = offer
		end
	end
	local placeholder = sunshine.robloxId
	sunshine.robloxId = PRODUCT_ID

	-- A fresh player (random ID, so the Mock store holds nothing for them yet).
	local userId = math.random(100000, 999999)
	local player: any = { UserId = userId, Name = `test{userId}`, Parent = true }
	local receipt = { PlayerId = userId, PurchaseId = `pt-{userId}-1`, ProductId = PRODUCT_ID }

	-- No loaded profile: nothing is credited, Roblox asks again on the next join.
	t.equal(PurchaseService.receive(player, receipt), NotYet, "without a loaded profile the receipt waits")
	t.equal(DataService.profileOf(player), nil, "and no profile is held")

	-- Loaded: the receipt is granted once and credited once, the same receipt again changes nothing.
	t.truthy(DataService.load(player) ~= nil, "the profile loads")
	t.equal(PurchaseService.receive(player, receipt), Granted, "the receipt is granted")
	local data = DataService.profileOf(player).Data
	t.equal(#data.boosters, 1, "one Sunshine Hour in the queue")
	t.equal(data.boosters[1].kind, "sunshine", "the queue holds the Sunshine Hour")
	t.equal(data.boosters[1].left, sunshine.seconds, "for its full length")
	t.equal(data.purchases[1], receipt.PurchaseId, "the receipt ID is kept with the credit")
	t.equal(PurchaseService.receive(player, receipt), Granted, "the same receipt again is granted")
	t.equal(#DataService.profileOf(player).Data.boosters, 1, "but credited only once")

	-- An unknown product is refused, nothing is credited.
	local unknown = { PlayerId = userId, PurchaseId = `pt-{userId}-2`, ProductId = 1 }
	t.equal(PurchaseService.receive(player, unknown), NotYet, "an unknown product is refused")
	t.equal(#DataService.profileOf(player).Data.boosters, 1, "and nothing is credited")

	-- The credit is saved: after a release and a load, the queue and the receipt are still there.
	DataService.release(player, nil)
	DataService.flush(10)
	t.truthy(DataService.load(player) ~= nil, "the profile loads again")
	local saved = DataService.profileOf(player).Data
	t.equal(#saved.boosters, 1, "the Sunshine Hour survives the save")
	t.equal(saved.purchases[1], receipt.PurchaseId, "and so does the receipt ID")
	t.equal(PurchaseService.receive(player, receipt), Granted, "after the rejoin the old receipt is still a duplicate")
	t.equal(#DataService.profileOf(player).Data.boosters, 1, "and is not credited again")
	DataService.release(player, nil)
	DataService.flush(10)

	-- Two receipts at once (Sunshine Hour and another bought together): each waits for its own save, both are granted,
	-- both are credited and both IDs survive a save and a reload. Neither credit may undo the other.
	t.truthy(DataService.load(player) ~= nil, "the profile loads for the overlapping receipts")
	local first = { PlayerId = userId, PurchaseId = `pt-{userId}-3`, ProductId = PRODUCT_ID }
	local second = { PlayerId = userId, PurchaseId = `pt-{userId}-4`, ProductId = PRODUCT_ID }
	local results: { first: any?, second: any? } = {}
	task.spawn(function()
		results.first = PurchaseService.receive(player, first)
	end)
	task.spawn(function()
		results.second = PurchaseService.receive(player, second)
	end)
	local deadline = os.clock() + 40
	while (results.first == nil or results.second == nil) and os.clock() < deadline do
		task.wait()
	end
	t.equal(results.first, Granted, "the first overlapping receipt is granted")
	t.equal(results.second, Granted, "the second overlapping receipt is granted")
	local both = DataService.profileOf(player).Data
	t.equal(#both.boosters, 3, "both overlapping receipts are credited (one before, two now)")
	t.truthy(table.find(both.purchases, first.PurchaseId) ~= nil, "the first receipt ID is kept")
	t.truthy(table.find(both.purchases, second.PurchaseId) ~= nil, "the second receipt ID is kept")
	DataService.release(player, nil)
	DataService.flush(10)
	t.truthy(DataService.load(player) ~= nil, "the profile loads after the overlapping receipts")
	local reloaded = DataService.profileOf(player).Data
	t.equal(#reloaded.boosters, 3, "the saved queue holds all three Sunshine Hours")
	t.truthy(table.find(reloaded.purchases, second.PurchaseId) ~= nil, "and the second receipt ID is saved")
	DataService.release(player, nil)
	DataService.flush(10)

	-- Passes (issue #243): ownership is what Roblox confirms now. confirmPass is stubbed for this run only.
	local meter: any
	for _, offer in Catalogue.offers do
		if offer.id == "long_meter" then
			meter = offer
		end
	end
	local meterPlaceholder, realConfirm = meter.robloxId, PurchaseService.confirmPass
	meter.robloxId = 880002
	t.truthy(DataService.load(player) ~= nil, "the profile loads for the pass checks")
	local profile = DataService.profileOf(player)
	profile.Data = table.clone(profile.Data)
	profile.Data.passes = { long_meter = true, premium = true }
	PurchaseService.confirmPass = function(): boolean
		return false
	end
	PurchaseService.join(player)
	t.equal(next(DataService.profileOf(player).Data.passes), nil, "join clears the saved pass flags")
	-- Boosters (issue #471): join starts the three saved Sunshine Hours, a receipt after it starts its own.
	t.equal(BoostService.sunshineStatus().queued, 2 * sunshine.seconds, "join starts the saved Sunshine Hours again")
	local fifth = { PlayerId = userId, PurchaseId = `pt-{userId}-5`, ProductId = PRODUCT_ID }
	t.equal(PurchaseService.receive(player, fifth), Granted, "a receipt after the join is granted")
	t.equal(BoostService.sunshineStatus().queued, 3 * sunshine.seconds, "and its Sunshine Hour joins the queue")
	PurchaseService.checkPasses(player)
	t.equal(DataService.profileOf(player).Data.passes.long_meter, nil, "a failed or trial check grants nothing")
	PurchaseService.confirmPass = function(): boolean
		return true
	end
	PurchaseService.checkPasses(player)
	t.equal(DataService.profileOf(player).Data.passes.long_meter, true, "a confirmed pass is granted")
	PurchaseService.confirmPass = function(): boolean
		return false
	end
	local cleared = table.clone(DataService.profileOf(player).Data)
	cleared.passes = {}
	DataService.profileOf(player).Data = cleared
	PurchaseService.passFinished(player, 880002, true)
	PurchaseService.passFinished(player, 880002, false)
	t.equal(DataService.profileOf(player).Data.passes.long_meter, nil, "an unconfirmed purchase event grants nothing")
	-- A failed ownership call is no answer (issue #484): it is asked again, and a late true grants the pass.
	local asked, realPause = 0, PurchaseService.pause
	PurchaseService.pause = function() end
	PurchaseService.confirmPass = function(_player: any, offer: any): boolean?
		if offer ~= meter then
			return false
		end
		asked += 1
		return if asked == 1 then nil else true
	end
	PurchaseService.checkPasses(player)
	t.equal(asked, 2, "a failed ownership call is asked again")
	t.equal(DataService.profileOf(player).Data.passes.long_meter, true, "a late true grants the pass")
	PurchaseService.pause = realPause
	PurchaseService.confirmPass = realConfirm
	meter.robloxId = meterPlaceholder
	DataService.release(player, nil)
	DataService.flush(10)

	-- Policy: a player the Roblox policy call cannot answer for (this fake player) gets no paid items: the shop is hidden.
	t.equal(PolicyService.paidItemsAllowed(player), false, "a failed policy call hides the shop")
	t.equal(PurchaseService.shopVisible(player), false, "the shop is hidden for that player")

	-- Boosters on the sync, on leave and during a receipt (issue #471). Three fresh players; the server lists the ones of
	-- this block. The Time Skip's payout hook runs inside its receipt, under the lock and before the save.
	local turboOffer: any, skipOffer: any
	for _, offer in Catalogue.offers do
		if offer.id == "turbo" then
			turboOffer = offer
		elseif offer.id == "timeskip" then
			skipOffer = offer
		end
	end
	local turboPlaceholder, skipPlaceholder = turboOffer.robloxId, skipOffer.robloxId
	turboOffer.robloxId = TURBO_PRODUCT_ID
	skipOffer.robloxId = SKIP_PRODUCT_ID
	local inFlight: (() -> ())? = nil
	PurchaseService.setPayout(function(_player: any, seconds: number): number
		return seconds
	end, function(_player: any, _coins: number)
		if inFlight ~= nil then
			inFlight()
		end
	end)
	local present: { any } = {}
	PurchaseService.setPlayerList(function(): { any }
		return present
	end)
	local leaver: any = { UserId = userId + 1, Name = `leave{userId}`, Parent = true }
	local stayer: any = { UserId = userId + 2, Name = `stay{userId}`, Parent = true }
	local solo: any = { UserId = userId + 3, Name = `solo{userId}`, Parent = true }
	local function receiptOf(buyer: any, product: number, tag: string): any
		return { PlayerId = buyer.UserId, PurchaseId = `pt-{buyer.UserId}-{tag}`, ProductId = product }
	end
	-- join asks Roblox for the passes; a failed or trial check grants nothing, so the check is stubbed for these joins.
	local confirm = PurchaseService.confirmPass
	PurchaseService.confirmPass = function(): boolean
		return false
	end
	present = { leaver, stayer }
	for _, buyer in { leaver, stayer } do
		t.truthy(DataService.load(buyer) ~= nil, "the profile loads for the booster checks")
		PurchaseService.join(buyer)
	end

	-- Turbo Feed-in: the second one queues behind the running one, so the timer holds both blocks.
	t.equal(
		PurchaseService.receive(leaver, receiptOf(leaver, PRODUCT_ID, "s")),
		Granted,
		"the Sunshine Hour is granted"
	)
	t.equal(PurchaseService.receive(leaver, receiptOf(leaver, TURBO_PRODUCT_ID, "t1")), Granted, "the Turbo is granted")
	t.equal(
		PurchaseService.receive(leaver, receiptOf(leaver, TURBO_PRODUCT_ID, "t2")),
		Granted,
		"a second Turbo is granted"
	)
	local turboLeft = BoostService.turboRemaining(leaver)
	t.truthy(
		turboLeft > 2 * turboOffer.seconds - 5 and turboLeft <= 2 * turboOffer.seconds,
		"the second Turbo queues behind the first"
	)

	-- The sync writes what the timers hold: the Sunshine Hour (still owned) and the Turbo, one entry each.
	PurchaseService.syncBoosters()
	local synced = DataService.profileOf(leaver).Data.boosters
	t.equal(#synced, 2, "the sync leaves one entry per booster the leaver owns")
	t.equal(synced[1].kind, "sunshine", "the Sunshine Hour comes first")
	t.equal(synced[2].kind, "turbo", "then the Turbo Feed-in")

	-- An entry the timers do not hold yet (stayer's saved Turbo, not started) survives the sync while a receipt of its
	-- player is in flight; the same sync without a receipt would drop it.
	local planted = table.clone(DataService.profileOf(stayer).Data)
	planted.boosters = { { kind = "turbo", left = turboOffer.seconds } }
	DataService.profileOf(stayer).Data = planted
	local seen: { number } = {}
	inFlight = function()
		PurchaseService.syncBoosters()
		table.insert(seen, #DataService.profileOf(stayer).Data.boosters)
	end
	t.equal(
		PurchaseService.receive(stayer, receiptOf(stayer, SKIP_PRODUCT_ID, "k1")),
		Granted,
		"the Time Skip is granted"
	)
	t.equal(seen[1], 1, "the sync skips the player whose receipt is in flight")

	-- The buyer leaves while others stay: the Sunshine Hour is dropped from the profile, the Turbo is kept.
	PurchaseService.leave(leaver)
	local left = DataService.profileOf(leaver).Data.boosters
	t.equal(#left, 1, "the leaver's Sunshine Hour is dropped while others stay")
	t.equal(left[1].kind, "turbo", "the leaver's Turbo is kept")

	-- A leave while the buyer's receipt is in flight writes nothing.
	seen = {}
	inFlight = function()
		PurchaseService.leave(stayer)
		table.insert(seen, #DataService.profileOf(stayer).Data.boosters)
	end
	t.equal(
		PurchaseService.receive(stayer, receiptOf(stayer, SKIP_PRODUCT_ID, "k2")),
		Granted,
		"a second Time Skip is granted"
	)
	t.equal(seen[1], 1, "leave writes nothing while the receipt is in flight")

	-- The last player out keeps both boosters: the empty server closes.
	present = { solo }
	t.truthy(DataService.load(solo) ~= nil, "the profile loads for the last player")
	PurchaseService.join(solo)
	local soloSun = PurchaseService.receive(solo, receiptOf(solo, PRODUCT_ID, "s"))
	t.equal(soloSun, Granted, "the last player's Sunshine Hour is granted")
	local soloTurbo = PurchaseService.receive(solo, receiptOf(solo, TURBO_PRODUCT_ID, "t"))
	t.equal(soloTurbo, Granted, "the last player's Turbo is granted")
	PurchaseService.leave(solo)
	t.equal(#DataService.profileOf(solo).Data.boosters, 2, "the last player out keeps both boosters")

	-- Put everything back: the test Roblox IDs, the player list, the payout, the pass check.
	inFlight = nil
	PurchaseService.setPlayerList(nil)
	PurchaseService.setPayout(function(): number
		return 0
	end, function() end)
	PurchaseService.confirmPass = confirm
	turboOffer.robloxId = turboPlaceholder
	skipOffer.robloxId = skipPlaceholder
	for _, buyer in { leaver, stayer, solo } do
		DataService.release(buyer, nil)
	end
	DataService.flush(10)

	sunshine.robloxId = placeholder
	BoostService.reset()
end
