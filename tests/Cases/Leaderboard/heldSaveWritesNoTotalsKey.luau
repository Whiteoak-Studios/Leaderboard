--[[
    A save of an object whose game holds the totals writes no totals store:
    AllTime's ordered store is written as before beside Daily's row, and an
    object with no AllTime board sends DataStoreService no request at all
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local DAILY: string = "Held-Save-Daily"
local WEEKLY: string = "Held-Save-Weekly"
local ALL_TIME: string = "Held-Save-AllTime"
local USER: number = 1
local AMOUNT: number = 5

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local data: any = env.services.DataStoreService
	local profiles: any, totals: any = Profiles({ USER })
	local object: any = env.require("init").new({ Daily = DAILY, AllTime = ALL_TIME }, nil, totals)

	-- A board writes rows only once this server has read it
	env.settle(object:getAll("All"))

	local standard: { { any } } = Calls(data, "GetDataStore")
	local ordered: { { any } } = Calls(data, "GetOrderedDataStore")

	object:increment("All", USER, AMOUNT)
	local saved: boolean, reason: any = env.settle(object:save())
	if not saved then
		return false, `the save rejected: {reason}`
	end

	if #standard ~= 0 or data.peek(DAILY, USER) ~= nil then
		return false, `the save asked for {#standard} standard stores, or wrote Daily's totals store`
	end

	local allTime: number? = data.peekOrdered(ALL_TIME, USER)
	if #ordered ~= 1 or allTime ~= AMOUNT then
		return false, `AllTime's ordered store took {#ordered} requests and holds {allTime}, not 1 and {AMOUNT}`
	end

	local rows: { any } = env.services.MemoryStoreService.peek(`{DAILY}:{Start.DAY}`)
	local record: any = profiles[USER][DAILY]
	if #rows ~= 1 or rows[1].value ~= AMOUNT or not record or record.total ~= AMOUNT then
		return false, `Daily holds {#rows} rows and the game's table {record and record.total}, not one row of {AMOUNT}`
	end

	-- With no AllTime board, a save asks DataStoreService for nothing, and both rows still land
	local other: any = Environment.new()
	local otherData: any = other.services.DataStoreService
	local otherProfiles: any, otherTotals: any = Profiles({ USER })
	local otherObject: any = other.require("init").new({ Daily = DAILY, Weekly = WEEKLY }, nil, otherTotals)
	local requests: { { { any } } } = { Calls(otherData, "GetDataStore"), Calls(otherData, "GetOrderedDataStore") }

	other.settle(otherObject:getAll("All"))
	otherObject:increment("All", USER, AMOUNT)

	local otherSaved: boolean, otherReason: any = other.settle(otherObject:save())
	if not otherSaved then
		return false, `the save with no AllTime board rejected: {otherReason}`
	end

	if #requests[1] + #requests[2] ~= 0 then
		return false, `the save with no AllTime board sent DataStoreService {#requests[1] + #requests[2]} requests`
	end

	local read: boolean, results: any = other.settle(otherObject:getAll("All"))
	if not read then
		return false, `the read after the save rejected: {results}`
	end

	for _, result: any in results do
		local held: any = otherProfiles[USER][result.board == "Daily" and DAILY or WEEKLY]
		local total: number? = held and held.total
		if #result.rows ~= 1 or result.rows[1].value ~= AMOUNT or total ~= AMOUNT then
			return false, `{result.board} read {#result.rows} rows and its table holds {total}, not {AMOUNT}`
		end
	end

	return true, nil
end
