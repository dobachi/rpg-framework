--!strict
-- 地域の計算（純粋な関数。単体テストあり）。地域の書き方はゲームの Data/Areas
local AreaCalc = {}

export type Area = {
	Id: string,
	Name: string?,
	Center: Vector3,
	Size: Vector3,
	Spawn: Vector3?,
	Points: { [string]: Vector3 }?,
	Stage: string?, -- ここで戦うときの場所
}

-- その位置の地域（重なるときはリストの前のもの）。どこでもなければ nil
function AreaCalc.find(areas: { Area }, pos: Vector3): Area?
	for _, a in ipairs(areas) do
		local d = pos - a.Center
		local h = a.Size / 2
		if math.abs(d.X) <= h.X and math.abs(d.Y) <= h.Y and math.abs(d.Z) <= h.Z then
			return a
		end
	end
	return nil
end

-- 行き先 "Id" / "Id.地点" の位置。分からなければ nil
function AreaCalc.resolve(areas: { Area }, target: string): Vector3?
	if typeof(target) ~= "string" then
		return nil
	end
	local id, point = target:match("^([%w_]+)%.([%w_]+)$")
	id = id or target
	for _, a in ipairs(areas) do
		if a.Id == id then
			if point then
				return a.Points and a.Points[point] or nil
			end
			return a.Spawn or a.Center
		end
	end
	return nil
end

return AreaCalc
