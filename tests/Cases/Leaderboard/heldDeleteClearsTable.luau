--[[
    delete on an object whose game holds the totals clears the player's
    record from the table at the call and removes their row, the next save
    brings neither back, even after a failed write in flight, and a player
    whose data was released still loses their row
--]]

--!strict
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local KEY: string = "Held-Delete-Daily"
local MAP: string = `{KEY}:{Start.DAY}`
local SAVED: number = 1
local IN_FLIGHT: number = 2
local RELEASED: number = 3
local AMOUNT: number = 5
local ADDED: number = 3
local DELAY: number = 10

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
	local profiles: any, totals: any = Profiles({ SAVED, IN_FLIGHT, RELEASED })
	local object: any = env.require("init").new({ Daily = KEY }, nil, totals)

	env.settle(object:getAll("All"))
	object:increment({ Daily = true }, SAVED, AMOUNT)
	object:increment({ Daily = true }, RELEASED, AMOUNT)
	env.settle(object:save())

	if valueOf(maps.peek(MAP), SAVED) ~= AMOUNT or valueOf(maps.peek(MAP), RELEASED) ~= AMOUNT then
		return false, "the first save left no rows to delete"
	end

	-- A row queued after the save goes with the record, which leaves the table at the call
	object:increment({ Daily = true }, SAVED, ADDED)

	local record: any = profiles[SAVED][KEY]
	if not record or record.total ~= AMOUNT + ADDED then
		return false, `the table held {record and record.total} before the delete, not {AMOUNT + ADDED}`
	end

	local deleting: any = object:delete({ Daily = true }, SAVED)
	if profiles[SAVED][KEY] ~= nil then
		return false, "the delete left the player's record in the table at its call"
	end

	local deleted: boolean, reason: any = env.settle(deleting)
	if not deleted or valueOf(maps.peek(MAP), SAVED) then
		return false, `the delete resolved {deleted} with {reason}, or left the row`
	end

	-- A row a failed write in flight puts back is dropped once that write settles
	object:increment({ Daily = true }, IN_FLIGHT, AMOUNT)
	maps.delayNext("UpdateAsync", DELAY)
	maps.failNext("UpdateAsync")

	local saving: any = object:save()
	local removing: any = object:delete({ Daily = true }, IN_FLIGHT)
	env.settle(saving)

	local removed: boolean, failure: any = env.settle(removing)
	if not removed then
		return false, `the delete beside the failed write rejected: {failure}`
	end

	-- The game's data was released, so only the row goes
	profiles[RELEASED] = nil

	local cleared: boolean, refusal: any = env.settle(object:delete({ Daily = true }, RELEASED))
	if not cleared or valueOf(maps.peek(MAP), RELEASED) then
		return false, `the delete of released data resolved {cleared} with {refusal}, or left the row`
	end

	env.settle(object:save())

	local rows: { any } = maps.peek(MAP)
	if #rows ~= 0 or profiles[SAVED][KEY] ~= nil or profiles[IN_FLIGHT][KEY] ~= nil then
		return false, `the save after the deletes brought back {#rows} rows or a record in the table`
	end

	return true, nil
end
