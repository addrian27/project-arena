--!strict
-- Movement tuning + pure state helpers for the Phase 1 controller.
-- Pure Luau (no Roblox types) so slide/sprint timing is headless-testable;
-- the Roblox-side controller consumes these constants and helpers.

local Movement = {}

-- Speeds (studs/s)
Movement.WalkSpeed = 16
Movement.SprintSpeed = 24
Movement.SlideSpeed = 36

-- Slide timing (seconds)
Movement.SlideDuration = 0.55 -- total slide time
Movement.SlideHopWindow = 0.2 -- jumping within this window after slide start = slide-hop
Movement.SlideCooldown = 0.35 -- must wait this long after a slide before sliding again

export type MovementState = "Walk" | "Sprint" | "Slide" | "Air"

-- Target ground speed for a state. "Air" keeps the caller's current speed,
-- so it returns nil and lets the controller decide.
function Movement.speedFor(state: MovementState): number?
	if state == "Walk" then
		return Movement.WalkSpeed
	elseif state == "Sprint" then
		return Movement.SprintSpeed
	elseif state == "Slide" then
		return Movement.SlideSpeed
	end
	return nil
end

-- True when a jump input at `slideElapsed` seconds into a slide produces a slide-hop.
function Movement.isSlideHop(slideElapsed: number): boolean
	return slideElapsed >= 0 and slideElapsed <= Movement.SlideHopWindow
end

-- True while the slide itself is still running.
function Movement.isSlideActive(slideElapsed: number): boolean
	return slideElapsed >= 0 and slideElapsed < Movement.SlideDuration
end

-- True when a new slide may start (cooldown fully elapsed).
function Movement.canStartSlide(cooldownRemaining: number): boolean
	return cooldownRemaining <= 0
end

return Movement
