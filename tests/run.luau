--!strict
-- Headless test entry point: lune run tests/run.luau
-- On failure the script raises, which makes lune exit non-zero (verified),
-- so CI blocks on regressions. No lune stdlib dependency (lune 0.11 removed
-- the @lune/* aliases, and the tests need none of it).

local Harness = require("./harness")

require("./EloSpec")
require("./RateLimiterSpec")
require("./GrantsSpec")
require("./WeaponsSpec")
require("./RanksSpec")
require("./ModesSpec")
require("./ContractSpec")
require("./MovementSpec")
require("./DamageSpec")
require("./ArenaSpec")
require("./MatchStateSpec")
require("./ProfileSpec")
require("./RewardsSpec")
require("./QueueCoreSpec")
require("./PlacesSpec")
require("./TeleportPayloadSpec")

local ok = Harness.run()
if not ok then
	error("Test failures detected", 0)
end
