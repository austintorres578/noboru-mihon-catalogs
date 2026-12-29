--[[
Tests catalogs on a PC against the real sites, the way Noboru would use them.

Usage:
  lua test.lua <catalogs folder> <results.tsv> [shard] [shards] [file]

Set NOBORU_TEST_COVERS=N to also download the first N covers and note their average size.

Needs `curl` in PATH. Requests are made like on the Vita (same user agent and
headers, `%%` in links and form data becomes `%`). Writes one line per catalog:
`file<TAB>PASS|PARTIAL|FAIL<TAB>note`. With [file] only that catalog is tested.

PASS    - popular list, chapters, pages and the first image work
PARTIAL - list works, but chapters, pages or image don't
FAIL    - popular list doesn't work (site blocked, moved or changed)
]]

local catalogsDir, resultsPath = arg[1], arg[2]
local shard, shards, only = tonumber(arg[3]) or 1, tonumber(arg[4]) or 1, arg[5]
if not (catalogsDir and resultsPath) then
	io.stderr:write("usage: lua test.lua <catalogs> <results.tsv> [shard] [shards] [file]\n")
	os.exit(1)
end

local IS_WINDOWS = package.config:sub(1, 1) == "\\"
local TEMP = (os.getenv("TEMP") or os.getenv("TMPDIR") or "/tmp"):gsub("[/\\]$", "") .. (IS_WINDOWS and "\\" or "/") .. "noboru-test-" .. shard .. "-"
local USERAGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/58.0.3029.110 Safari/537.36"
local VERBOSE = os.getenv("NOBORU_TEST_VERBOSE") == "1"
---With NOBORU_TEST_COVERS=N the first N covers of popular list are downloaded and their average size noted
local COVER_SAMPLE = tonumber(os.getenv("NOBORU_TEST_COVERS") or "") or 0

-- Noboru globals used by catalogs ------------------------------------------------

POST_METHOD, GET_METHOD = "POST", "GET"
XWWW = "application/x-www-form-urlencoded"
LAUNCHED = false

u8c = utf8.char

local rawSub = string.sub
local function bytes(s, i, j)
	return rawSub(s, i, j)
end

