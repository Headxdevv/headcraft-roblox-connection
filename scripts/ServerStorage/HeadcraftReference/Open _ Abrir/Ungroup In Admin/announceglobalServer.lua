local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local function showGlobalMessage(targetPlayer, messageText)
	local playerGui = targetPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then return end

	-- Evita que se dupliquen mensajes viejos en pantalla
	local oldGui = playerGui:FindFirstChild("GlobalAnnounceGui")
	if oldGui then oldGui:Destroy() end

	-- Crear el ScreenGui principal
	local gui = Instance.new("ScreenGui")
	gui.Name = "GlobalAnnounceGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 1000 -- Prioridad alta para que se lea sobre cualquier GUI

	-- Crear la etiqueta de texto arriba en el centro
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(0.8, 0, 0, 50) -- Ancho largo, alto de 50 pixeles
	label.Position = UDim2.new(0.5, 0, 0.05, 0) -- Centrado horizontalmente, a un 5% del borde superior
	label.AnchorPoint = Vector2.new(0.5, 0) -- Punto de anclaje en el centro para el alineamiento perfecto
	label.BackgroundTransparency = 1 -- Fondo invisible para que sea solo el texto limpio
	label.Text = messageText
	label.TextColor3 = Color3.fromRGB(255, 255, 255) -- Texto Blanco
	label.TextSize = 28 -- Tamaño de letra grande y legible
	label.Font = Enum.Font.GothamBold -- Fuente moderna y gruesa
	label.TextTransparency = 1 -- Empezamos invisible para la animación
	label.TextWrapped = true
	label.Parent = gui

	-- Añadir sombra o borde negro al texto para que sea legible en cualquier mapa
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(0, 0, 0) -- Contorno negro
	stroke.Thickness = 2.5
	stroke.Transparency = 1 -- Empezamos invisible
	stroke.Parent = label

	gui.Parent = playerGui

	-- Animación: Aparece -> Se queda 4 segundos -> Desaparece
	task.spawn(function()
		local tweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

		-- Fade In (Aparece)
		TweenService:Create(label, tweenInfo, {TextTransparency = 0}):Play()
		TweenService:Create(stroke, tweenInfo, {Transparency = 0}):Play()

		task.wait(4) -- Tiempo que el mensaje se queda arriba en el centro de la pantalla

		-- Fade Out (Se desvanece)
		local fadeOut = TweenService:Create(label, tweenInfo, {TextTransparency = 1})
		TweenService:Create(stroke, tweenInfo, {Transparency = 1}):Play()
		fadeOut:Play()

		fadeOut.Completed:Wait()
		gui:Destroy() -- Borra el objeto por completo al terminar
	end)
end

return function (context, message)
	if not message or message == "" then
		return "Escribe un mensaje para anunciar globalmente."
	end

	-- Envía el texto arriba al centro de cada jugador en el servidor
	for _, player in ipairs(Players:GetPlayers()) do
		showGlobalMessage(player, message)
	end

	return ("Mensaje global enviado correctamente.")
end
