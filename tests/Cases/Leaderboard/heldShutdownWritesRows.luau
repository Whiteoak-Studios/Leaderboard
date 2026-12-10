--[[
    When the game holds the totals, the shutdown save writes the queued
    rows of Daily and a rolling board before the BindToClose function
    returns, and writes no totals store
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local DAILY: string = "Held-Shutdown-Daily"
local WIPE: string = "Held-Shutdown-Wipe"
local USER: number = 1
local AMOUNT: number = 6
local DELAY: number = 5
local WRITES: number = 2 -- One row write per board

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local maps: any = env.services.MemoryStoreService
	local _, totals: any = Profiles({ USER })
	local object: any = env.require("init").new({
		Daily = DAILY,
		Wipe = { expirySeconds = 3600, key = WIPE },
	}, nil, totals)
	local standard: { { any } } = Calls(env.services.DataStoreService, "GetDataStore")

	-- A board writes rows only once this server has read it
	env.settle(object:getAll("All"))

	object:increment("All", USER, AMOUNT)
	for _ = 1, WRITES do
		maps.delayNext("UpdateAsync", DELAY)
	end

	if not env.close() then
		return false, "BindToClose threw, or did not return within the 30 s the engine gives it"
	end

	local named: { [string]: string } = { Daily = `{DAILY}:{Start.DAY}`, Wipe = WIPE }
	for board: string, map: string in named do
		local rows: { any } = maps.peek(map)
		if #rows ~= 1 or rows[1].key ~= `{USER}` or rows[1].value ~= AMOUNT then
			local landed: string = `{#rows} rows, the first at {rows[1] and rows[1].value}`
			return false, `BindToClose returned before {board}'s row landed: {landed}`
		end
	end

	if #standard ~= 0 then
		return false, `the shutdown save asked for {#standard} standard stores`
	end

	return true, nil
end
