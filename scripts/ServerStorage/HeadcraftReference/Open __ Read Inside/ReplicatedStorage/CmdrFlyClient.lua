local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local character = script.Parent
local rootPart = character:WaitForChild("HumanoidRootPart", 5)
if not rootPart then return end

local velocity = rootPart:WaitForChild("CmdrFlyVelocity", 5)
local align = rootPart:WaitForChild("CmdrFlyAlign", 5)
if not velocity or not align then return end

-- ServerScript에서 전달받은 속도값 사용 (기본값 50)
local speed = script:GetAttribute("FlySpeed") or 50

local camera = workspace.CurrentCamera

local conn = RunService.RenderStepped:Connect(function()
	if not character or not character:FindFirstChild("HumanoidRootPart") then return end

	local moveDir = Vector3.zero
	local lookCFrame = camera.CFrame

	if UserInputService:IsKeyDown(Enum.KeyCode.W) then moveDir = moveDir + lookCFrame.LookVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then moveDir = moveDir - lookCFrame.LookVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then moveDir = moveDir - lookCFrame.RightVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then moveDir = moveDir + lookCFrame.RightVector end
	if UserInputService:IsKeyDown(Enum.KeyCode.E) or UserInputService:IsKeyDown(Enum.KeyCode.Space) then moveDir = moveDir + Vector3.new(0, 1, 0) end
	if UserInputService:IsKeyDown(Enum.KeyCode.Q) then moveDir = moveDir - Vector3.new(0, 1, 0) end

	if moveDir.Magnitude > 0 then
		moveDir = moveDir.Unit
	end

	velocity.VectorVelocity = moveDir * speed
	align.CFrame = lookCFrame
end)

script.Destroying:Connect(function()
	if conn then conn:Disconnect() end
end)