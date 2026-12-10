--[[
    On a full board whose game holds the totals, a save writes no row for a
    total at or below the cutoff and writes one past it, and a player the
    last read kept has their row written at any total, by a set or a save
--]]

--!strict
local Calls = require("../../Calls")
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")
local Start = require("../../Start")

local KEY: string = "Held-Belongs-Daily"
local MAP: string = `{KEY}:{Start.DAY}`
local FLOOR: number = 1000 -- The filled players hold FLOOR plus their id, so the cutoff is FLOOR + 1
local BELOW: number = 9001
local AT: number = 9002
local PAST: number = 9003
local KEPT: number = 1 -- A filled player, at the cutoff
local LOW: number = 3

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
	local keep: number = env.require("Constants").KEPT_ROWS

	local users: { number } = { BELOW, AT, PAST }
	for userId: number = 1, keep do
		table.insert(users, userId)
	end

	local profiles: any, totals: any = Profiles(users)
	local object: any = env.require("init").new({ Daily = KEY }, nil, totals)
	local standard: { { any } } = Calls(env.services.DataStoreService, "GetDataStore")

	-- The first read finds the map empty, so the fill's rows all go in, and the next read finds it full
	env.settle(object:getAll("All"))
	for userId: number = 1, keep do
		object:increment({ Daily = true }, userId, FLOOR + userId)
	end

	env.settle(object:save())
	if #maps.peek(MAP) ~= keep then
		return false, `the fill left {#maps.peek(MAP)} rows, not {keep}`
	end

	env.settle(object:getAll("All"))
	local writes: { { any } } = Calls(maps, "GetSortedMap")

	object:increment({ Daily = true }, BELOW, FLOOR)
	object:increment({ Daily = true }, AT, FLOOR + 1)
	env.settle(object:save())

	if #writes ~= 0 or valueOf(maps.peek(MAP), BELOW) or valueOf(maps.peek(MAP), AT) then
		return false, `totals at and below the cutoff {FLOOR + 1} sent {#writes} row writes, or took a row`
	end

	object:increment({ Daily = true }, PAST, FLOOR + 2)
	env.settle(object:save())

	local past: number? = valueOf(maps.peek(MAP), PAST)
	if #writes ~= 1 or past ~= FLOOR + 2 then
		return false, `a total past the cutoff sent {#writes} row writes and left the row at {past}, not {FLOOR + 2}`
	end

	-- A kept player's row follows their total below the cutoff, from a set at once and from a save
	local set: boolean, reason: any = env.settle(object:set({ Daily = true }, KEPT, LOW))
	local lowered: number? = valueOf(maps.peek(MAP), KEPT)
	if not set or lowered ~= LOW then
		return false, `the kept player's set resolved {set} with {reason} and left the row at {lowered}, not {LOW}`
	end

	object:increment({ Daily = true }, KEPT, 1)
	env.settle(object:save())

	local raised: number? = valueOf(maps.peek(MAP), KEPT)
	if #writes ~= 3 or raised ~= LOW + 1 then
		return false, `the kept player's save sent {#writes - 2} row writes and left the row at {raised}, not {LOW + 1}`
	end

	-- Every total, written or not, is in the game's table, and no totals store was asked for
	local expected: { [number]: number } = { [BELOW] = FLOOR, [AT] = FLOOR + 1, [PAST] = FLOOR + 2, [KEPT] = LOW + 1 }
	for userId: number, total: number in expected do
		local record: any = profiles[userId][KEY]
		if not record or record.total ~= total then
			return false, `the game's table holds {record and record.total} for player {userId}, not {total}`
		end
	end

	if #standard ~= 0 then
		return false, `the saves asked for {#standard} standard stores, where the game holds the totals`
	end

	return true, nil
end