local parsers = {}
Parser = {}
function Parser:new(Name, Link, Lang, ID, Version)
	local p = {Name = Name, Link = Link, Lang = Lang, ID = ID, Version = Version or 0, Disabled = false}
	setmetatable(p, self)
	self.__index = self
	parsers[#parsers + 1] = p
	return p
end

function CreateManga(Name, Link, ImageLink, ParserID, RawLink, BrowserLink)
	if Name and Link and ImageLink and ParserID then
		return {Name = Name, Link = Link, ImageLink = ImageLink, ParserID = ParserID, RawLink = RawLink or "", BrowserLink = BrowserLink, Data = {}}
	end
	return nil
end

local scriptDir = arg[0]:match("^(.*)[/\\][^/\\]*$") or "."
local jsonPath = os.getenv("NOBORU_JSON") or (scriptDir .. "/json.lua")
local JSON = dofile(jsonPath)
---Like decode_json of Noboru utils.lua (JSON.lua needs byte string.sub)
function decode_json(text)
	local sub = string.sub
	string.sub = rawSub
	local ok, result = pcall(JSON.decode, JSON, text)
	string.sub = sub
	if not ok then
		error(result, 0)
	end
	return result
end

local function configString(text)
	return '"' .. text:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

local function readAll(path)
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local text = f:read("a")
	f:close()
	return text
end

local requestCount = 0

---Makes request like Network.requestStringAsync of Noboru
local function curl(task, binary)
	requestCount = requestCount + 1
	local link = task.Link
	if type(link) == "table" then
		for k, v in pairs(link) do
			if k ~= "Link" then
				task[k] = task[k] or v
			end
		end
		link = link.Link
	end
	-- same changes as Threads task in net.lua, then format string of native code makes "%%" into "%"
	link = link:match("^(.-)%s*$"):gsub("([^%%])%%([^%%])", "%1%%%%%2"):gsub(" ", "%%%%20"):gsub("([^%%])%%$", "%1%%%%"):gsub("^%%([^%%])", "%%%%%1")
	link = link:gsub("%%%%", "%%")
	local config = {
		"silent",
		"show-error",
		"location",
		"max-time = 40",
		"connect-timeout = 15",
		"user-agent = " .. configString(USERAGENT),
		"url = " .. configString(link),
		"output = " .. configString(TEMP .. "body"),
		'write-out = "%{http_code}"'
	}
	for i = 1, 4 do
		local h = task["Header" .. i]
		if h and h ~= "" then
			config[#config + 1] = "header = " .. configString(h)
		end
	end
	if task.HttpMethod == POST_METHOD then
		local post = (task.PostData or ""):gsub("%%%%", "%%")
		local f = assert(io.open(TEMP .. "post", "wb"))
		f:write(post)
		f:close()
		config[#config + 1] = "data-binary = " .. configString("@" .. TEMP .. "post")
		config[#config + 1] = "header = " .. configString("Content-Type: " .. (task.ContentType or XWWW))
	end
	local f = assert(io.open(TEMP .. "config", "wb"))
	f:write(table.concat(config, "\n"), "\n")
	f:close()
	os.remove(TEMP .. "body")
	local p = io.popen('curl -K "' .. TEMP .. 'config"')
	local code = p:read("a")
	p:close()
	local body = readAll(TEMP .. "body") or ""
	if VERBOSE then
		io.stderr:write(string.format("  %s %s -> %s, %d bytes\n", task.HttpMethod or "GET", link, code, #body))
	end
	return body, tonumber(code) or 0
end

Threads = {}
function Threads.insertTask(key, task)
	local body, code = curl(task)
	-- Noboru gives no text when request fails
	if code >= 200 and code < 400 then
		task.Table[task.Index] = body
	elseif code >= 400 and #body > 0 then
		-- like the Vita, error pages still come as text
		task.Table[task.Index] = body
	end
end
Threads.addTask = Threads.insertTask
function Threads.check()
	return false
end

-- string.sub works with UTF-8 characters in Noboru, so catalogs must not use it
string.sub = function()
	error("catalog used string.sub, which works differently on Noboru", 2)
end

-- helpers --------------------------------------------------------------------------

local function run(f, ...)
	local co = coroutine.create(f)
	local ok, err = coroutine.resume(co, ...)
	while ok and coroutine.status(co) ~= "dead" do
		ok, err = coroutine.resume(co)
	end
	if not ok then
		return false, tostring(err)
	end
	return true
end

---Search text like ParserManager.getMangaListAsync gives it
local function encodeSearch(data)
	return (data:gsub("%%", "%%%%25"):gsub("!", "%%%%21"):gsub("#", "%%%%23"):gsub("%$", "%%%%24"):gsub("&", "%%%%26"):gsub("'", "%%%%27"):gsub("%(", "%%%%28"):gsub("%)", "%%%%29"):gsub("%*", "%%%%2A"):gsub("%+", "%%%%2B"):gsub(",", "%%%%2C"):gsub("%.", "%%%%2E"):gsub("/", "%%%%2F"):gsub(" ", "%+"))
end

local function imageType(body)
	if bytes(body, 1, 3) == "\255\216\255" then
		return "jpg"
	elseif bytes(body, 1, 8) == "\137PNG\r\n\26\n" then
		return "png"
	elseif bytes(body, 1, 4) == "GIF8" then
		return "gif"
	elseif bytes(body, 1, 4) == "RIFF" and bytes(body, 9, 12) == "WEBP" then
		return "webp"
	elseif bytes(body, 5, 8) == "ftyp" then
		return "avif"
	elseif bytes(body, 1, 2) == "BM" then
		return "bmp"
	end
	return nil
end

local function short(text)
	text = tostring(text or ""):gsub("[\t\r\n]+", " ")
	text = text:gsub("^.-:%d+: ", "")
	if #text > 140 then
		text = bytes(text, 1, 140) .. "..."
	end
	return text
end

local function testCatalog(file)
	parsers = {}
	local ok, err = pcall(dofile, catalogsDir .. "/" .. file)
	if not ok then
		return "FAIL", "can't load: " .. short(err)
	end
	local p = parsers[1]
	if not p then
		return "FAIL", "no Parser:new"
	end
	local notes = {}
	local popular = {}
	ok, err = run(function()
		p:getPopularManga(1, popular)
	end)
	if not ok or #popular == 0 then
		return "FAIL", "popular: " .. (ok and "no series" or short(err))
	end
	notes[#notes + 1] = "popular " .. #popular .. (popular.NoPages and " (last page)" or "")
	local latest = {}
	ok, err = run(function()
		p:getLatestManga(1, latest)
	end)
	notes[#notes + 1] = ok and ("latest " .. #latest) or ("latest error " .. short(err))
	local word = popular[1].Name:match("%a%a%a%a+") or popular[1].Name:match("%S+")
	if word then
		local found = {}
		ok, err = run(function()
			p:searchManga(encodeSearch(word), 1, found)
		end)
		notes[#notes + 1] = ok and ("search '" .. word .. "' " .. #found) or ("search error " .. short(err))
	end
	local covers = 0
	for i = 1, #popular do
		if type(popular[i].ImageLink) == "table" then
			covers = covers + 1
		end
	end
	notes[#notes + 1] = "covers " .. covers .. "/" .. #popular
	if COVER_SAMPLE > 0 then
		-- downloads first covers to see how big they are (they are loaded one at a time on the Vita)
		local total, tried, good = 0, 0, 0
		for i = 1, #popular do
			if tried >= COVER_SAMPLE then
				break
			end
			local image = popular[i].ImageLink
			if type(image) == "table" then
				tried = tried + 1
				local body = curl({Link = image.Link, Header1 = image.Header1, Header2 = image.Header2})
				if imageType(body) then
					good = good + 1
					total = total + #body
				end
			end
		end
		if tried > 0 then
			notes[#notes + 1] = string.format("cover avg %dKB (%d/%d images)", good > 0 and math.floor(total / good / 1024 + 0.5) or 0, good, tried)
		end
	end
	local chapters, manga
	for i = 1, math.min(3, #popular) do
		manga = popular[i]
		chapters = {}
		ok, err = run(function()
			p:getChapters(manga, chapters)
		end)
		if ok and #chapters > 0 then
			break
		end
	end
	if not ok or #chapters == 0 then
		notes[#notes + 1] = "chapters: " .. (ok and "none" or short(err))
		return "PARTIAL", table.concat(notes, ", ")
	end
	notes[#notes + 1] = "chapters " .. #chapters .. (chapters.Description and chapters.Description ~= "" and " +description" or "")
	local pages
	for i = #chapters, math.max(1, #chapters - 2), -1 do
		pages = {}
		local chapter = chapters[i]
		ok, err = run(function()
			p:prepareChapter(chapter, pages)
		end)
		if ok and #pages > 0 then
			break
		end
	end
	if not ok or #pages == 0 then
		notes[#notes + 1] = "pages: " .. (ok and "none" or short(err))
		return "PARTIAL", table.concat(notes, ", ")
	end
	notes[#notes + 1] = "pages " .. #pages
	local page = pages[1]
	local loaded = {}
	ok, err = run(function()
		p:loadChapterPage(page, loaded)
	end)
	local link = loaded.Link
	local task = type(link) == "table" and {Link = link.Link, Header1 = link.Header1, Header2 = link.Header2} or {Link = link}
	local body, code = curl(task)
	local kind = imageType(body)
	if not kind then
		notes[#notes + 1] = "image: HTTP " .. code .. ", not an image"
		return "PARTIAL", table.concat(notes, ", ")
	end
	notes[#notes + 1] = "image " .. kind
	if kind == "avif" then
		return "PARTIAL", table.concat(notes, ", ")
	end
	return "PASS", table.concat(notes, ", ")
end

-- main -------------------------------------------------------------------------------

local files = {}
if only then
	files[1] = only
else
	local index = readAll(catalogsDir .. "/index.json") or ""
	-- every catalog file in folder: index.json may leave failed ones out, so list is read from files
	local listCommand = IS_WINDOWS and ('dir /b "' .. catalogsDir:gsub("/", "\\") .. '"') or ('ls -1 "' .. catalogsDir .. '"')
	local p = io.popen(listCommand)
	for name in p:lines() do
		if name:find("^%[.-%].+%.lua$") then
			files[#files + 1] = name
		end
	end
	p:close()
	table.sort(files)
	local _ = index
end

-- support files (templates) first, like the extension manager loads them
do
	local listCommand = IS_WINDOWS and ('dir /b "' .. catalogsDir:gsub("/", "\\") .. '"') or ('ls -1 "' .. catalogsDir .. '"')
	local p = io.popen(listCommand)
	local support = {}
	for name in p:lines() do
		if name:find("^00_.+%.lua$") then
			support[#support + 1] = name
		end
	end
	p:close()
	table.sort(support)
	assert(#support > 0, "no support files (00_*.lua) in " .. catalogsDir)
	for _, name in ipairs(support) do
		local ok, err = pcall(dofile, catalogsDir .. "/" .. name)
		assert(ok, name .. ": " .. tostring(err))
	end
end

local out = assert(io.open(resultsPath, "wb"))
local counted = 0
for i, file in ipairs(files) do
	if only or (i - 1) % shards == shard - 1 then
		local started = os.time()
		requestCount = 0
		local ok, status, note = pcall(testCatalog, file)
		if not ok then
			status, note = "FAIL", "tester error: " .. short(status)
		end
		note = string.format("%s (%d requests, %ds)", note, requestCount, os.time() - started)
		out:write(file, "\t", status, "\t", note, "\n")
		out:flush()
		counted = counted + 1
		io.stderr:write(string.format("[%d/%d] %-40s %s %s\n", shard, shards, file, status, note))
	end
end
out:close()
for _, name in ipairs({"body", "post", "config"}) do
	os.remove(TEMP .. name)
end
