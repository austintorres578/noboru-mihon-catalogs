-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/id/komikmu (versionCode 0), MangaThemesia template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Komikmu", "https://komikmu.top", "IDN", "KOMIKMUIDN_KMT", 1)
catalog.NSFW = true
if not MangaThemesia then
	error("00_MangaThemesia.lua is missing, install it from the same repository", 0)
end
MangaThemesia.setup(catalog, {
	Directory = "/komik"
})
