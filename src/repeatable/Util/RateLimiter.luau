--!strict
-- Token-bucket rate limiter with an injected clock, so behavior is fully
-- deterministic under test (server passes os.clock(); tests pass fake times).

local RateLimiter = {}

export type Bucket = {
	tokens: number,
	capacity: number,
	refillPerSecond: number,
	lastRefill: number,
}

function RateLimiter.new(capacity: number, refillPerSecond: number, now: number?): Bucket
	return {
		tokens = capacity,
		capacity = capacity,
		refillPerSecond = refillPerSecond,
		lastRefill = now or 0,
	}
end

function RateLimiter.refill(bucket: Bucket, now: number): ()
	local elapsed = math.max(0, now - bucket.lastRefill)
	bucket.tokens = math.min(bucket.capacity, bucket.tokens + elapsed * bucket.refillPerSecond)
	bucket.lastRefill = now
end

-- Consumes `amount` tokens (default 1). Returns true if allowed.
function RateLimiter.tryConsume(bucket: Bucket, now: number, amount: number?): boolean
	local cost = amount or 1
	RateLimiter.refill(bucket, now)
	if bucket.tokens >= cost then
		bucket.tokens -= cost
		return true
	end
	return false
end

return RateLimiter
