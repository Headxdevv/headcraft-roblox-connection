return function (_, players, speed)
	for _, player in pairs(players) do
		if player.Character then
			local Character = player.Character
			local Hum: Humanoid = Character:WaitForChild("Humanoid")
			Hum.WalkSpeed = speed
		end
	end

	return ("Changed %d players speed."):format(#players)
end
