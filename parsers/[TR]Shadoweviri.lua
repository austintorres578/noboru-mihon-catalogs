-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/tr/shadowceviri (versionCode 1), ZeistManga template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Shadow Çeviri", "https://shadowceviri.blogspot.com", "TUR", "SHADOWEVIRITUR_KZM", 1)
catalog.NSFW = false
if not ZeistManga then
	error("00_ZeistManga.lua is missing, install it from the same repository", 0)
end
ZeistManga.setup(catalog, {
	ChapterCategory = "Chapter",
	PageSelector = "div.separator",
	PopularSelector = ".PopularPosts article",
	PopularTitleSelector = ".post-title a",
	PopularUrlSelector = ".item-thumbnail > a"
})
