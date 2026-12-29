-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/th/doujinxh (versionCode 0), Madara template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Doujinx-H", "https://doujinx-h.com", "THA", "DOUJINXHTHA_KMD", 1)
catalog.NSFW = true
if not MadaraTheme then
	error("00_MadaraTheme.lua is missing, install it from the same repository", 0)
end
MadaraTheme.setup(catalog, {
	Ajax = true,
	Chapters = "MangaAjax",
	Path = "doujin"
})
