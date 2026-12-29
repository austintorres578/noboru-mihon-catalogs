-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/es/darkroomfansub (versionCode 2), ZeistManga template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Dark Room Fansub", "https://lector-darkroomfansub.blogspot.com", "ESP", "DARKROOMFANSUBESP_KZM", 2)
catalog.NSFW = true
if not ZeistManga then
	error("00_ZeistManga.lua is missing, install it from the same repository", 0)
end
ZeistManga.setup(catalog, {
	PageSelector = "article#reader div.separator",
	SupportsLatest = false
})
