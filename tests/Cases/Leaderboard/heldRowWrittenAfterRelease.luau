--[[
    A player whose data the game released after their last increment, as
    it does when they leave, still gets their row at the next save, from
    the total the queue carries, with no totals store written
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local KEY: string = "Held-Released-Daily"
local USER: number = 1
local AMOUNT: number = 8

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local maps: any = env.services.MemoryStoreService
	local profiles: any, totals: any = Profiles({ USER })
	local object: any = env.require("init").new({ Daily = KEY }, nil, totals)
	local standard: { { any } } = Calls(env.services.DataStoreService, "GetDataStore")

	env.settle(object:getAll("All"))
	object:increment({ Daily = true }, USER, AMOUNT)

	-- The game saves the player's data as they leave and releases it
	local released: any = profiles[USER][KEY]
	profiles[USER] = nil

	local saved: boolean, reason: any = env.settle(object:save())
	if not saved then
		return false, `the save after the release rejected: {reason}`
	end

	local rows: { any } = maps.peek(`{KEY}:{Start.DAY}`)
	if #rows ~= 1 or rows[1].key ~= `{USER}` or rows[1].value ~= AMOUNT then
		return false, `the save left {#rows} rows, the first at {rows[1] and rows[1].value}, not one at {AMOUNT}`
	end

	if not released or released.total ~= AMOUNT or #standard ~= 0 then
		return false, `the released data held {released and released.total}, or a totals store was written`
	end

	return true, nil
end
