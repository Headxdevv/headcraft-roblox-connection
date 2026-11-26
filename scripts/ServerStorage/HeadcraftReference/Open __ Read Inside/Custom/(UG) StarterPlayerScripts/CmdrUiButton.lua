local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Cmdr = require(ReplicatedStorage:WaitForChild("CmdrClient"))

-- ===== 관리자 플레이어 이름 목록 =====
-- 여기에 접속을 허용할 플레이어 이름을 마음껏 추가하세요! (대소문자 구분 안 함)
local ADMIN_USERNAMES = {
	"Player1",
	"Player2",
	"Player3",
	"Player4",
}

-- 빠르게 이름을 찾기 위한 테이블 변환
local isAdmin = false
local myName = string.lower(player.Name)

for _, name in ipairs(ADMIN_USERNAMES) do
	if string.lower(name) == myName then
		isAdmin = true
		break
	end
end

-- 관리자가 아니면 상단 버튼을 만들지 않고 스크립트 종료
if not isAdmin then 
	return 
end

-- 중복 생성 방지
local existingGui = playerGui:FindFirstChild("CmdrTopButtonGui")
if existingGui then
	existingGui:Destroy()
end

-- ===== 모바일 키보드/포커스 강제 해제 함수 =====
local function closeMobileKeyboard()
	local focused = UserInputService:GetFocusedTextBox()
	if focused then
		focused:ReleaseFocus()
	end
	GuiService.SelectedObject = nil
end

-- ===== ScreenGui 생성 =====
local gui = Instance.new("ScreenGui")
gui.Name = "CmdrTopButtonGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true -- 화면 맨 꼭대기부터 좌표 시작
gui.DisplayOrder = 999999
gui.Parent = playerGui

-- ===== TextButton 생성 (디자인 및 위치) =====
local button = Instance.new("TextButton")
button.Size = UDim2.fromOffset(44, 44) -- 원형 버튼 크기
button.Position = UDim2.new(0, 215, 0, 12) 

button.BackgroundColor3 = Color3.fromRGB(15, 23, 29)
button.BackgroundTransparency = 0.05
button.BorderSizePixel = 0

-- 텍스트 설정
button.Text = "CMDR"
button.TextColor3 = Color3.fromRGB(255, 255, 255)
button.Font = Enum.Font.BuilderSansExtraBold
button.TextSize = 16
button.Active = true
button.Visible = true
button.Parent = gui

-- 완전한 원형 설정
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(1, 0)
corner.Parent = button

-- ===== 버튼 클릭/터치 이벤트 =====
button.Activated:Connect(function()
	closeMobileKeyboard()
	Cmdr:Toggle()
end)

-- ===== 엔터(Enter) 입력 시 키보드 내리기 =====
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter then
		task.wait(0.05)
		closeMobileKeyboard()
	end
end)