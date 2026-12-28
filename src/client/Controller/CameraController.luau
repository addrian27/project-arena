--!strict
-- Phase 1 camera: forces a first-person view. The default third-person
-- camera put the character between the player and the viewmodel (playtest
-- feedback: "my character appears in front of the weapon"), which made the
-- weapon read as detached from the player. This pins the camera to the
-- character and hides the player's own body so the viewmodel reads as the
-- held weapon.
--
-- Safety: the server raycast excludes the shooter's whole character, so
-- hiding parts and the camera-inside-body setup cannot cause self-hits.
-- To review movement from outside again, drop this module from Main.client
-- (movement and combat are view-agnostic).

local Players = game:GetService("Players")

local CameraController = {}

local player = Players.LocalPlayer

local function hideCharacter(character: Model)
	for _, item in ipairs(character:GetDescendants()) do
		if item:IsA("BasePart") then
			item.Transparency = 1
		end
	end
end

function CameraController.start()
	player.CharacterAdded:Connect(function(character: Model)
		hideCharacter(character)
	end)
	if player.Character then
		hideCharacter(player.Character)
	end

	-- Zoom 0 pins the camera to the character (first-person). Min/max are
	-- both 0 so the mouse wheel cannot zoom back out.
	player.CameraMinZoomDistance = 0
	player.CameraMaxZoomDistance = 0
end

return CameraController
