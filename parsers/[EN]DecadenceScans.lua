-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/en/decadencescans (versionCode 2), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Decadence Scans", "https://reader.decadencescans.com", "ENG", "DECADENCESCANSENG_KMD", 2)
catalog.NSFW = false
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = true,
	Chapters = "MangaAjax"
})
