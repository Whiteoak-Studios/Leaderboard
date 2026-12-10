--[[
    A stand-in for a game's per-player data: each loaded player's table of
    board totals, and the totals function an object reads that table through
--]]

--!strict
export type Data = { [number]: { [string]: any } }

return function (userIds: { number }): (Data, (userId: number) -> { [string]: any }?)
	local data: Data = {}
	for _, userId: number in userIds do
		data[userId] = {}
	end

	return data, function (userId: number): { [string]: any }?
		return data[userId]
	end
end
