--!strict
-- Client entry point (LocalScript): starts the camera, movement, and weapon
-- systems. Repeatable modules are required through ReplicatedStorage (Rojo
-- maps src/client -> StarterPlayerScripts, so relative requires cannot
-- cross the source-tree boundary).

local scripts = script.Parent

local MovementController = require(scripts:WaitForChild("Controller"):WaitForChild("MovementController"))
local CameraController = require(scripts:WaitForChild("Controller"):WaitForChild("CameraController"))
local WeaponClient = require(scripts:WaitForChild("Weapons"):WaitForChild("WeaponClient"))
local MatchHud = require(scripts:WaitForChild("Hud"):WaitForChild("MatchHud"))
local ResultsScreen = require(scripts:WaitForChild("Hud"):WaitForChild("ResultsScreen"))
local QueuePanel = require(scripts:WaitForChild("Hud"):WaitForChild("QueuePanel"))

CameraController.start()
MovementController.start()
WeaponClient.start()
MatchHud.start()
ResultsScreen.start()
QueuePanel.start()
