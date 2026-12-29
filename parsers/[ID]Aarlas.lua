-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)
-- Source: src/id/aarlas (versionCode 3), ZeistManga template
-- Made by generator/generate.lua: changes here are lost when catalogs are made again
local catalog = Parser:new("Aarlas", "https://www.arlas.online", "IDN", "AARLASIDN_KZM", 3)
catalog.NSFW = false
if not ZeistManga then
	error("00_ZeistManga.lua is missing, install it from the same repository", 0)
end
ZeistManga.setup(catalog, {

})
