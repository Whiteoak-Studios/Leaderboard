--[[
    increment writes each board's new total and window into the game's
    table before it returns, asking the totals function once and touching
    no store, and a total whose window has ended starts again from the amount
--]]

--!strict
local task = require("@lune/task")

local Calls = require("../../Calls")
local Clock = require("../../Fakes/Clock")
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local DAILY: string = "Held-Increment-Daily"
local WIPE: string = "Held-Increment-Wipe"
local HOUR: number = 3600 -- The rolling board's window, shorter than the time to midnight
local LATER: number = 600 -- Seconds to the second increment, inside both windows
local USER: number = 1
local FIRST: number = 4
local SECOND: number = 3
local THIRD: number = 2

--[[
    Whether the record holds the total and the window
--]]

local function holds(record: any, total: number, window: number): boolean
	return record ~= nil and record.total == total and record.window == window
end

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local profiles: any, totals: any = Profiles({ USER })

	local asked: number = 0
	local function counted(userId: number): any
		asked += 1

		return totals(userId)
	end

	local object: any = env.require("init").new({
		Daily = DAILY,
		Wipe = { expirySeconds = HOUR, key = WIPE },
	}, nil, counted)

	local requests: { { { any } } } = {
		Calls(env.services.DataStoreService, "GetDataStore"),
		Calls(env.services.DataStoreService, "GetOrderedDataStore"),
		Calls(env.services.MemoryStoreService, "GetSortedMap"),
	}

	-- A thread that yields hands control back here before it sets finished
	local finished: boolean = false
	task.spawn(function ()
		object:increment("All", USER, FIRST)
		finished = true
	end)

	if not finished then
		return false, "the increment yielded"
	end

	local daily: any = profiles[USER][DAILY]
	local wipe: any = profiles[USER][WIPE]
	if not holds(daily, FIRST, Start.DAY) or not holds(wipe, FIRST, Clock.START) then
		return false, `the first increment left Daily {daily and daily.total} and the wipe {wipe and wipe.total}`
	end

	if asked ~= 1 then
		return false, `the increment asked the totals function {asked} times, not once`
	end

	for _, calls: { { any } } in requests do
		if #calls > 0 then
			return false, `the increment made {#calls} store calls`
		end
	end

	-- In the same windows the totals add up, each in a fresh table, and the wipe keeps its first write's time
	env.clock.advance(LATER)
	object:increment("All", USER, SECOND)

	local nextDaily: any = profiles[USER][DAILY]
	local nextWipe: any = profiles[USER][WIPE]
	if not holds(nextDaily, FIRST + SECOND, Start.DAY) or not holds(nextWipe, FIRST + SECOND, Clock.START) then
		local left: string = `Daily {nextDaily and nextDaily.total} and the wipe {nextWipe and nextWipe.total}`
		return false, `the second increment left {left} from {nextWipe and nextWipe.window}`
	end

	if nextDaily == daily or not holds(daily, FIRST, Start.DAY) then
		return false, "the second increment changed the record the first wrote, rather than writing a fresh one"
	end

	-- At midnight both windows have ended, so each total starts again from the amount
	env.clock.advance(Start.TO_MIDNIGHT - LATER)
	object:increment("All", USER, THIRD)

	local lastDaily: any = profiles[USER][DAILY]
	local lastWipe: any = profiles[USER][WIPE]
	if not holds(lastDaily, THIRD, Start.DAY + 1) or not holds(lastWipe, THIRD, Clock.START + Start.TO_MIDNIGHT) then
		local dailyLeft: string = `Daily {lastDaily and lastDaily.total} in {lastDaily and lastDaily.window}`
		local left: string = `{dailyLeft} and the wipe {lastWipe and lastWipe.total}`
		return false, `the increment after the windows ended left {left} from {lastWipe and lastWipe.window}`
	end

	return true, nil
end
