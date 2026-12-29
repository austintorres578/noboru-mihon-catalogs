-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/th/ntrmanga (versionCode 1), MangaThemesia template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("NTR-Manga", "https://www.ntr-manga.net", "THA", "NTRMANGATHA_KMT", 1)
catalog.NSFW = true
if not MangaThemesia then
	error("00_MangaThemesia.lua is missing, install it from the same repository", 0)
end
MangaThemesia.setup(catalog, {

})
