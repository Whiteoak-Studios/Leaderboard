--[[
    A queued row is replaced by a newer one, taken apart from the amounts,
    put back after a failed write only when nothing newer was queued since,
    and dropped with the amount by delete
--]]

--!strict
local Environment = require("../../Environment")

local USER_ID: number = 1
local BOARD: string = "Daily"
local WINDOW: number = 20000
local OLDER: number = 5
local TAKEN: number = 7
local NEWER: number = 9
local AMOUNT: number = 3

--[[
    Whether the rows are one row of the total for the user and board
--]]

local function holds(rows: { any }, total: number): boolean
	local row: any = rows[1]

	return #rows == 1 and row.userId == USER_ID and row.board == BOARD and row.total == total and row.window == WINDOW
end

return function (): (boolean, string | nil)
	local queue: any = Environment.new().require("Queue").new()

	queue:setRow(USER_ID, BOARD, OLDER, WINDOW)
	queue:setRow(USER_ID, BOARD, TAKEN, WINDOW)

	local amounts: { any } = queue:take()
	local taken: { any } = queue:takeRows()
	if #amounts ~= 0 or not holds(taken, TAKEN) or #queue:takeRows() ~= 0 then
		return false, `the take held {#amounts} amounts and {#taken} rows, or left rows queued`
	end

	-- With nothing queued since, the row goes back
	queue:restoreRow(taken[1])
	if not holds(queue:takeRows(), TAKEN) then
		return false, "a row restored with nothing newer queued did not go back"
	end

	-- A newer row queued since stays
	queue:setRow(USER_ID, BOARD, NEWER, WINDOW)
	queue:restoreRow(taken[1])
	if not holds(queue:takeRows(), NEWER) then
		return false, "a restored row replaced the newer one queued since"
	end

	queue:setRow(USER_ID, BOARD, NEWER, WINDOW)
	queue:add(USER_ID, BOARD, AMOUNT)
	queue:delete(USER_ID, BOARD)
	if #queue:take() ~= 0 or #queue:takeRows() ~= 0 then
		return false, "delete left the user's row or amount queued"
	end

	return true, nil
end
