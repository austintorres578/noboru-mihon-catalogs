-- Noboru-Mihon catalog for mangahub.io, written by hand (not made by generator/generate.lua)
-- Same ID as MangaHub of Creckeryop/NOBORU-parsers, so manga in library keep working.
-- MangaHub's chapter page lists only first 6 pictures (rest is loaded by JavaScript),
-- so the catalog finds the last picture by asking the image server for 16 bytes of page N.
local MangaHub = Parser:new("MangaHub", "https://mangahub.io", "ENG", "MANGAHUBEN", 6)
MangaHub.NSFW = false

local GENRES = {
	"All Genres", "Action", "Adventure", "Comedy", "Adult", "Drama", "Historical", "Martial arts", "Romance", "Ecchi",
	"Supernatural", "Webtoons", "Manhwa", "Fantasy", "Harem", "Shounen", "Manhua", "Mature", "Seinen", "Sports",
	"School life", "Smut", "Mystery", "Psychological", "Shounen ai", "Slice of life", "Shoujo ai", "Cooking", "Horror",
	"Tragedy", "Doujinshi", "Sci fi", "Yuri", "Yaoi", "Shoujo", "Gender bender", "Josei", "Mecha", "Medical", "One shot",
	"Magic", "4-Koma", "Music", "Webtoon", "Isekai", "Game", "Award Winning", "Oneshot", "Demons", "Parody", "Vampire",
	"Military", "Police", "Super Power", "Food", "Kids", "Magical Girls", "Space", "Wuxia", "Superhero", "Thriller",
	"Crime", "Philosophical"
}
MangaHub.Filters = {{Name = "Genre", Type = "radio", Tags = GENRES}}

---Genre name -> part of search link ("Martial arts" -> "martial-arts", "All Genres" -> "all")
local function genreKey(name)
	if not name or name == "All Genres" then
		return "all"
	end
	return (name:lower():gsub("%s+", "-"))
end

local ENTITIES = {amp = "&", quot = '"', apos = "'", lt = "<", gt = ">", nbsp = " "}

local function decode(text)
	text = text:gsub("&#[xX](%x+);", function(hex)
		local code = tonumber(hex, 16)
		return code and code < 128 and string.char(code) or (code and u8c and u8c(code)) or ""
	end)
	text = text:gsub("&#(%d+);", function(dec)
		local code = tonumber(dec)
		return code and code < 128 and string.char(code) or (code and u8c and u8c(code)) or ""
	end)
	return (text:gsub("&(%a+);", function(name) return ENTITIES[name] or ("&" .. name .. ";") end))
end

---Gives text of `link` (`header` is optional extra header line)
local function request(link, header)
	local t = {}
	Threads.insertTask(t, {Type = "StringRequest", Link = link, Table = t, Index = "text", Header1 = header})
	while Threads.check(t) do
		coroutine.yield(false)
	end
	return t.text or ""
end

function MangaHub:getManga(link, list)
	local html = request(link)
	local found = false
	for mangaLink, cover, name in html:gmatch('media%-left"><a href="([^"]-/manga/[^"]-)"><img[^>]-src="([^"]-)" alt="([^"]-)"') do
		local manga = CreateManga(decode(name), mangaLink, cover, self.ID, mangaLink)
		if manga then
			list[#list + 1] = manga
			found = true
		end
		coroutine.yield(false)
	end
	if not found then
		list.NoPages = true
	end
end

function MangaHub:getPopularManga(page, list)
	self:getManga(self.Link .. (page == 1 and "/popular" or "/popular/page/" .. page), list)
end

function MangaHub:getLatestManga(page, list)
	self:getManga(self.Link .. (page == 1 and "/updates" or "/updates/page/" .. page), list)
end

function MangaHub:searchManga(search, page, list, tags)
	local genre = genreKey(tags and tags["Genre"])
	self:getManga(string.format("%s/search?q=%s&page=%s&order=POPULAR&genre=%s", self.Link, search, page, genre), list)
end

function MangaHub:getChapters(manga, list)
	local html = request(manga.Link)
	local description = html:match('<p class="ZyMp7">([^<]-)</p>')
	if description then
		list.Description = decode(description):gsub("\n+", "\n")
	end
	local chapters = {}
	for link, body in html:gmatch('<a href="([^"]-/chapter/[^"]-)" class="_3pfyN"[^>]*>(.-)</a>') do
		local name = body:gsub("<small[^>]->.-</small>", ""):gsub("<[^>]->", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
		chapters[#chapters + 1] = {Name = decode(name), Link = link, Pages = {}, Manga = manga}
	end
	-- site lists newest chapter first
	for i = #chapters, 1, -1 do
		list[#list + 1] = chapters[i]
	end
end

local SHOWN_PAGES = 6 -- pictures MangaHub puts in chapter page
local MAX_PAGES = 400

---Checks if picture is on image server: 16 first bytes of it are asked, picture starts with its format mark
local function pictureExists(link)
	local head = request(link, "Range: bytes=0-15")
	return head:find("^\255\216") ~= nil or head:find("^\137PNG") ~= nil or head:find("^RIFF") ~= nil or head:find("^GIF8") ~= nil
end

---Finds number of last picture after `known` (picture `known` exists)
local function findLastPage(base, ext, known)
	local function exists(n)
		return pictureExists(base .. n .. ext)
	end
	if not exists(known + 1) then
		return known
	end
	-- double until missing picture is found, then halve the gap
	local good, bad = known + 1, nil
	local step = known
	while not bad do
		local n = math.min(good + step, MAX_PAGES + 1)
		if n > MAX_PAGES or not exists(n) then
			bad = n
		else
			good = n
			step = step * 2
		end
	end
	while bad - good > 1 do
		local middle = math.floor((good + bad) / 2)
		if exists(middle) then
			good = middle
		else
			bad = middle
		end
	end
	return good
end

function MangaHub:prepareChapter(chapter, pages)
	local html = request(chapter.Link)
	for link in html:gmatch('<img src="([^"]+)"[^>]-data%-reader%-page="%d+"') do
		-- "%" is doubled like in original catalog (links are used in gsub replacements)
		pages[#pages + 1] = link:gsub("%%", "%%%%")
	end
	local count = #pages
	if count < SHOWN_PAGES then
		return
	end
	-- ".../berserk/1/6.jpg": pages after 6 have same address with other number
	local base, number, ext = pages[count]:match("^(.-/)(%d+)(%.%a+)$")
	number = tonumber(number)
	if not base or number ~= count then
		return
	end
	local last = findLastPage(base, ext, count)
	for n = count + 1, last do
		pages[#pages + 1] = base .. n .. ext
	end
end

function MangaHub:loadChapterPage(link, table)
	table.Link = link
end
