--!strict
-- Minimal TestEZ-style harness so game logic runs headless under lune
-- (no Roblox mocking needed). Specs register with Harness.test and the
-- runner executes everything; any error counts as a failure.

local Harness = {}

type TestFn = () -> ()

local tests: { { name: string, fn: TestFn } } = {}

function Harness.test(name: string, fn: TestFn)
	table.insert(tests, { name = name, fn = fn })
end

function Harness.assertEquals(actual, expected, message: string?)
	if actual ~= expected then
		error(("%s: expected %s, got %s"):format(message or "assertEquals", tostring(expected), tostring(actual)), 2)
	end
end

function Harness.assertNear(actual: number, expected: number, epsilon: number, message: string?)
	if math.abs(actual - expected) > epsilon then
		error(
			("%s: expected ~%s (+/-%s), got %s"):format(
				message or "assertNear",
				tostring(expected),
				tostring(epsilon),
				tostring(actual)
			),
			2
		)
	end
end

function Harness.assertTrue(value: boolean, message: string?)
	if not value then
		error(message or "expected true", 2)
	end
end

function Harness.assertFalse(value: boolean, message: string?)
	if value then
		error(message or "expected false", 2)
	end
end

function Harness.run(): boolean
	local passed, failed = 0, 0
	local failedNames: { string } = {}
	for _, t in ipairs(tests) do
		local ok, err = pcall(t.fn)
		if ok then
			passed += 1
			print(("PASS  %s"):format(t.name))
		else
			failed += 1
			table.insert(failedNames, t.name)
			print(("FAIL  %s\n      %s"):format(t.name, tostring(err)))
		end
	end
	print(("\n%d passed, %d failed"):format(passed, failed))
	if failed > 0 then
		print("Failed tests:\n  " .. table.concat(failedNames, "\n  "))
	end
	return failed == 0
end

return Harness
