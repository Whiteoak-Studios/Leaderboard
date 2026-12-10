--[[
    The live check of the totals a game holds, for the play server only: an
    object given a totals function over a plain table, its rows and AllTime
    read back from the real stores, and its totals stores left empty
--]]

--!strict
local ServerScriptService = game:GetService("ServerScriptService")
local ServerPackages = ServerScriptService.ServerPackages

local Leaderboard = require(ServerPackages.Leaderboard)

local Board = require(ServerPackages.Leaderboard.Board)
local Checks = require(script.Parent.Checks)
local Jobs = require(script.Parent.Jobs)
local Stores = require(script.Parent.Stores)

local AWAIT_DEADLINE: number = 60 -- Seconds the check waits on any one call to the package
local VALUE: number = 123456789 -- What the check adds, wide enough that any rounding would show

type Package = typeof(Leaderboard)
type Object = Leaderboard.Leaderboard
type BoardResult = Leaderboard.BoardResult
type BoardConfig = Leaderboard.BoardConfig
type Total = Leaderboard.Total
type Entry = Checks.Entry

local HeldTotals = {}

local function await(promise: any): any
	return Jobs.await(promise, AWAIT_DEADLINE)
end

--[[
    An increment saved on an object that holds its totals in the game's
    table: the table holds the total and its window, getAll reads it back on
    every board, each map holds its row and AllTime its value, and the
    boards' totals stores hold nothing
--]]

function HeldTotals.writes(runId: string): (boolean, string)
	local Package: Package = Jobs.copy()
	local boards: { [string]: BoardConfig } = Checks.boards(runId, "held")
	local userId: number = Checks.users("held")[1]
	local profile: { [string]: Total } = {} -- Stands in for the player's data in the game, keyed by each board's key

	local object: Object = Package.new(boards, nil, function (id: number): { [string]: Total }?
		return id == userId and profile or nil
	end)

	return Jobs.finish({ object }, AWAIT_DEADLINE, function (): (boolean, string)
		await(object:getAll("All")) -- Sets each map's cutoff, so the save writes the rows

		-- The window is read from the clock inside the call, so either second around it is the board's
		local before: number = os.time()
		object:increment("All", userId, VALUE)
		local after: number = os.time()

		await(object:save())

		-- 1) The game's table holds each held board's total in the window its totals give
		local held: boolean = true
		local records: { string } = {}

		for name: string in Checks.maps(boards) do
			local config: BoardConfig = boards[name]
			local record: Total? = profile[Board.keyOf(config)]
			local opened: number = Checks.windowAt(name, config, before)
			local closed: number = Checks.windowAt(name, config, after)
			local window: number? = record and record.window

			held = held and record ~= nil and record.total == VALUE and (window == opened or window == closed)

			local expected: string = opened == closed and `{opened}` or `{opened} or {closed}`
			table.insert(records, `{name} {record and record.total} in window {window}, its board's {expected}`)
		end

		-- 2) getAll reads the total back on every board
		local exact: boolean, read: string = Jobs.settle(function (): (boolean, string)
			local results: { BoardResult } = await(object:getAll("All"))

			return Checks.readBack(results, boards, userId, VALUE)
		end)

		-- 3) Each map holds the row and AllTime the value, and no totals store holds a record
		local written: { Entry } = {}
		local unwritten: { Entry } = {}
		for _, entry: Entry in Checks.entries({ boards }, { userId }) do
			table.insert(entry.store == "totals" and unwritten or written, entry)
		end

		local stored: boolean, found: string = Jobs.settle(function (): (boolean, string)
			return Stores.holds(written, VALUE)
		end)

		local clear: boolean, left: string = Stores.holds(unwritten, nil)

		local queued: string = `added {VALUE} for {userId} and saved`
		local kept: string = `the game's table held {table.concat(records, ", ")}`
		local stores: string = `the maps and AllTime hold {found}; the totals stores hold {left}`

		return held and exact and stored and clear, `{queued}; {kept}; getAll read {read}; {stores}`
	end)
end

return HeldTotals
