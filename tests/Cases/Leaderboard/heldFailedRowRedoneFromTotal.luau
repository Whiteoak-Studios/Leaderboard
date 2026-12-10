--[[
    When the game holds the totals, a row whose write fails is written at
    the next save from its total, and a newer total queued while the
    failing write was in flight is the one that next save writes
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local KEY: string = "Held-Missed-Daily"
local MAP: string = `{KEY}:{Start.DAY}`
local REDONE: number = 1
local NEWER: number = 2
local AMOUNT: number = 5
local ADDED: number = 2
local DELAY: number = 5

--[[
    The value of the player's row in the items, or nil
--]]

local function valueOf(items: { any }, userId: number): number?
	for _, item: any in items do
		if item.key == `{userId}` then
			return item.value
		end
	end

	return nil
end

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local maps: any = env.services.MemoryStoreService
	local profiles: any, totals: any = Profiles({ REDONE, NEWER })
	local object: any = env.require("init").new({ Daily = KEY }, nil, totals)

	env.settle(object:getAll("All"))

	-- The row write fails and the save still resolves, with no row
	object:increment({ Daily = true }, REDONE, AMOUNT)
	maps.failNext("UpdateAsync")

	local saved: boolean, reason: any = env.settle(object:save())
	if not saved or valueOf(maps.peek(MAP), REDONE) then
		return false, `the save whose row write failed resolved {saved} with {reason}, or left a row`
	end

	-- With nothing scored since, the next save writes the row from the total the game's table holds
	env.settle(object:save())

	local redone: number? = valueOf(maps.peek(MAP), REDONE)
	if redone ~= AMOUNT or profiles[REDONE][KEY].total ~= AMOUNT then
		return false, `the next save wrote the missed row at {redone}, not {AMOUNT}`
	end

	local writes: { { any } } = Calls(maps, "GetSortedMap")
	env.settle(object:save())
	if #writes ~= 0 then
		return false, `a save after the row landed sent {#writes} row writes with nothing queued`
	end

	-- A newer total queued while the failing write waits is not overwritten when that write puts its row back
	object:increment({ Daily = true }, NEWER, AMOUNT)
	maps.delayNext("UpdateAsync", DELAY)
	maps.failNext("UpdateAsync")

	local saving: any = object:save()
	object:increment({ Daily = true }, NEWER, ADDED)
	env.settle(saving)

	if valueOf(maps.peek(MAP), NEWER) then
		return false, "the write made to fail left a row"
	end

	env.settle(object:save())

	local newest: number? = valueOf(maps.peek(MAP), NEWER)
	if newest ~= AMOUNT + ADDED or profiles[NEWER][KEY].total ~= AMOUNT + ADDED then
		return false, `the save after the failed write wrote the row at {newest}, not the newer {AMOUNT + ADDED}`
	end

	return true, nil
end
