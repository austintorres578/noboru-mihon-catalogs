-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/vi/truyentranhdammy (versionCode 4), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Truyen tranh dam my", "https://truyentranhdammy.site", "VIE", "TRUYENTRANHDAMMYVIE_KMD", 4)
catalog.NSFW = true
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = true,
	Chapters = "AdminAjax"
})
