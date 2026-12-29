--[[
Makes Noboru-Mihon catalogs from Keiyoushi sites that use the Madara, MangaThemesia or ZeistManga template.

Usage:
  lua generate.lua <extensions-source folder> <list of files> <output folder> [results.tsv]

<list of files> has paths relative to the extensions-source folder, one per line:
every src/<lang>/<name>/build.gradle.kts and every .kt file under src/<lang>/<name>/src.
(`git ls-files "src/*/*/build.gradle.kts" "src/*/*/src/*.kt"` gives it.)

[results.tsv] is optional output of tester/test.lua: `file<TAB>status<TAB>note` lines.
Catalogs whose status is FAIL are left out of index.json and get no file.

Writes <output>/parsers/*.lua, <output>/parsers/index.json and <output>/REPORT.md.
]]

local source, listFile, output, resultsFile = arg[1], arg[2], arg[3], arg[4]
if not (source and listFile and output) then
	io.stderr:write("usage: lua generate.lua <extensions-source> <file list> <output> [results.tsv]\n")
	os.exit(1)
end

local SCRIPT_DIR = (arg[0]:match("^(.*)[/\\][^/\\]*$") or ".")

---Keiyoushi language -> Noboru language code and file tag
local LANGUAGES = {
	en = {"ENG", "EN"},
	es = {"ESP", "ES"},
	["es-419"] = {"ESP", "ES"},
	["pt-BR"] = {"BRA", "BR"},
	pt = {"PRT", "PT"},
	ru = {"RUS", "RU"},
	de = {"DEU", "DE"},
	fr = {"FRA", "FR"},
	id = {"IDN", "ID"},
	it = {"ITA", "IT"},
	ja = {"JAP", "JP"},
	ko = {"KOR", "KR"},
	pl = {"POL", "PL"},
	tr = {"TUR", "TR"},
	vi = {"VIE", "VI"},
	th = {"THA", "TH"},
	ar = {"ARA", "AR"},
	uk = {"UKR", "UK"},
	zh = {"CHN", "CN"},
	["zh-Hans"] = {"CHN", "CN"},
	ro = {"ROU", "RO"},
	all = {"DIF", "DF"}
}

---Overrides that change only things Noboru doesn't show (details, dates, filters, settings screen, ...)
local HARMLESS = {}
for name in ([[
chapterDateFormat chapterDatesWithoutYear parseChapterDate chapterDateSelector
mangaDetailsSelectorStatus mangaDetailsSelectorTitle mangaDetailsSelectorDescription mangaDetailsSelectorThumbnail
mangaDetailsSelectorAuthor mangaDetailsSelectorArtist mangaDetailsSelectorGenre mangaDetailsSelectorTag
altNameSelector seriesTypeSelector titleHasTypeSuffix updatingRegex parseDetails descriptionParagraphs
completedStatus ongoingStatus hiatusStatus cancelledStatus droppedStatus
genreDirectory fetchFilterData getFilterList filterGenresSelector supportsFilterFetching
orderByFilterOptions statusFilterOptions adultFilterOptions genreConditionFilterOptions
getMangaByUrl getMangasByUrl getMangaUrl getChapterUrl getHomeUrl supportsRelatedMangas getRelatedMangaList
setupPreferenceScreen supportsLatest sendViewCount supportsPostId
id versionId lang name baseUrl
]]):gmatch("%S+") do
	HARMLESS[name] = true
end

---Overrides that are read as catalog settings
local SETTINGS = {
	chapterMode = true,
	mangaSubString = true,
	filterNonMangaItems = true,
	chapterAjaxPaginatedParam = true,
	orderQueryParameter = true,
	searchQueryParameter = true,
	ajaxTemplate = true,
	pageSize = true,
	configureClient = true
}

local SUPPORTED_CHAPTER_MODES = {
	MangaPage = true,
	MangaAjax = true,
	MangaAjaxPaginated = true,
	AdminAjax = true,
	AdminAjaxGetChapters = true
}

local function readFile(path)
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local text = f:read("a")
	f:close()
	return text
end

local function writeFile(path, text)
	local f = assert(io.open(path, "wb"))
	f:write(text)
	f:close()
end

---FNV-1a hash of text as 16 hex digits (the extension manager only compares it)
local function hash(text)
	local h = 0xcbf29ce484222325
	for i = 1, #text do
		h = h ~ text:byte(i)
		h = h * 0x100000001b3
	end
	return string.format("%016x", h)
end

local function luaString(text)
	return '"' .. text:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"'
end

local function jsonString(text)
	return '"' .. text:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"'
end

---Kotlin string literal value after `name ... =` on one line
local function kotlinString(text, name)
	return text:match("override%s+[%w%s]-val%s+" .. name .. "[^\n=]*=%s*\"([^\"\n]*)\"%s*\n")
		or text:match("override%s+[%w%s]-val%s+" .. name .. "[^\n]-get%(%)%s*=%s*\"([^\"\n]*)\"%s*\n")
end

---@param list table
---@return string
local function uniqueSorted(list)
	table.sort(list)
	local unique, last = {}, nil
	for _, v in ipairs(list) do
		if v ~= last then
			unique[#unique + 1] = v
		end
		last = v
	end
	return table.concat(unique, ", ")
end

---Words in Kotlin that mean the site changes requests in ways catalogs can't
local UNSAFE_WORDS = {"addInterceptor", "answerWebShield", "answerReaderChecks", "cookieJar", "headersBuilder"}

---@return table | nil settings, string | nil reason why site isn't supported
local function readSettings(kotlin)
	local settings = {}
	local base = kotlin:match(":%s*(MadaraNoAjax)%s*%(") or kotlin:match(":%s*(Madara)%s*%(")
	if not base then
		return nil, "doesn't extend Madara directly"
	end
	settings.Ajax = base == "Madara"
	local unsupported = {}
	for line in kotlin:gmatch("override[^\n]*") do
		local name = line:match("%f[%w]va[lr]%s+([%w_]+)") or line:match("%f[%w]fun%s+[%w_%.<>]-([%w_]+)%s*%(")
		if name and not HARMLESS[name] and not SETTINGS[name] then
			unsupported[#unsupported + 1] = name
		end
	end
	if kotlin:find("archivePathFromHome") then
		unsupported[#unsupported + 1] = "archivePathFromHome"
	end
	for _, word in ipairs(UNSAFE_WORDS) do
		if kotlin:find(word, 1, true) then
			unsupported[#unsupported + 1] = word
		end
	end
	if #unsupported > 0 then
		return nil, "custom code: " .. uniqueSorted(unsupported)
	end
	if kotlin:find("override[^\n]-chapterMode") then
		local mode = kotlin:match("override[^\n]-chapterMode[^\n]-ChapterMode%.(%w+)")
		if not mode then
			return nil, "chapterMode isn't constant"
		elseif not SUPPORTED_CHAPTER_MODES[mode] then
			return nil, "chapter mode " .. mode
		end
		settings.Chapters = mode
	end
	local function stringSetting(kotlinName, luaName)
		if kotlin:find("override[^\n]-%f[%w]" .. kotlinName .. "%f[^%w]") then
			local value = kotlinString(kotlin, kotlinName)
			if not value then
				return false
			end
			settings[luaName] = value
		end
		return true
	end
	if not stringSetting("mangaSubString", "Path") then
		return nil, "mangaSubString isn't constant"
	end
	if not stringSetting("chapterAjaxPaginatedParam", "PageParam") or not stringSetting("orderQueryParameter", "OrderParam") or not stringSetting("searchQueryParameter", "SearchParam") or not stringSetting("ajaxTemplate", "Template") then
		return nil, "setting isn't constant"
	end
	if kotlin:find("override[^\n]-filterNonMangaItems") then
		local value = kotlin:match("override[^\n]-filterNonMangaItems[^\n]-=%s*(%a+)")
		if value ~= "true" and value ~= "false" then
			return nil, "filterNonMangaItems isn't constant"
		end
		settings.FilterNonManga = value == "true"
	end
	if kotlin:find("override[^\n]-pageSize") then
		local value = tonumber(kotlin:match("override[^\n]-pageSize[^\n]-=%s*(%d+)"))
		if not value then
			return nil, "pageSize isn't constant"
		end
		settings.PageSize = value
	end
	return settings
end

---MangaThemesia overrides that change only things Noboru doesn't show (details, dates, filters, settings, view counter)
local THEMESIA_HARMLESS = {}
for name in ([[
datePattern dateFormat parseChapterDate parseUpdatedOnDate mangaDetailsParse getMangaDetails parseStatus
seriesDetailsSelector seriesTitleSelector seriesArtistSelector seriesAuthorSelector seriesDescriptionSelector
seriesAltNameSelector seriesGenreSelector seriesTypeSelector seriesStatusSelector seriesThumbnailSelector
hasProjectPage projectPageString sendViewCount sendView postId
getFilterList parseGenres statusOptions typeFilterOptions orderByFilterOptions projectFilterOptions
fetchFilterData supportsFilterFetching getMangaByUrl supportsLatest supportsRelatedMangas getRelatedMangaList
id versionId lang name baseUrl
]]):gmatch("%S+") do
	THEMESIA_HARMLESS[name] = true
end

---MangaThemesia overrides that are read as catalog settings
local THEMESIA_SETTINGS = {
	mangaUrlDirectory = true,
	popularFilter = true,
	latestFilter = true,
	configureClient = true
}

---@return table | nil settings, string | nil reason why site isn't supported
local function readThemesiaSettings(kotlin)
	if kotlin:find(":%s*MangaThemesiaAlt%s*%(") then
		return nil, "series links change (MangaThemesiaAlt)"
	end
	if not kotlin:find(":%s*MangaThemesia%s*%(") then
		return nil, "doesn't extend MangaThemesia directly"
	end
	local settings = {}
	local unsupported = {}
	for line in kotlin:gmatch("override[^\n]*") do
		local name = line:match("%f[%w]va[lr]%s+([%w_]+)") or line:match("%f[%w]fun%s+[%w_%.<>]-([%w_]+)%s*%(")
		if name and not THEMESIA_HARMLESS[name] and not THEMESIA_SETTINGS[name] then
			unsupported[#unsupported + 1] = name
		end
	end
	for _, word in ipairs(UNSAFE_WORDS) do
		if kotlin:find(word, 1, true) then
			unsupported[#unsupported + 1] = word
		end
	end
	for line in kotlin:gmatch("override[^\n]-configureClient[^\n]*") do
		-- only rate limits are fine (Noboru loads one thing at a time anyway)
		if not line:find("=%s*rateLimit%s*%(") then
			unsupported[#unsupported + 1] = "configureClient"
		end
	end
	if #unsupported > 0 then
		return nil, "custom code: " .. uniqueSorted(unsupported)
	end
	if kotlin:find("override[^\n]-%f[%w]mangaUrlDirectory%f[^%w]") then
		local value = kotlinString(kotlin, "mangaUrlDirectory")
		if not value then
			return nil, "mangaUrlDirectory isn't constant"
		end
		settings.Directory = value
	end
	for kotlinName, luaName in pairs({popularFilter = "PopularOrder", latestFilter = "LatestOrder"}) do
		if kotlin:find("override[^\n]-%f[%w]" .. kotlinName .. "%f[^%w]") then
			local value = kotlin:match("override[^\n]-%f[%w]" .. kotlinName .. "%f[^%w][^\n]-OrderByFilter%(%s*\"[^\"]*\"%s*,%s*[%w_]+%s*,%s*\"([^\"]*)\"%s*%)")
			if not value then
				return nil, kotlinName .. " isn't a plain order"
			end
			settings[luaName] = value
		end
	end
	return settings
end

---ZeistManga overrides that change only things Noboru doesn't show (details, dates, filters)
local ZEIST_HARMLESS = {}
for name in ([[
mangaDetailsParse statusSelectorList authorSelectorList artisSelectorList
statusOnGoingList statusCompletedList statusHiatusList statusCancelledList statusDroppedList
getGenreList getStatusList getTypeList getLanguageList getFilterList
hasFilters hasStatusFilter hasTypeFilter hasLanguageFilter hasGenreFilter
preferChapterUpdatedDate dateFormat parseDate parseStatus
getMangaByUrl getMangasByUrl supportRelatedMangasBySearch
id versionId lang name baseUrl
]]):gmatch("%S+") do
	ZEIST_HARMLESS[name] = true
end

---ZeistManga overrides that are read as catalog settings
local ZEIST_SETTINGS = {
	supportsLatest = true,
	pageListSelector = true,
	popularMangaSelector = true,
	popularMangaSelectorTitle = true,
	popularMangaSelectorUrl = true,
	chapterCategory = true,
	includedCategories = true,
	excludedCategories = true,
	useNewChapterFeed = true,
	configureClient = true
}

---@param selector string
---@return boolean
---Checks if CSS selector uses only what 00_ZeistManga.lua understands (tags, #id, .class, [attr], [attr=value], descendants, >, ",")
local function zeistSelectorSupported(selector)
	if selector:find("[^%w%s%-_#%.>,%[%]=\"']") then
		return false
	end
	-- attribute selectors only as [name] or [name=value]
	for attr in selector:gmatch("%b[]") do
		if not (attr:match("^%[[%w_%-]+%]$") or attr:match("^%[[%w_%-]+=[\"']?[^%]\"']*[\"']?%]$")) then
			return false
		end
	end
	return not selector:gsub("%b[]", ""):find("[%[%]=\"']")
end

---@return table | nil settings, string | nil reason why site isn't supported
local function readZeistSettings(kotlin)
	if not kotlin:find(":%s*ZeistManga%s*%(") then
		return nil, "doesn't extend ZeistManga directly"
	end
	local settings = {}
	local unsupported = {}
	for line in kotlin:gmatch("override[^\n]*") do
		local name = line:match("%f[%w]va[lr]%s+([%w_]+)") or line:match("%f[%w]fun%s+[%w_%.<>]-([%w_]+)%s*%(")
		if name and not ZEIST_HARMLESS[name] and not ZEIST_SETTINGS[name] and not name:find("^mangaDetailsSelector") then
			unsupported[#unsupported + 1] = name
		end
	end
	for _, word in ipairs(UNSAFE_WORDS) do
		if kotlin:find(word, 1, true) then
			unsupported[#unsupported + 1] = word
		end
	end
	for line in kotlin:gmatch("override[^\n]-configureClient[^\n]*") do
		if not line:find("=%s*rateLimit%s*%(") then
			unsupported[#unsupported + 1] = "configureClient"
		end
	end
	if #unsupported > 0 then
		return nil, "custom code: " .. uniqueSorted(unsupported)
	end
	local function has(kotlinName)
		return kotlin:find("override[^\n]-%f[%w]" .. kotlinName .. "%f[^%w]") ~= nil
	end
	for kotlinName, luaName in pairs({pageListSelector = "PageSelector", popularMangaSelector = "PopularSelector", popularMangaSelectorTitle = "PopularTitleSelector", popularMangaSelectorUrl = "PopularUrlSelector"}) do
		if has(kotlinName) then
			local value = kotlinString(kotlin, kotlinName)
			if not value then
				return nil, kotlinName .. " isn't constant"
			elseif not zeistSelectorSupported(value) then
				return nil, "selector " .. kotlinName .. " = " .. value
			end
			settings[luaName] = value
		end
	end
	if has("chapterCategory") then
		local value = kotlinString(kotlin, "chapterCategory")
		if not value then
			return nil, "chapterCategory isn't constant"
		end
		settings.ChapterCategory = value
	end
	for kotlinName, luaName in pairs({supportsLatest = "SupportsLatest", useNewChapterFeed = "UseNewChapterFeed"}) do
		if has(kotlinName) then
			local value = kotlin:match("override[^\n]-%f[%w]" .. kotlinName .. "%f[^%w][^\n]-=%s*(%a+)%s*\n")
			if value ~= "true" and value ~= "false" then
				return nil, kotlinName .. " isn't constant"
			end
			settings[luaName] = value == "true"
		end
	end
	for kotlinName, luaName in pairs({includedCategories = "Included", excludedCategories = "Excluded"}) do
		if has(kotlinName) then
			local line = kotlin:match("override[^\n]-%f[%w]" .. kotlinName .. "%f[^%w]([^\n]*)")
			local value = line:match("=%s*(.-)%s*$")
			local items = value and value:match("^listOf%((.*)%)$")
			local extra = value and (value:match("^super%.[%w_]+%s*%+%s*(\"[^\"]*\")$") or value:match("^super%.[%w_]+%.plus%((.*)%)$"))
			local list = {}
			local text = items or extra
			if not text then
				return nil, kotlinName .. " isn't a list of texts"
			end
			local rest = text:gsub('%s*"([^"]*)"%s*,?', function(item)
				list[#list + 1] = item
				return ""
			end)
			if rest ~= "" or #list == 0 then
				return nil, kotlinName .. " isn't a list of texts"
			end
			settings[items and luaName or (luaName .. "Extra")] = list
		end
	end
	return settings
end

---Templates that have a Lua port: Keiyoushi theme name -> how catalogs are made
local THEMES = {
	madara = {
		Label = "Madara",
		File = "00_MadaraTheme.lua",
		Global = "MadaraTheme",
		Suffix = "_KMD",
		SupportName = "Madara theme (support file)",
		Read = readSettings
	},
	mangathemesia = {
		Label = "MangaThemesia",
		File = "00_MangaThemesia.lua",
		Global = "MangaThemesia",
		Suffix = "_KMT",
		SupportName = "MangaThemesia theme (support file)",
		Read = readThemesiaSettings
	},
	zeistmanga = {
		Label = "ZeistManga",
		File = "00_ZeistManga.lua",
		Global = "ZeistManga",
		Suffix = "_KZM",
		SupportName = "ZeistManga theme (support file)",
		Read = readZeistSettings
	}
}
-- new templates go last, so they never take file names or IDs of catalogs made before
local THEME_ORDER = {"madara", "mangathemesia", "zeistmanga"}

---@return table extension `{Name, Version, Warning, Sources = {{Lang, BaseUrl, Name}}}`
local function readGradle(text)
	local ext = {Sources = {}}
	local head = text:gsub("source%s*%b{}", "")
	ext.Name = head:match('%f[%w]name%s*=%s*"([^"]*)"')
	ext.Version = tonumber(head:match("versionCode%s*=%s*(%d+)")) or 0
	ext.Warning = head:match("contentWarning%s*=%s*ContentWarning%.(%a+)") or "SAFE"
	ext.Theme = head:match('theme%s*=%s*"([^"]*)"')
	for block in text:gmatch("source%s*(%b{})") do
		ext.Sources[#ext.Sources + 1] = {
			Lang = block:match('lang%s*=%s*"([^"]*)"'),
			BaseUrl = block:match('baseUrl%s*=%s*"([^"]*)"'),
			Name = block:match('name%s*=%s*"([^"]*)"')
		}
	end
	return ext
end

local function settingsCode(settings)
	local keys = {}
	for k in pairs(settings) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do
		local v = settings[k]
		if type(v) == "string" then
			v = luaString(v)
		elseif type(v) == "table" then
			local items = {}
			for i = 1, #v do
				items[i] = luaString(v[i])
			end
			v = "{" .. table.concat(items, ", ") .. "}"
		else
			v = tostring(v)
		end
		parts[#parts + 1] = "\t" .. k .. " = " .. v
	end
	return "{\n" .. table.concat(parts, ",\n") .. "\n}"
end

-- read list of files
local gradles, kotlinByDir = {}, {}
for line in io.lines(listFile) do
	line = line:gsub("\\", "/"):gsub("%s+$", "")
	local dir = line:match("^(src/[^/]+/[^/]+)/build%.gradle%.kts$")
	if dir then
		gradles[#gradles + 1] = dir
	else
		dir = line:match("^(src/[^/]+/[^/]+)/src/.+%.kt$")
		if dir then
			kotlinByDir[dir] = kotlinByDir[dir] or {}
			table.insert(kotlinByDir[dir], line)
		end
	end
end
table.sort(gradles)

local results = {}
if resultsFile then
	for line in io.lines(resultsFile) do
		local file, status, note = line:match("^([^\t]+)\t([^\t]+)\t?(.*)$")
		if file then
			results[file] = {Status = status, Note = note}
		end
	end
end

local catalogsDir = output .. "/parsers"
local made, skipped, usedFiles, usedIDs = {}, {}, {}, {}
local templates = {}
for _, key in ipairs(THEME_ORDER) do
	local theme = THEMES[key]
	local path = SCRIPT_DIR .. "/../template/" .. theme.File
	templates[key] = assert(readFile(path), "can't read " .. path)
end

-- one theme after other, so new themes never take file names or IDs of catalogs made before
for _, themeKey in ipairs(THEME_ORDER) do
	local theme = THEMES[themeKey]
	for _, dir in ipairs(gradles) do
		local ext = readGradle(readFile(source .. "/" .. dir .. "/build.gradle.kts") or "")
		if ext.Theme == themeKey then
			local kotlin = {}
			for _, path in ipairs(kotlinByDir[dir] or {}) do
				kotlin[#kotlin + 1] = readFile(source .. "/" .. path) or ""
			end
			local settings, reason = theme.Read(table.concat(kotlin, "\n"))
			for _, src in ipairs(ext.Sources) do
				local language = LANGUAGES[src.Lang or ""]
				local entry = {Dir = dir, Name = ext.Name or dir:match("[^/]+$"), Lang = src.Lang or "?", BaseUrl = src.BaseUrl, Theme = theme.Label}
				if not settings then
					entry.Reason = reason
				elseif not language then
					entry.Reason = "language " .. tostring(src.Lang) .. " has no Noboru code"
				elseif not src.BaseUrl or not src.BaseUrl:find("^https?://") then
					entry.Reason = "no constant baseUrl"
				end
				if entry.Reason then
					skipped[#skipped + 1] = entry
				else
					local plain = entry.Name:gsub("%b()", ""):gsub("[^%w]", "")
					if plain == "" then
						plain = dir:match("[^/]+$")
					end
					local file = "[" .. language[2] .. "]" .. plain .. ".lua"
					if usedFiles[file] then
						file = "[" .. language[2] .. "]" .. plain .. dir:match("[^/]+$") .. ".lua"
					end
					usedFiles[file] = true
					local id = plain:upper() .. language[1] .. theme.Suffix
					local n = 2
					while usedIDs[id] do
						id = plain:upper() .. language[1] .. n .. theme.Suffix
						n = n + 1
					end
					usedIDs[id] = true
					local name = entry.Name:gsub('"', "'")
					local version = math.max(1, ext.Version)
					local nsfw = ext.Warning == "NSFW"
					local code = {
						"-- Noboru-Mihon catalog made from keiyoushi/extensions-source (Apache License 2.0)",
						"-- Source: " .. dir .. " (versionCode " .. ext.Version .. "), " .. theme.Label .. " template",
						"-- Made by generator/generate.lua: changes here are lost when catalogs are made again",
						"local catalog = Parser:new(" .. luaString(name) .. ", " .. luaString(src.BaseUrl:gsub("/+$", "")) .. ", " .. luaString(language[1]) .. ", " .. luaString(id) .. ", " .. version .. ")",
						nsfw and "catalog.NSFW = true" or "catalog.NSFW = false",
						"if not " .. theme.Global .. " then",
						'\terror("' .. theme.File .. ' is missing, install it from the same repository", 0)',
						"end",
						theme.Global .. ".setup(catalog, " .. settingsCode(settings) .. ")",
						""
					}
					local text = table.concat(code, "\n")
					-- failed catalogs get no file, so adding the repository by its GitHub link hides them too
					-- (the workflow makes all files again before testing, so they are tested every week)
					if not (results[file] and results[file].Status == "FAIL") then
						writeFile(catalogsDir .. "/" .. file, text)
					end
					entry.File, entry.Id, entry.Version, entry.NSFW, entry.Code, entry.Hash = file, id, version, nsfw, language[1], hash(text)
					entry.Settings = settings
					made[#made + 1] = entry
				end
			end
		end
	end
end

for _, key in ipairs(THEME_ORDER) do
	writeFile(catalogsDir .. "/" .. THEMES[key].File, templates[key])
end

-- catalogs written by hand (manual folder) are copied as they are.
-- Add new ones here: Lua has no folder listing.
local MANUAL = {
	{File = "[EN]MangaHub.lua", Name = "MangaHub", Lang = "ENG", Version = 6, NSFW = false}
}
for _, m in ipairs(MANUAL) do
	m.Text = assert(readFile(SCRIPT_DIR .. "/../manual/" .. m.File), "manual/" .. m.File .. " is missing")
	writeFile(catalogsDir .. "/" .. m.File, m.Text)
end

-- index.json for the extension manager
local items = {}
for _, key in ipairs(THEME_ORDER) do
	items[#items + 1] = string.format('    {"file": %s, "name": %s, "sha": "%s"}', jsonString(THEMES[key].File), jsonString(THEMES[key].SupportName), hash(templates[key]))
end
for _, m in ipairs(MANUAL) do
	items[#items + 1] = string.format('    {"file": %s, "name": %s, "lang": "%s", "version": %d, "nsfw": %s, "sha": "%s"}', jsonString(m.File), jsonString(m.Name), m.Lang, m.Version, m.NSFW and "true" or "false", hash(m.Text))
end
local listed, failed = 0, 0
local perTheme = {}
for _, e in ipairs(made) do
	local result = results[e.File]
	local count = perTheme[e.Theme] or {Made = 0, Listed = 0, Skipped = 0}
	perTheme[e.Theme] = count
	count.Made = count.Made + 1
	if result and result.Status == "FAIL" then
		failed = failed + 1
	else
		listed = listed + 1
		count.Listed = count.Listed + 1
		items[#items + 1] = string.format('    {"file": %s, "name": %s, "lang": "%s", "version": %d, "nsfw": %s, "sha": "%s"}', jsonString(e.File), jsonString(e.Name), e.Code, e.Version, e.NSFW and "true" or "false", e.Hash)
	end
end
for _, e in ipairs(skipped) do
	local count = perTheme[e.Theme] or {Made = 0, Listed = 0, Skipped = 0}
	perTheme[e.Theme] = count
	count.Skipped = count.Skipped + 1
end
writeFile(catalogsDir .. "/index.json", '{\n  "name": "Noboru-Mihon Catalogs (Keiyoushi)",\n  "catalogs": [\n' .. table.concat(items, ",\n") .. "\n  ]\n}\n")

-- report
local report = {
	"# Catalog report",
	"",
	"Made from the Madara, MangaThemesia and ZeistManga sites of [keiyoushi/extensions-source](https://github.com/keiyoushi/extensions-source).",
	"",
	string.format("- Catalogs made: %d", #made),
	string.format("- Listed in index.json: %d", listed),
	string.format("- Left out because the last test failed: %d", failed),
	string.format("- Sites skipped (need code the Vita template doesn't have yet): %d", #skipped),
	"",
	"| Template | Catalogs made | Listed | Sites skipped |",
	"| --- | --- | --- | --- |"
}
for _, key in ipairs(THEME_ORDER) do
	local label = THEMES[key].Label
	local count = perTheme[label] or {Made = 0, Listed = 0, Skipped = 0}
	report[#report + 1] = string.format("| %s | %d | %d | %d |", label, count.Made, count.Listed, count.Skipped)
end
report[#report + 1] = ""
report[#report + 1] = "## Catalogs"
report[#report + 1] = ""
report[#report + 1] = "| File | Template | Site | Test | Note |"
report[#report + 1] = "| --- | --- | --- | --- | --- |"
for _, e in ipairs(made) do
	local result = results[e.File]
	report[#report + 1] = string.format("| `%s` | %s | %s | %s | %s |", e.File, e.Theme, e.BaseUrl, result and result.Status or "not tested", result and result.Note or "")
end
report[#report + 1] = ""
report[#report + 1] = "## Skipped sites"
report[#report + 1] = ""
report[#report + 1] = "| Keiyoushi folder | Template | Language | Reason |"
report[#report + 1] = "| --- | --- | --- | --- |"
for _, e in ipairs(skipped) do
	report[#report + 1] = string.format("| `%s` | %s | %s | %s |", e.Dir, e.Theme, e.Lang, e.Reason)
end
writeFile(output .. "/REPORT.md", table.concat(report, "\n") .. "\n")

print(string.format("made %d catalogs (%d listed, %d failed tests), skipped %d sources", #made, listed, failed, #skipped))
for _, key in ipairs(THEME_ORDER) do
	local label = THEMES[key].Label
	local count = perTheme[label] or {Made = 0, Listed = 0, Skipped = 0}
	print(string.format("  %s: made %d, listed %d, skipped %d", label, count.Made, count.Listed, count.Skipped))
end
