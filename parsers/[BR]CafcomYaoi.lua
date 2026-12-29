-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/pt/cafecomyaoi (versionCode 3), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Café com Yaoi", "https://cafecomyaoi.com.br", "BRA", "CAFCOMYAOIBRA_KMD", 3)
catalog.NSFW = false
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = true,
	Chapters = "MangaAjax"
})
