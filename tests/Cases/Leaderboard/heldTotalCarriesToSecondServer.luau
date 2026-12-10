--[[
    A player's total carries to a second server through the game's table,
    as a session-locked profile moves with the player, and the row that
    server writes adds to it, read the same from both servers
--]]

--!strict
local Environment = require("../../Environment")
local Profiles = require("../../Profiles")

local KEY: string = "Held-Servers-Daily"
local USER: number = 1
local FIRST: number = 5
local SECOND: number = 3

return function (): (boolean, string | nil)
	local first: any = Environment.new()
	local second: any = Environment.new({ server = first })
	local profiles: any, totals: any = Profiles({ USER })
	local servers: { any } = {
		first.require("init").new({ Daily = KEY }, nil, totals),
		second.require("init").new({ Daily = KEY }, nil, totals),
	}

	first.settle(servers[1]:getAll("All"))
	second.settle(servers[2]:getAll("All"))

	servers[1]:increment({ Daily = true }, USER, FIRST)
	first.settle(servers[1]:save())

	-- The player moves to the second server, which reads their total from the same table
	servers[2]:increment({ Daily = true }, USER, SECOND)
	if profiles[USER][KEY].total ~= FIRST + SECOND then
		return false, `the second server's increment left {profiles[USER][KEY].total}, not {FIRST + SECOND}`
	end

	second.settle(servers[2]:save())

	for index: number, server: any in servers do
		local env: any = index == 1 and first or second
		local read: boolean, results: any = env.settle(server:getAll("All"))
		local rows: { any } = read and results[1].rows or {}

		if #rows ~= 1 or rows[1].userId ~= USER or rows[1].value ~= FIRST + SECOND then
			return false, `server {index} read {#rows} rows, the first at {rows[1] and rows[1].value}`
		end
	end

	return true, nil
end
