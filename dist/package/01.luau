--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local old = ServerStorage:FindFirstChild("_HeadcraftPackageStaging")
if old then old:Destroy() end
local staging = Instance.new("Folder")
staging.Name = "_HeadcraftPackageStaging"
staging.Parent = ServerStorage
return "Staging angelegt"
