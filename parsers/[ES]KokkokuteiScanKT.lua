-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/es/kokkokuteiscankt (versionCode 0), ZeistManga template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Kokkokutei Scan KT", "https://kokkokuteisukyankt.blogspot.com", "ESP", "KOKKOKUTEISCANKTESP_KZM", 1)
catalog.NSFW = false
if not ZeistManga then
	error("00_ZeistManga.lua is missing, install it from the same repository", 0)
end
ZeistManga.setup(catalog, {
	ExcludedExtra = {"LN"},
	PageSelector = "article#reader div.separator",
	SupportsLatest = false
})
