-- Lib/AreaCalc（地域）の単体テスト
return function(t)
	local AreaCalc = require(game:GetService("ReplicatedStorage").RPG.Lib.AreaCalc)
	local expect = t.expect

	local areas = {
		{ Id = "Small", Center = Vector3.new(0, 0, 0), Size = Vector3.new(10, 10, 10), Spawn = Vector3.new(1, 2, 3) },
		{
			Id = "Big",
			Center = Vector3.new(0, 0, 0),
			Size = Vector3.new(100, 100, 100),
			Points = { Gate = Vector3.new(40, 0, 0) },
		},
	}

	-- 重なるときは前のもの。範囲の外は nil
	t.test("find uses the first matching area", function()
		expect.equal(AreaCalc.find(areas, Vector3.new(1, 1, 1)).Id, "Small")
		expect.equal(AreaCalc.find(areas, Vector3.new(30, 0, 0)).Id, "Big")
		expect.equal(AreaCalc.find(areas, Vector3.new(300, 0, 0)), nil)
	end)

	-- 行き先: "Id" は Spawn（無ければ中心）、"Id.地点" は Points
	t.test("resolve targets", function()
		expect.equal(AreaCalc.resolve(areas, "Small"), Vector3.new(1, 2, 3))
		expect.equal(AreaCalc.resolve(areas, "Big"), Vector3.new(0, 0, 0))
		expect.equal(AreaCalc.resolve(areas, "Big.Gate"), Vector3.new(40, 0, 0))
		expect.equal(AreaCalc.resolve(areas, "Big.Nope"), nil)
		expect.equal(AreaCalc.resolve(areas, "Nope"), nil)
	end)
end
