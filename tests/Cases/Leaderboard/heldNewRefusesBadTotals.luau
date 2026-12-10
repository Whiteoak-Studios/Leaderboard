--[[
    new throws on totals that are not a function, naming what it was given,
    and holds no slot for it, while nil keeps the package's stores; that an
    object without totals is 2.0.0's is every other case in the suite
--]]

--!strict
local Environment = require("../../Environment")
local Mentions = require("../../Mentions")
local Profiles = require("../../Profiles")

local KEY: string = "Held-New-Daily"

return function (): (boolean, string | nil)
	local env: any = Environment.new()
	local Leaderboard: any = env.require("init")
	local limit: number = env.require("Constants").MAX_OBJECTS
	local _, totals: any = Profiles({})

	local refused: { any } = { 5, "totals", {}, true }
	for _, given: any in refused do
		local built: boolean, thrown: any = pcall(Leaderboard.new, { Daily = KEY }, nil, given)
		if built or not Mentions(thrown, "function") or not Mentions(thrown, typeof(given)) then
			return false, `new with totals of {typeof(given)} built {built}, or threw {thrown}`
		end
	end

	-- No refusal held a slot, so the server's limit of objects still builds, with totals, nil and none
	local objects: { any } = {
		Leaderboard.new({ Daily = `{KEY}-1` }, nil, totals),
		Leaderboard.new({ Daily = `{KEY}-2` }, nil, nil),
		Leaderboard.new({ Daily = `{KEY}-3` }),
	}

	if #objects ~= limit then
		return false, `the case builds {#objects} objects, where the server holds {limit}`
	end

	-- The object given nil keeps its totals in the package's store
	env.settle(objects[2]:getAll("All"))
	objects[2]:increment({ Daily = true }, 1, 1)
	env.settle(objects[2]:save())

	local record: any = env.services.DataStoreService.peek(`{KEY}-2`, 1)
	if not record or record.total ~= 1 then
		return false, `the object given nil totals saved {record and record.total} to its totals store, not 1`
	end

	return true, nil
end
