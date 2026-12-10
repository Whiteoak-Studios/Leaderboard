--[[
    set on an object whose game holds the totals writes each total into the
    table at the call and its row at once, a function's bad return rejects
    that board's write alone, and AllTime keeps the higher value as before
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Mentions = require("../../Mentions")
local Profiles = require("../../Profiles")

local DAILY: string = "Held-Set-Daily"
local WEEKLY: string = "Held-Set-Weekly"
local ALL_TIME: string = "Held-Set-AllTime"
local USER: number = 1
local FIRST: number = 50
local LOWER: number = 20
local ADDED: number = 30
local SMALL: number = 7
local CUT: number = 10 -- Taken off every board, which leaves Weekly's SMALL below 0

type Step = {
	boards: any,
	value: any,
	set: boolean, -- Whether the set resolves
	daily: number,
	weekly: number,
	allTime: number,
}

--[[
    The value of the player's row on each board, by board name
--]]

local function rowsOf(results: { any }): { [string]: number }
	local values: { [string]: number } = {}
	for _, result: any in results do
		for _, row: any in result.rows do
			if row.userId == USER then
				values[result.board] = row.value
			end
		end
	end

	return values
end

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local data: any = env.services.DataStoreService
	local profiles: any, totals: any = Profiles({ USER })
	local object: any = env.require("init").new({ Daily = DAILY, Weekly = WEEKLY, AllTime = ALL_TIME }, nil, totals)

	env.settle(object:getAll("All"))
	local standard: { { any } } = Calls(data, "GetDataStore")

	-- Each step's call, and what each board then holds
	local steps: { Step } = {
		{ boards = "All", value = FIRST, set = true, daily = FIRST, weekly = FIRST, allTime = FIRST },
		{ boards = "All", value = LOWER, set = true, daily = LOWER, weekly = LOWER, allTime = FIRST },
		{
			boards = "All",
			value = function (old: number): number
				return old + ADDED
			end,
			set = true,
			daily = LOWER + ADDED,
			weekly = LOWER + ADDED,
			allTime = FIRST + ADDED,
		},
		{
			boards = { Weekly = true },
			value = SMALL,
			set = true,
			daily = LOWER + ADDED,
			weekly = SMALL,
			allTime = FIRST + ADDED,
		},
		{
			boards = "All",
			value = function (old: number): number
				return old - CUT
			end,
			set = false,
			daily = LOWER + ADDED - CUT,
			weekly = SMALL,
			allTime = FIRST + ADDED,
		},
	}

	for step: number, expected: Step in steps do
		local weeklyBefore: any = profiles[USER][WEEKLY]
		local setting: any = object:set(expected.boards, USER, expected.value)

		-- The totals are in the table before the write settles
		local daily: any = profiles[USER][DAILY]
		local weekly: any = profiles[USER][WEEKLY]
		if not daily or daily.total ~= expected.daily or not weekly or weekly.total ~= expected.weekly then
			local held: string = `Daily {daily and daily.total} and Weekly {weekly and weekly.total}`
			return false, `set {step} left {held} in the table at the call, not {expected.daily} and {expected.weekly}`
		end

		local set: boolean, reason: any = env.settle(setting)
		if set ~= expected.set then
			return false, `set {step} resolved {set} with {reason}, where it resolves {expected.set}`
		end

		if not set and (not Mentions(reason, `{SMALL - CUT}`) or profiles[USER][WEEKLY] ~= weeklyBefore) then
			return false, `set {step}'s rejection {reason} did not name Weekly's bad return, or Weekly's record changed`
		end

		-- With no save, each row already holds its board's value
		local read: boolean, results: any = env.settle(object:getAll("All"))
		if not read then
			return false, `the read after set {step} rejected: {results}`
		end

		local rows: { [string]: number } = rowsOf(results)
		if rows.Daily ~= expected.daily or rows.Weekly ~= expected.weekly or rows.AllTime ~= expected.allTime then
			local values: string = `Daily {rows.Daily}, Weekly {rows.Weekly} and AllTime {rows.AllTime}`
			return false, `after set {step} the rows read {values}`
		end

		local allTime: number? = data.peekOrdered(ALL_TIME, USER)
		if allTime ~= expected.allTime then
			return false, `after set {step} AllTime's store holds {allTime}, not {expected.allTime}`
		end
	end

	if #standard ~= 0 then
		return false, `the sets asked for {#standard} standard stores, where the game holds the totals`
	end

	return true, nil
end
