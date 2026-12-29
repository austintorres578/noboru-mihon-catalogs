-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/es/kazokuden (versionCode 0), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Kazoku Den", "https://www.kazokuden.com", "ESP", "KAZOKUDENESP_KMD", 1)
catalog.NSFW = false
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = false,
	Chapters = "MangaAjax"
})
