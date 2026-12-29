---MangaThemesia theme for Noboru-Mihon catalogs.
---
---A Lua port of the MangaThemesia site template from keiyoushi/extensions-source
---(lib-multisrc/mangathemesia, Apache License 2.0; formerly WPMangaStream and WPMangaReader).
---Each generated catalog file creates its parser with `Parser:new` and then calls
---`MangaThemesia.setup(parser, settings)`.
---
---Settings (all optional):
---
---`Directory` - folder of series list on the site (`mangaUrlDirectory`, `"/manga"` by default)
---
---`PopularOrder`, `LatestOrder` - `order` values of popular and latest lists (`"popular"`, `"update"`)
---
---This file has no language tag in its name, so the extension manager treats it
---as a support file: it is installed with the first catalog and loaded before catalogs.
---It doesn't need other support files.
---Don't use `string.sub` here: Noboru replaces it with a UTF-8 version.

MangaThemesia = {Version = 2}

local find, match, gmatch, gsub, format, byte, char = string.find, string.match, string.gmatch, string.gsub, string.format, string.byte, string.char
local concat = table.concat

---Sent with images: some image hosts answer 403 to requests that don't say they are for an image
local IMAGE_HEADER = "Sec-Fetch-Dest: image"

local DEFAULTS = {
	Directory = "/manga",
	PopularOrder = "popular",
	LatestOrder = "update"
}

local BASIC_ENTITIES = {
	amp = "&",
	quot = '"',
	apos = "'",
	lt = "<",
	gt = ">",
	nbsp = " ",
	hellip = "…",
	ndash = "–",
	mdash = "—",
	lsquo = "‘",
	rsquo = "’",
	ldquo = "“",
	rdquo = "”"
}

---@param code integer
---@return string
local function codeToChar(code)
	if not code or code < 0 or code > 0x10FFFF then
		return ""
	end
	if u8c then
		return u8c(code) or ""
	elseif utf8 and utf8.char then
		return utf8.char(code)
	end
	return code < 128 and char(code) or ""
end

---@param text string
---@return string
---Decodes HTML entities
local function decodeEntities(text)
	text = gsub(text, "&#[xX](%x+);", function(hex)
		return codeToChar(tonumber(hex, 16))
	end)
	text = gsub(text, "&#(%d+);", function(dec)
		return codeToChar(tonumber(dec))
	end)
	text = gsub(text, "&(%w+);", function(name)
		local code = HTML_entities and HTML_entities[name]
		if code then
			return codeToChar(code)
		end
		return BASIC_ENTITIES[name] or ("&" .. name .. ";")
	end)
	return text
end

---@param text string
---@return string
local function trim(text)
	return (gsub(gsub(text, "^%s+", ""), "%s+$", ""))
end

---@param html string
---@return string
---Text of HTML in one line (like `Element.text()` of Jsoup)
local function inlineText(html)
	local text = gsub(html or "", "<[^>]*>", " ")
	text = decodeEntities(text)
	text = gsub(text, "%s+", " ")
	return trim(text)
end

MangaThemesia.inlineText = inlineText

---@param html string
---@return string
---Text of HTML with paragraphs and line breaks
local function blockText(html)
	local text = gsub(html or "", "[\r\n\t]+", " ")
	text = gsub(text, "<[bB][rR]%s*/?>", "\n")
	text = gsub(text, "</[pP]>", "\n\n")
	text = gsub(text, "<[^>]*>", "")
	text = decodeEntities(text)
	text = gsub(text, " +", " ")
	text = gsub(text, " *\n *", "\n")
	text = gsub(text, "\n\n\n+", "\n\n")
	return trim(text)
end

