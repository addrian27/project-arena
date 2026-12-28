--!strict
local Harness = require("./harness")
local RateLimiter = require("../src/repeatable/Util/RateLimiter")

Harness.test("burst: capacity limits instant consumption", function()
	local bucket = RateLimiter.new(3, 1, 0)
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0))
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0))
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0))
	Harness.assertFalse(RateLimiter.tryConsume(bucket, 0), "4th instant shot must be blocked")
end)

Harness.test("refill: tokens regenerate over time", function()
	local bucket = RateLimiter.new(1, 1, 0)
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0))
	Harness.assertFalse(RateLimiter.tryConsume(bucket, 0.5))
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 1))
end)

Harness.test("refill: tokens never exceed capacity", function()
	local bucket = RateLimiter.new(2, 1, 0)
	-- Drain the bucket.
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0))
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0))
	-- Idle long enough to refill far beyond capacity; only `capacity`
	-- consecutive consumes may succeed.
	local successes = 0
	for _ = 1, 10 do
		if RateLimiter.tryConsume(bucket, 100) then
			successes += 1
		end
	end
	Harness.assertEquals(successes, 2, "refill must be capped at capacity")
end)

Harness.test("consume: partial amounts", function()
	local bucket = RateLimiter.new(10, 0, 0)
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0, 7))
	Harness.assertTrue(RateLimiter.tryConsume(bucket, 0, 3))
	Harness.assertFalse(RateLimiter.tryConsume(bucket, 0, 1))
end)

return {}
