-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/es/rakuentranslations (versionCode 0), MangaThemesia template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Rakuen Translations", "https://rakuentranslations.com", "ESP", "RAKUENTRANSLATIONSESP_KMT", 1)
catalog.NSFW = false
if not MangaThemesia then
	error("00_MangaThemesia.lua is missing, install it from the same repository", 0)
end
MangaThemesia.setup(catalog, {

})