---@param name string
---@return string
---Escapes magic characters of Lua patterns
local function escapePattern(name)
	return (gsub(name, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

---@param tag string
---@param name string
---@return string | nil
---Value of attribute `name` of HTML `tag` text
local function getAttr(tag, name)
	local esc = escapePattern(name)
	-- minified pages leave out quotes (`href=https://...`)
	local value = match(tag, "%s" .. esc .. '%s*=%s*"([^"]*)"') or match(tag, "%s" .. esc .. "%s*=%s*'([^']*)'") or match(tag, "%s" .. esc .. "%s*=%s*([^%s\"'>]+)")
	if value then
		return trim(decodeEntities(value))
	end
	return nil
end

MangaThemesia.getAttr = getAttr

---@param html string
---@param tag string tag name pattern like `"div"` or `"%w+"`
---@param class string class name
---@param init integer | nil
---@return integer | nil start, integer | nil finish of opening tag
---Finds next opening tag with class `class`
local function findClass(html, tag, class, init)
	local pattern = "<" .. tag .. "%s[^>]-class%s*=%s*[\"']?[^\"'>]-%f[%w_%-]" .. escapePattern(class) .. "%f[^%w_%-][^>]*>"
	return find(html, pattern, init or 1)
end

---@param html string
---@param id string
---@return integer | nil start of opening tag with id `id`
local function findId(html, id)
	local pattern = "%sid%s*=%s*[\"']?" .. escapePattern(id) .. "[\"'%s/>]"
	local init = 1
	while true do
		local s = find(html, pattern, init)
		if not s then
			return nil
		end
		-- start of tag this attribute is in
		local tagStart
		local k = s
		while k > 0 do
			local b = byte(html, k)
			if b == 60 then -- "<"
				tagStart = k
				break
			elseif b == 62 then -- ">": attribute text is outside tag
				break
			end
			k = k - 1
		end
		if tagStart and match(html, "^<%w", tagStart) then
			return tagStart
		end
		init = s + 1
	end
end

---@param html string
---@param list table
---@return table
---Sorted unique start positions of tags in `list` (`{{tag, class}, ...}`)
local function classPositions(html, list)
	local seen, result = {}, {}
	for i = 1, #list do
		local tag, class = list[i][1], list[i][2]
		local init = 1
		while true do
			local s, e = findClass(html, tag, class, init)
			if not s then
				break
			end
			if not seen[s] then
				seen[s] = true
				result[#result + 1] = s
			end
			init = e + 1
		end
	end
	table.sort(result)
	return result
end

---@param text string
---@param i integer
---@param j integer
---@return string
---Bytes `i` to `j` of `text` (`string.sub` can't be used: Noboru makes it count UTF-8 letters)
local function slice(text, i, j)
	if j < i then
		return ""
	end
	local parts = {}
	for k = i, j, 4096 do
		parts[#parts + 1] = char(byte(text, k, math.min(j, k + 4095)))
	end
	return concat(parts)
end

MangaThemesia.slice = slice

---@param html string
---@param s integer start of opening tag
---@return integer innerEnd, integer after: last position inside element and position after its closing tag
---Finds end of element that starts at `s` by counting nested tags with same name (end of page if not closed)
local function elementEnd(html, s)
	local name = match(html, "^<(%w+)", s)
	local size = #html
	if not name then
		return size, size + 1
	end
	name = name:lower()
	local depth = 0
	local init = s
	while true do
		local ts, te, closing, tagName = find(html, "<(/?)(%w+)[^>]*>", init)
		if not ts then
			return size, size + 1
		end
		if tagName:lower() == name then
			if closing == "/" then
				depth = depth - 1
				if depth == 0 then
					return ts - 1, te + 1
				end
			elseif not match(html, "^/>", te - 1) then
				depth = depth + 1
			end
		end
		init = te + 1
	end
end

---@param html string
---@param s integer start of opening tag
---@return string, integer HTML inside element and position after it
local function elementInner(html, s)
	local _, openEnd = find(html, "^<[^>]*>", s)
	local innerEnd, after = elementEnd(html, s)
	return slice(html, (openEnd or s) + 1, innerEnd), after
end

---@param self table parser
---@param url string | nil
---@return string | nil
---Absolute link for `url` from page of site
local function absolute(self, url)
	if not url then
		return nil
	end
	url = trim(url)
	if url == "" or find(url, "^data:") or find(url, "^javascript:") or find(url, "^#") then
		return nil
	end
	if find(url, "^https?://") then
		return url
	elseif find(url, "^//") then
		return "https:" .. url
	elseif find(url, "^/") then
		return self.Themesia.Origin .. url
	end
	return self.Link .. "/" .. url
end

---@param url string
---@return string | nil
---Path of absolute link without leading and trailing slashes and query (`"manga/name"`)
local function linkPath(url)
	local path = match(url, "^https?://[^/]+/([^?#]*)") or match(url, "^/([^?#]*)")
	if not path then
		return nil
	end
	path = gsub(gsub(path, "/+$", ""), "^/+", "")
	if path == "" then
		return nil
	end
	return path
end

MangaThemesia.linkPath = linkPath

---@param self table parser
---@param tag string text of `<img ...>` tag
---@return string | nil
---Link of image (like `imgAttr` of Keiyoushi MangaThemesia)
local function imageFromTag(self, tag)
	for _, name in ipairs({"data-lazy-src", "data-src", "data-cfsrc", "src"}) do
		local link = absolute(self, getAttr(tag, name))
		if link then
			return link
		end
	end
	return nil
end

---@param text string
---@return string | nil
---Reason why site didn't give its page (`nil` if page looks normal)
local function blockReason(text)
	if text == "" then
		return "empty response"
	elseif find(text, "<title>Just a moment", 1, true) or find(text, "cf-chl-widget", 1, true) or find(text, 'id="challenge-form"', 1, true) or find(text, "Attention Required! | Cloudflare", 1, true) then
		return "Cloudflare challenge"
	elseif find(text, "imunify360", 1, true) and find(text, "webshield", 1, true) then
		return "Imunify360 WebShield"
	elseif find(text, "router.parklogic.com", 1, true) or find(text, "assets.abovedomains.com", 1, true) then
		return "domain is parked"
	end
	return nil
end

MangaThemesia.blockReason = blockReason

---@param self table parser
---@param link string
---@param referer string | nil
---@return string
---Downloads text of `link` (must be called inside catalog coroutine)
local function request(self, link, referer)
	local result = {}
	Threads.insertTask(
		result,
		{
			Type = "StringRequest",
			Link = link,
			Table = result,
			Index = "text",
			Header1 = "Referer: " .. (referer or (self.Link .. "/")),
			Header2 = "Accept-Encoding: identity"
		}
	)
	while Threads.check(result) do
		coroutine.yield(false)
	end
	return (gsub(result.text or "", "%z+$", ""))
end

---@param self table parser
---@param text string
---@param what string
---Raises error with reason if site didn't give its page
local function checkBlocked(self, text, what)
	local reason = blockReason(text)
	if reason then
		error(format("%s: %s (%s)", self.Name, reason, what), 0)
	end
end

local BASE64 = {}
do
	local letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 1, #letters do
		BASE64[byte(letters, i)] = i - 1
	end
	BASE64[byte("-")] = 62
	BASE64[byte("_")] = 63
end

---@param text string
---@return string
---Decodes base64 (characters that aren't base64 are skipped).
---No `//`: the Vita runs Lua 5.2.
local function decodeBase64(text)
	local floor = math.floor
	local out, bits, count = {}, 0, 0
	for i = 1, #text do
		local value = BASE64[byte(text, i)]
		if value then
			bits = bits * 64 + value
			count = count + 1
			if count == 4 then
				out[#out + 1] = char(floor(bits / 65536) % 256, floor(bits / 256) % 256, bits % 256)
				bits, count = 0, 0
			end
		end
	end
	if count == 3 then
		out[#out + 1] = char(floor(bits / 1024) % 256, floor(bits / 4) % 256)
	elseif count == 2 then
		out[#out + 1] = char(floor(bits / 16) % 256)
	end
	return concat(out)
end

MangaThemesia.decodeBase64 = decodeBase64

---@param self table parser
---@param page integer
---@param order string
---@param search string | nil URL encoded search text
---@return string
---Link of series list (like `searchMangaUrl` of Keiyoushi MangaThemesia)
local function listUrl(self, page, order, search)
	local cfg = self.Themesia
	local parts = {}
	if search and search ~= "" then
		parts[#parts + 1] = "title=" .. search
	end
	parts[#parts + 1] = "page=" .. page
	if order ~= "" then
		parts[#parts + 1] = "order=" .. order
	end
	return cfg.Origin .. cfg.Directory .. "/?" .. concat(parts, "&")
end

local LIST_ITEMS = {{"div", "bsx"}, {"div", "imgu"}}

---@param self table parser
---@param html string
---@param dt table
---@return integer count of added series
---Adds series of list page to `dt` (like `searchMangaParse` of Keiyoushi MangaThemesia)
local function parseList(self, html, dt)
	local starts = classPositions(html, LIST_ITEMS)
	local seen = {}
	for i = 1, #dt do
		seen[dt[i].Link] = true
	end
	local count = 0
	for i = 1, #starts do
		local s = starts[i]
		local limit = starts[i + 1] or (#html + 1)
		local a, _, tag = find(html, "(<a%s[^>]*>)", s)
		local url = a and a < limit and absolute(self, getAttr(tag, "href"))
		local path = url and linkPath(url)
		if path and not seen[path] then
			seen[path] = true
			local name = getAttr(tag, "title") or ""
			if name == "" then
				-- some lists have title only in heading of item
				local _, he = find(html, "<div[^>]-class%s*=%s*[\"']?[^\"'>]-%f[%w_%-]tt%f[^%w_%-][^>]*>", s)
				if he and he < limit then
					name = inlineText(match(html, "^(.-)</div>", he + 1) or "")
				end
			end
			local imgStart, _, imgTag = find(html, "(<img%s[^>]*>)", s)
			local cover = imgStart and imgStart < limit and imageFromTag(self, imgTag) or nil
			local image = cover and {Link = cover, Header1 = "Referer: " .. self.Link .. "/", Header2 = IMAGE_HEADER} or ""
			local manga = CreateManga(name ~= "" and name or path, path, image, self.ID, url, url)
			if manga then
				dt[#dt + 1] = manga
				count = count + 1
			end
		end
		if i % 8 == 0 then
			coroutine.yield(false)
		end
	end
	return count
end

MangaThemesia.parseList = parseList

---@param html string
---@return boolean
---Checks if list page has link to next page
local function hasNextPage(html)
	local _, pagination = findClass(html, "div", "pagination")
	if pagination and findClass(html, "%w+", "next", pagination) then
		return true
	end
	local _, hpage = findClass(html, "div", "hpage")
	return hpage ~= nil and findClass(html, "%w+", "r", hpage) ~= nil
end

---@param self table parser
---@param page integer
---@param order string
---@param search string | nil URL encoded search text
---@param dt table
---Fills `dt` with series of list
local function getList(self, page, order, search, dt)
	if search then
		-- Noboru encodes only ASCII signs: encode bytes of other letters too ("%%" becomes "%" when sent)
		search = gsub(search, "[\128-\255]", function(c)
			return format("%%%%%02X", byte(c))
		end)
	end
	local html = request(self, listUrl(self, page, order, search))
	local count = parseList(self, html, dt)
	if count == 0 and #dt == 0 then
		checkBlocked(self, html, "list")
	end
	dt.NoPages = count == 0 or not hasNextPage(html)
end

---@param self table parser
---@param manga table
---@return string
local function mangaUrl(self, manga)
	return self.Themesia.Origin .. "/" .. manga.Link .. "/"
end

---@param html string
---@return string
---Description of series page (`.desc, .entry-content[itemprop=description]`)
local function parseDescription(html)
	local s = find(html, "<div[^>]-itemprop%s*=%s*[\"']?description[^>]*>") or findClass(html, "div", "desc")
	if not s then
		return ""
	end
	return blockText(elementInner(html, s))
end

MangaThemesia.parseDescription = parseDescription

---@param item string HTML inside `<li>` of chapter list
---@return string | nil name, string | nil href
local function chapterFromItem(item)
	local a, _, tag, inner = find(item, "(<a%s[^>]*>)(.-)</a>")
	if not a then
		return nil
	end
	local href = getAttr(tag, "href")
	local name = ""
	local s = findClass(item, "%w+", "chapternum")
	if s then
		name = inlineText(elementInner(item, s))
	end
	if name == "" then
		local lch = findClass(item, "%w+", "lch")
		if lch then
			local _, _, _, lchInner = find(item, "(<a%s[^>]*>)(.-)</a>", lch)
			name = inlineText(lchInner or "")
		end
	end
	if name == "" then
		name = inlineText(inner)
	end
	return name, href
end

---@param self table parser
---@param manga table
---@param html string
---@return table chapters (newest first)
---Chapters of series page (like `chapterListParse` of Keiyoushi MangaThemesia:
---`div.bxcl li, div.cl li, #chapterlist li, ul li:has(div.chbox):has(div.eph-num)`)
local function parseChapters(self, manga, html)
	local list, seen = {}, {}
	local regions = {}
	local id = findId(html, "chapterlist")
	if id then
		regions[#regions + 1] = id
	end
	for _, s in ipairs(classPositions(html, {{"div", "bxcl"}, {"div", "cl"}})) do
		regions[#regions + 1] = s
	end
	local function add(item)
		local name, href = chapterFromItem(item)
		local url = href and absolute(self, href)
		local path = url and linkPath(url)
		if path and name ~= "" and not seen[path] then
			seen[path] = true
			list[#list + 1] = {
				Name = name,
				Link = "/" .. path,
				Pages = {},
				Manga = manga
			}
		end
	end
	for _, regionStart in ipairs(regions) do
		local _, regionEnd = elementEnd(html, regionStart)
		local init = regionStart + 1
		local n = 0
		while true do
			local li = find(html, "<li[%s>]", init)
			if not li or li >= regionEnd then
				break
			end
			local item, after = elementInner(html, li)
			add(item)
			init = after
			n = n + 1
			if n % 16 == 0 then
				coroutine.yield(false)
			end
		end
	end
	if #list == 0 then
		-- `ul li:has(div.chbox):has(div.eph-num)` outside known lists
		for _, s in ipairs(classPositions(html, {{"div", "eph-num"}})) do
			local li
			local k = s
			while true do
				local p = find(html, "<li[%s>]", k > 2000 and k - 2000 or 1)
				if not p or p > s then
					break
				end
				li = p
				k = p + 1
				local nextLi = find(html, "<li[%s>]", p + 1)
				if not nextLi or nextLi > s then
					break
				end
			end
			if li then
				add((elementInner(html, li)))
			end
		end
	end
	return list
end

MangaThemesia.parseChapters = parseChapters

---@param self table parser
---@param manga table
---@param dt table
---Fills `dt` with chapters of `manga` (oldest first) and its description
local function getChapters(self, manga, dt)
	local html = request(self, mangaUrl(self, manga))
	dt.Description = parseDescription(html)
	local list = parseChapters(self, manga, html)
	if #list == 0 then
		checkBlocked(self, html, "chapters")
	end
	for i = #list, 1, -1 do
		dt[#dt + 1] = list[i]
	end
end

---@param self table parser
---@param chapter table
---@return string
local function chapterUrl(self, chapter)
	return self.Themesia.Origin .. chapter.Link .. "/"
end

---@param self table parser
---@param html string
---@return table links of images
---Images of chapter page (like `pageListParse` of Keiyoushi MangaThemesia)
local function parsePages(self, html)
	local links = {}
	local area = findId(html, "readerarea")
	if area then
		local inner = gsub(elementInner(html, area), "<noscript.-</noscript>", "")
		for tag in gmatch(inner, "<img%s[^>]*>") do
			local link = imageFromTag(self, tag)
			if link then
				links[#links + 1] = link
			end
		end
	end
	if #links > 0 then
		return links
	end
	-- some sites load pages with script: "ts_reader.run({" in base64, or in page
	local doc = html
	local encoded = match(html, "src%s*=%s*[\"']data:text/javascript;base64,(dHNfcmVhZGVyLnJ1bih7[^\"']*)")
	if encoded then
		doc = decodeBase64(encoded)
	end
	local json = match(doc, "[\"']?images[\"']?%s*[:=]%s*(%b[])") or match(doc, "[\"']?imageUrls[\"']?%s*[:=]%s*(%b[])")
	if json then
		local ok, list = pcall(decode_json, json)
		if ok and type(list) == "table" then
			for i = 1, #list do
				if type(list[i]) == "string" then
					local link = absolute(self, list[i])
					if link then
						links[#links + 1] = link
					end
				end
			end
		end
	end
	return links
end

MangaThemesia.parsePages = parsePages

---@param self table parser
---@param chapter table
---@param dt table
---Fills `dt` with links of pages of `chapter`
local function prepareChapter(self, chapter, dt)
	local url = chapterUrl(self, chapter)
	local html = request(self, url)
	local links = parsePages(self, html)
	if #links == 0 then
		checkBlocked(self, html, "pages")
	end
	for i = 1, #links do
		-- some image hosts answer 403 unless request says it is for an image (`acceptHeaderInterceptor` of Keiyoushi)
		dt[#dt + 1] = {Link = links[i], Header1 = "Referer: " .. url, Header2 = IMAGE_HEADER}
	end
end

---@param parser table created by `Parser:new`
---@param settings table | nil
---@return table parser
---Gives MangaThemesia functions to `parser`
function MangaThemesia.setup(parser, settings)
	local cfg = {}
	for k, v in pairs(DEFAULTS) do
		cfg[k] = v
	end
	for k, v in pairs(settings or {}) do
		cfg[k] = v
	end
	parser.Link = gsub(parser.Link, "/+$", "")
	cfg.Origin = match(parser.Link, "^(https?://[^/]+)") or parser.Link
	-- "/manga" like Keiyoushi; site root is ""
	cfg.Directory = gsub(cfg.Directory, "/+$", "")
	if cfg.Directory ~= "" and not find(cfg.Directory, "^/") then
		cfg.Directory = "/" .. cfg.Directory
	end
	parser.Themesia = cfg

	function parser:getPopularManga(page, dt)
		getList(self, page, self.Themesia.PopularOrder, nil, dt)
	end

	function parser:getLatestManga(page, dt)
		getList(self, page, self.Themesia.LatestOrder, nil, dt)
	end

	function parser:getAZManga(page, dt)
		getList(self, page, "title", nil, dt)
	end

	function parser:searchManga(search, page, dt)
		getList(self, page, "", search, dt)
	end

	function parser:getChapters(manga, dt)
		getChapters(self, manga, dt)
	end

	function parser:prepareChapter(chapter, dt)
		prepareChapter(self, chapter, dt)
	end

	function parser:loadChapterPage(link, dt)
		dt.Link = link
	end

	return parser
end
