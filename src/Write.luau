--[[
    The writes, merged onto a Leaderboard: set's, and each save of the queue
    through the one pool of board writes every object on the server shares,
    with a call's writes settled together
--]]

--!strict
local Write = {}

local Promise: any = require(script.Parent.Parent.Promise)

local Board = require(script.Parent.Board)
local Constants = require(script.Parent.Constants)
local Queue = require(script.Parent.Queue)
local Types = require(script.Parent.Config.Types.Leaderboard)
local Validate = require(script.Parent.Validate)

local MAX_IN_FLIGHT: number = Constants.MAX_IN_FLIGHT

type Board = Board.Board
type Entry = Queue.Entry
type Leaderboard = Types.Leaderboard
type RowEntry = Queue.RowEntry
type Targets = Types.Targets
type Total = Types.Total

local Writing: number = 0 -- The board writes in flight across every object's saves, at most MAX_IN_FLIGHT
local Waiting: { () -> () } = {} -- Each lane waiting for one of those writes to end, oldest first

--- Writes the value straight to each named board, as a number or as a
--- function given the player's total. An `AllTime` board keeps the higher
--- value. A bad number throws at the call, and a function whose return
--- breaks the same rule rejects that board's write. On an object given
--- `totals`, each other board's total goes into the game's table at the
--- call, the function running there, and its row is written at once. A row
--- that misses waits for the next save
--- @method set
--- @within Leaderboard
--- @param boards "All" | { [string]: true } -- Every board, or a dictionary holding true for each board it targets
--- @param userId number -- A whole number; a negative one passes, as Studio's test players have
--- @param value number | (old: number) -> number -- A whole, non-negative number, or a function returning one
--- @return Promise<()> -- Resolves once every write has been tried, and rejects once all settle if one failed

function Write.set(self: Leaderboard, boards: Targets, userId: number, value: number | (old: number) -> number): any
	self:_checkLive("set")

	local names: { string } = Validate.targets("set", self._names, boards)
	Validate.userId("set", userId)

	local transform: (old: number) -> number
	if type(value) == "function" then
		local given: (old: number) -> number = value

		-- Runs inside each store's UpdateAsync, or at the call for a total the game holds, so a bad return
		-- fails that board's write rather than the call
		transform = function (old: number): number
			local returned: number = given(old)
			Validate.count("set", "a value", returned)

			return returned
		end
	else
		local fixed: number = value
		Validate.count("set", "a value", fixed)

		transform = function (): number
			return fixed
		end
	end

	-- Asked after every check, so a call that throws for a player with no data has changed nothing
	local held: { [string]: Total }? = self:_holding("set", names, userId)

	local writes: { any } = {}
	for _, name: string in names do
		local board: Board = self._boards[name]
		local write: any

		if held and board:keepsTotals() then
			write = self:_setHeld(held, name, userId, transform)
		else
			-- A value that landed with its row missed queues 0, so the next save writes the row
			write = board:update(userId, transform):andThen(function (_: number, missed: boolean?)
				if missed then
					self._queue:add(userId, name, 0)
				end
			end)
		end

		table.insert(writes, write)
	end

	return self:_track(self:_settleAll(writes, `set {userId}'s value`))
end

--[[
    Resolves once one of the server's MAX_IN_FLIGHT board writes is free,
    holding it until free hands it on
--]]

local function claim(): any
	if Writing < MAX_IN_FLIGHT then
		Writing += 1

		return Promise.resolve()
	end

	return Promise.new(function (resolve: () -> ())
		table.insert(Waiting, resolve)
	end)
end

--[[
    Hands a finished write's place to the lane that has waited longest, or
    frees it when no lane waits
--]]

local function free()
	local waiter: (() -> ())? = table.remove(Waiting, 1)
	if waiter then
		waiter()
	else
		Writing -= 1
	end
end

--[[
    Takes the queue and writes it through MAX_IN_FLIGHT lanes, each writing
    its next entry once its last has settled and the server's pool has room.
    A failed write puts its amount back, a write whose row missed queues 0
    so the next save writes the row, a queued row that misses goes back
    unless a newer one was queued since, and the save rejects once every
    write has settled
--]]

function Write._write(self: Leaderboard): any
	local writes: { any } = {}
	local jobs: { () -> () } = {} -- Each runs one board write and waits for it to settle

	for _, entry: Entry in self._queue:take() do
		table.insert(jobs, function ()
			local write: any = self._boards[entry.board]:update(entry.userId, function (old: number): number
				return old + entry.amount
			end)

			table.insert(writes, write)

			-- A landed write gives its total and then whether its row missed
			local written: boolean, _: any, missed: boolean? = write:await()
			if not written then
				self._queue:restore(entry)
			elseif missed then
				self._queue:add(entry.userId, entry.board, 0)
			end
		end)
	end

	for _, entry: RowEntry in self._queue:takeRows() do
		table.insert(jobs, function ()
			local write: any = self._boards[entry.board]:writeRow(entry.userId, entry.total, entry.window)
			table.insert(writes, write)

			local _, missed: boolean = write:await()
			if missed then
				self._queue:restoreRow(entry)
			end
		end)
	end

	local lanes: { any } = {}
	local taken: number = 0

	for _ = 1, math.min(MAX_IN_FLIGHT, #jobs) do
		-- A lane loops rather than chaining, so writes that settle at once never deepen the stack
		local lane: any = Promise.new(function (resolve: () -> ())
			while taken < #jobs do
				taken += 1
				local job: () -> () = jobs[taken]

				claim():await()
				job()
				free()
			end

			resolve()
		end)

		table.insert(lanes, lane)
	end

	return Promise.allSettled(lanes):andThen(function (): any
		return self:_settleAll(writes, "save every queued amount, and the failed ones stay queued")
	end)
end

--[[
    Waits for every promise to settle, then rejects with each failure's
    reason if any failed, so one failed write stops none of the others
--]]

function Write._settleAll(_: Leaderboard, promises: { any }, action: string): any
	local reasons: { string } = {}
	local caught: { any } = {}

	for _, promise: any in promises do
		local handled: any = promise:catch(function (reason: any)
			table.insert(reasons, tostring(reason))
		end)

		table.insert(caught, handled)
	end

	return Promise.allSettled(caught):andThen(function (): any
		if #reasons > 0 then
			local failed: string = `{#reasons} of {#promises} writes failed`

			return Promise.reject(`Leaderboard could not {action}: {failed}. {table.concat(reasons, "; ")}`)
		end

		return nil
	end)
end

return Write
