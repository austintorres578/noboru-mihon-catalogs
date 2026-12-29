-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/id/lepoytl (versionCode 3), ZeistManga template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("LepoyTL", "https://www.lepoytl.my.id", "IDN", "LEPOYTLIDN_KZM", 3)
catalog.NSFW = false
if not ZeistManga then
	error("00_ZeistManga.lua is missing, install it from the same repository", 0)
end
ZeistManga.setup(catalog, {
	PageSelector = "#reader",
	PopularSelector = "div.PopularPosts div.grid > article",
	PopularTitleSelector = "h3 > a",
	PopularUrlSelector = "h3 > a"
})
