-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/pt/inkapk (versionCode 4), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Inkapk", "https://inka.noveltraduz.com", "BRA", "INKAPKBRA_KMD", 4)
catalog.NSFW = true
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = true,
	Chapters = "MangaAjax",
	Path = "obras"
})
