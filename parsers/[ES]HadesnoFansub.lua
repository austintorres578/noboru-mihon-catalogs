-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/es/hadesnofansub (versionCode 5), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Hades no Fansub", "https://lectorhades.latamtoon.com", "ESP", "HADESNOFANSUBESP_KMD", 5)
catalog.NSFW = false
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = true,
	Chapters = "MangaAjax",
	Path = "tmo"
})
