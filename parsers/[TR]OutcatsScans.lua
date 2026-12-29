-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/tr/outcatsscans (versionCode 1), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Outcats Scans", "https://outcatscans.net", "TUR", "OUTCATSSCANSTUR_KMD", 1)
catalog.NSFW = true
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = false
})
