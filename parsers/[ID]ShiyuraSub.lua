-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/id/shiyurasub (versionCode 1), ZeistManga template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("ShiyuraSub", "https://shiyurasub.blogspot.com", "IDN", "SHIYURASUBIDN_KZM", 1)
catalog.NSFW = false
if not ZeistManga then
	error("00_ZeistManga.lua is missing, install it from the same repository", 0)
end
ZeistManga.setup(catalog, {
	SupportsLatest = false
})
