--!strict
-- Client entry point (LocalScript): starts the movement + weapon systems.
-- Repeatable modules are required through ReplicatedStorage (Rojo maps
-- src/client -> StarterPlayerScripts, so relative requires cannot cross
-- the source-tree boundary).

local scripts = script.Parent

local MovementController = require(scripts:WaitForChild("Controller"):WaitForChild("MovementController"))
local WeaponClient = require(scripts:WaitForChild("Weapons"):WaitForChild("WeaponClient"))

MovementController.start()
WeaponClient.start()
