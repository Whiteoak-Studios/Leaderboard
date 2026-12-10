--[[
    increment and set throw at the call, naming the player, when the game's
    totals function returns nil for them, and change and queue nothing on
    any board, while an AllTime board alone never asks for the totals
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Mentions = require("../../Mentions")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local DAILY: string = "Held-Missing-Daily"
local ALL_TIME: string = "Held-Missing-AllTime"
local LOADED: number = 1
local MISSING: number = 4242
local AMOUNT: number = 5

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local data: any = env.services.DataStoreService
	local maps: any = env.services.MemoryStoreService
	local profiles: any, totals: any = Profiles({ LOADED })
	local object: any = env.require("init").new({ Daily = DAILY, AllTime = ALL_TIME }, nil, totals)

	-- A board writes rows only once this server has read it, so a queued row would land
	env.settle(object:getAll("All"))

	local calls: { [string]: () -> () } = {
		increment = function ()
			object:increment("All", MISSING, AMOUNT)
		end,

		set = function ()
			object:set("All", MISSING, AMOUNT)
		end,

		["set with a function"] = function ()
			object:set("All", MISSING, function (old: number): number
				return old + AMOUNT
			end)
		end,
	}

	for label: string, call: () -> () in calls do
		local ran: boolean, thrown: any = pcall(call)
		if ran or not Mentions(thrown, `{MISSING}`) or not Mentions(thrown, "returned nil") then
			return false, `{label} for a player with no data ran {ran}, or threw {thrown}`
		end
	end

	local requests: { { { any } } } = {
		Calls(data, "GetDataStore"),
		Calls(data, "GetOrderedDataStore"),
		Calls(maps, "GetSortedMap"),
	}

	local saved: boolean, reason: any = env.settle(object:save())
	if not saved then
		return false, `the save after the refusals rejected: {reason}`
	end

	for _, made: { { any } } in requests do
		if #made > 0 then
			return false, `the refused calls left something queued, and the save made {#made} store calls`
		end
	end

	if profiles[MISSING] ~= nil or #maps.peek(`{DAILY}:{Start.DAY}`) ~= 0 or data.peekOrdered(ALL_TIME, MISSING) then
		return false, "a refused call changed the game's data, a row or AllTime"
	end

	-- An increment of AllTime alone keeps no held total, so it never asks and still queues
	object:increment({ AllTime = true }, MISSING, AMOUNT)
	env.settle(object:save())

	local allTime: number? = data.peekOrdered(ALL_TIME, MISSING)
	if allTime ~= AMOUNT then
		return false, `an increment of AllTime alone saved {allTime}, not {AMOUNT}`
	end

	return true, nil
end
