--!nonstrict
-- Zentrale, bewusst kleine Design-Sprache für die Headcraft-Oberfläche.
local Theme = {}

Theme.Colors = {
	Background = Color3.fromRGB(14, 16, 20),
	Surface = Color3.fromRGB(22, 25, 32),
	SurfaceRaised = Color3.fromRGB(29, 33, 41),
	Border = Color3.fromRGB(42, 47, 58),
	Text = Color3.fromRGB(230, 232, 236),
	TextSecondary = Color3.fromRGB(154, 161, 173),
	Accent = Color3.fromRGB(91, 140, 255),
	Success = Color3.fromRGB(63, 185, 80),
	Warning = Color3.fromRGB(210, 153, 34),
	Error = Color3.fromRGB(248, 81, 73),
}
Theme.Spacing = { XS = 4, S = 8, M = 12, L = 16, XL = 24 }
Theme.Radius = { Small = 6, Medium = 10 }
Theme.TextSize = { Small = 12, Body = 14, Subheading = 16, Heading = 20, Title = 24 }
Theme.Font = Font.fromEnum(Enum.Font.GothamMedium)
Theme.FontBold = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold, Enum.FontStyle.Normal)

function Theme.corner(radius)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius or Theme.Radius.Small)
	return corner
end

function Theme.stroke(color, transparency, thickness)
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or Theme.Colors.Border
	stroke.Transparency = transparency == nil and 0 or transparency
	stroke.Thickness = thickness or 1
	return stroke
end

function Theme.padding(amount)
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, amount)
	padding.PaddingBottom = UDim.new(0, amount)
	padding.PaddingLeft = UDim.new(0, amount)
	padding.PaddingRight = UDim.new(0, amount)
	return padding
end

return Theme
