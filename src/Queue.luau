--[[
    What waits to be saved, one per user and board: the amounts a save adds
    to the stores, and the rows of totals a game holds, each with its total
--]]

--!strict
local Queue = {}
Queue.__index = Queue

export type Entry = {
	userId: number,
	board: string,
	amount: number,
}

export type RowEntry = {
	userId: number,
	board: string,
	total: number,
	window: number, -- The window the total counts in, as a board's totals number it
}

type Row = {
	total: number,
	window: number,
}

type Fields = {
	_amounts: { [number]: { [string]: number } }, -- Each user's queued amount per board
	_rows: { [number]: { [string]: Row } }, -- Each user's latest row per board whose game holds the totals
}

function Queue.new(): Self
	return setmetatable({
		_amounts = {} :: { [number]: { [string]: number } },
		_rows = {} :: { [number]: { [string]: Row } },
	}, Queue)
end

--[[
    Deletes one user and board's entry from a table of entries by user, and
    the user with it once they have nothing else in it
--]]

local function drop<T>(queued: { [number]: { [string]: T } }, userId: number, board: string)
	local boards: { [string]: T }? = queued[userId]
	if not boards then
		return
	end

	boards[board] = nil

	if next(boards) == nil then
		queued[userId] = nil
	end
end

--[[
    Adds an amount to whatever is already queued for that user and board
--]]

function Queue.add(self: Self, userId: number, board: string, amount: number)
	local boards: { [string]: number } = self._amounts[userId] or {}
	boards[board] = (boards[board] or 0) + amount
	self._amounts[userId] = boards
end

--[[
    Empties the queue's amounts and returns one entry per user and board,
    so an amount added from here on waits for the next take
--]]

function Queue.take(self: Self): { Entry }
	local entries: { Entry } = {}
	for userId: number, boards: { [string]: number } in self._amounts do
		for board: string, amount: number in boards do
			table.insert(entries, { userId = userId, board = board, amount = amount })
		end
	end

	self._amounts = {}

	return entries
end

--[[
    Puts a taken entry back, added to whatever has been queued for its
    user and board since the take, so a failed write loses nothing
--]]

function Queue.restore(self: Self, entry: Entry)
	self:add(entry.userId, entry.board, entry.amount)
end

--[[
    Queues a user's row for a board at its latest total, replacing the one
    queued before it, since the newest total is the only row worth writing
--]]

function Queue.setRow(self: Self, userId: number, board: string, total: number, window: number)
	local boards: { [string]: Row } = self._rows[userId] or {}
	boards[board] = { total = total, window = window }
	self._rows[userId] = boards
end

--[[
    Empties the queue's rows and returns one entry per user and board, so a
    row queued from here on waits for the next take
--]]

function Queue.takeRows(self: Self): { RowEntry }
	local entries: { RowEntry } = {}
	for userId: number, boards: { [string]: Row } in self._rows do
		for board: string, row: Row in boards do
			table.insert(entries, { userId = userId, board = board, total = row.total, window = row.window })
		end
	end

	self._rows = {}

	return entries
end

--[[
    Puts a taken row back unless a row for its user and board has been
    queued since, which holds a newer total
--]]

function Queue.restoreRow(self: Self, entry: RowEntry)
	local boards: { [string]: Row }? = self._rows[entry.userId]
	if boards and boards[entry.board] then
		return
	end

	self:setRow(entry.userId, entry.board, entry.total, entry.window)
end

--[[
    Deletes the row queued for one user and board
--]]

function Queue.deleteRow(self: Self, userId: number, board: string)
	drop(self._rows, userId, board)
end

--[[
    Deletes the amount and the row queued for one user and board
--]]

function Queue.delete(self: Self, userId: number, board: string)
	drop(self._amounts, userId, board)
	drop(self._rows, userId, board)
end

export type Queue = Self
type Self = typeof(setmetatable({} :: Fields, Queue))

return Queue
