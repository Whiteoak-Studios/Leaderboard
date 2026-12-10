--[[
    The totals a game holds, merged onto a Leaderboard: the player's table
    its totals function gives, each board's record written into it, and the
    row each change queues or writes at once
--]]

--!strict
local Held = {}

local Promise: any = require(script.Parent.Parent.Promise)

local Board = require(script.Parent.Board)
local Types = require(script.Parent.Config.Types.Leaderboard)

type Board = Board.Board
type Leaderboard = Types.Leaderboard
type Total = Types.Total

--[[
    The player's table of totals, when the object has a totals function and
    the call targets a board that keeps totals, and otherwise nil. Throws,
    naming the call and the player, when the function gives no table
--]]

function Held._holding(self: Leaderboard, method: string, names: { string }, userId: number): { [string]: Total }?
	local totalsOf: Types.TotalsOf? = self._totals
	if not totalsOf then
		return nil
	end

	local targeted: boolean = false
	for _, name: string in names do
		targeted = targeted or self._boards[name]:keepsTotals()
	end

	if not targeted then
		return nil
	end

	local held: { [string]: Total }? = totalsOf(userId)
	if type(held) ~= "table" then
		local given: string = `the game's totals function returned {typeof(held)} for them, not their table`
		error(`Leaderboard:{method} cannot change user {userId}'s totals, since {given}`, 0)
	end

	return held
end

--[[
    Adds the amount to the player's total on one board in their table, and
    queues the board's row at that total for the next save
--]]

function Held._hold(self: Leaderboard, held: { [string]: Total }, name: string, userId: number, amount: number)
	local record: Total = self._boards[name]:hold(held, function (old: number): number
		return old + amount
	end)

	self._queue:setRow(userId, name, record.total, record.window)
end

--[[
    Sets the player's total on one board in their table at the call, then
    writes its row at once. A transform that throws rejects this board's
    write and leaves its total, and a row that misses waits for the next save
--]]

function Held._setHeld(
	self: Leaderboard,
	held: { [string]: Total },
	name: string,
	userId: number,
	transform: (old: number) -> number
): any
	local board: Board = self._boards[name]

	-- record is the error a throw gives, or the record that landed
	local changed: boolean, record: any = pcall(board.hold, board, held, transform)
	if not changed then
		return Promise.reject(record)
	end

	-- The row written now carries the newest total, so a row queued before it would only write an older one
	self._queue:deleteRow(userId, name)

	return board:writeRow(userId, record.total, record.window):andThen(function (missed: boolean)
		if missed then
			self._queue:restoreRow({ userId = userId, board = name, total = record.total, window = record.window })
		end
	end)
end

--[[
    Clears the player's record of each named board that keeps totals from
    their table, when the totals function gives one
--]]

function Held._release(self: Leaderboard, names: { string }, userId: number)
	local totalsOf: Types.TotalsOf? = self._totals
	if not totalsOf then
		return
	end

	local held: { [string]: Total }? = totalsOf(userId)
	if type(held) ~= "table" then
		return
	end

	for _, name: string in names do
		if self._boards[name]:keepsTotals() then
			self._boards[name]:release(held)
		end
	end
end

return Held
