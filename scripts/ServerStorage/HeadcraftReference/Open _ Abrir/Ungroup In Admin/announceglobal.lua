return {
	Name = "announceglobal",
	Aliases = {"aglobal", "globalmsg"},
	Description = "Muestra un mensaje simple arriba en el centro de la pantalla de todos.",
	Group = "DefaultAdmin",
	Args = {
		{
			Type = "string",
			Name = "message",
			Description = "El mensaje que aparecerá en pantalla.",
		},
	},
}
