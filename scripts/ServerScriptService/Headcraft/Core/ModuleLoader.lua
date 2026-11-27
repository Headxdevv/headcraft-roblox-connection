--!strict
local root = script.Parent.Parent
local FOLDERS = { "Core", "Backend", "Commands", "Moderation", "AntiCheat", "Premium" }
local MAX_DEPENDENCIES = 32

local ModuleLoader = { _loaded = false, _order = {} }

local function fail(framework, name: string, message: string)
	framework:SetServiceStatus(name, "Failed")
	framework.Log:Error("ModuleLoader", message, { service = name })
end

local function isDisabled(framework, service: any, group: string): boolean
	if service.Disabled == true then
		return true
	end
	local servicesConfig = framework.Config and framework.Config.Services
	if type(servicesConfig) == "table" and servicesConfig[service.Name] == false then
		return true
	end
	if group == "AntiCheat" then
		local antiCheat = framework.Config and framework.Config.AntiCheat
		if type(antiCheat) == "table" and antiCheat.Enabled == false then
			return true
		end
	end
	return false
end

local function collectNodes(framework): { [string]: any }
	local nodes: { [string]: any } = {}

	for _, folderName in FOLDERS do
		local folder = root:FindFirstChild(folderName)
		if not folder or not folder:IsA("Folder") then
			framework.Log:Debug("ModuleLoader", "Ordner nicht vorhanden – wird übersprungen", { folder = folderName })
			continue
		end

		for _, child in folder:GetChildren() do
			if not child:IsA("ModuleScript") then
				continue
			end
			if folderName == "Core" and (child.Name == "Framework" or child.Name == "ModuleLoader") then
				continue
			end

			local ok, service = pcall(require, child)
			if not ok then
				fail(framework, child.Name, "Service konnte nicht geladen werden: " .. tostring(service))
				continue
			end
			if type(service) ~= "table" or type(service.Name) ~= "string" or service.Name == "" or type(service.Init) ~= "function" then
				framework.Log:Debug("ModuleLoader", "Kein Service – wird übersprungen", { module = child.Name })
				continue
			end
			if service.Name ~= child.Name then
				fail(framework, child.Name, "Service-Name entspricht nicht dem Dateinamen: " .. tostring(service.Name))
				continue
			end
			if nodes[service.Name] then
				fail(framework, service.Name, "Doppelter Service-Name")
				continue
			end

			local dependencies: { string } = {}
			if type(service.Dependencies) == "table" then
				for _, dependency in service.Dependencies do
					if type(dependency) == "string" and dependency ~= "" then
						if #dependencies >= MAX_DEPENDENCIES then
							framework.Log:Warn("ModuleLoader", "Zu viele Abhängigkeiten – weitere ignoriert", { service = service.Name })
							break
						end
						table.insert(dependencies, dependency)
					else
						framework.Log:Warn("ModuleLoader", "Ungültige Abhängigkeit ignoriert", { service = service.Name })
					end
				end
			end

			if isDisabled(framework, service, folderName) then
				framework:SetServiceStatus(service.Name, "Disabled")
				framework.Log:Info("ModuleLoader", "Service ist deaktiviert", { service = service.Name })
				continue
			end

			nodes[service.Name] = {
				name = service.Name,
				service = service,
				dependencies = dependencies,
				group = folderName,
			}
		end
	end

	return nodes
end

local function topologicalOrder(framework, nodes: { [string]: any }): { string }
	local visiting: { [string]: boolean } = {}
	local visited: { [string]: boolean } = {}
	local cycleNodes: { [string]: boolean } = {}
	local order: { string } = {}

	local function visit(name: string, stack: { string })
		if visited[name] then
			return
		end
		if visiting[name] then
			local cycle: { string } = {}
			local started = false
			for _, entry in stack do
				if entry == name then
					started = true
				end
				if started then
					table.insert(cycle, entry)
				end
			end
			table.insert(cycle, name)
			for _, entry in cycle do
				cycleNodes[entry] = true
			end
			framework.Log:Error("ModuleLoader", "Abhängigkeitszyklus erkannt: " .. table.concat(cycle, " -> "))
			return
		end

		visiting[name] = true
		table.insert(stack, name)

		local dependencies: { string } = {}
		for _, dependency in nodes[name].dependencies do
			if nodes[dependency] then
				table.insert(dependencies, dependency)
			else
				framework.Log:Debug("ModuleLoader", "Optionale Abhängigkeit nicht vorhanden", { service = name, dependency = dependency })
			end
		end
		table.sort(dependencies)
		for _, dependency in dependencies do
			visit(dependency, stack)
		end

		table.remove(stack)
		visiting[name] = nil
		visited[name] = true
		table.insert(order, name)
	end

	local names: { string } = {}
	for name in nodes do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		visit(name, {})
	end

	local result: { string } = {}
	for _, name in order do
		if not cycleNodes[name] then
			table.insert(result, name)
		end
	end
	for name in cycleNodes do
		fail(framework, name, "Service wurde wegen eines Abhängigkeitszyklus nicht gestartet")
	end
	return result
end

function ModuleLoader:Load(framework: any): { string }
	if self._loaded then
		framework.Log:Warn("ModuleLoader", "Load wurde mehrfach aufgerufen – zweiter Aufruf ignoriert.")
		return table.clone(self._order)
	end
	self._loaded = true

	local nodes = collectNodes(framework)
	local order = topologicalOrder(framework, nodes)
	self._order = order

	for _, name in order do
		local node = nodes[name]
		local ok, result = pcall(node.service.Init, node.service, framework)
		if not ok or result == false then
			local reason = if ok then "Init lieferte false" else tostring(result)
			fail(framework, name, "Init fehlgeschlagen: " .. reason)
		else
			framework:RegisterService(name, node.service, node.group)
			framework:SetServiceStatus(name, "Ok")
		end
	end

	for _, name in order do
		if framework:GetStatus()[name] == "Ok" then
			local node = nodes[name]
			if type(node.service.Start) == "function" then
				task.spawn(function()
					local ok, err = pcall(node.service.Start, node.service)
					if not ok then
						fail(framework, name, "Start fehlgeschlagen: " .. tostring(err))
					end
				end)
			end
		end
	end

	framework.Log:Info("ModuleLoader", "Services initialisiert", { count = #order })
	return table.clone(order)
end

function ModuleLoader:GetOrder(): { string }
	return table.clone(self._order)
end

return ModuleLoader
