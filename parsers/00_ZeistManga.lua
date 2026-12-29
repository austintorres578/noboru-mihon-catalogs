---ZeistManga theme for Noboru-Mihon catalogs.
---
---A Lua port of the ZeistManga site template from keiyoushi/extensions-source
---(lib-multisrc/zeistmanga, Apache License 2.0). ZeistManga sites are Blogger blogs:
---lists, search and chapters come from the Blogger JSON feed, pages from the chapter post.
---Each generated catalog file creates its parser with `Parser:new` and then calls
---`ZeistManga.setup(parser, settings)`.
---
---Settings (all optional):
---
---`SupportsLatest` - `false` if site has no popular widget: popular list is the latest list (`supportsLatest`)
---
---`PopularSelector`, `PopularTitleSelector`, `PopularUrlSelector` - CSS selectors of popular widget on home page
---
---`PageSelector` - CSS selector of blocks with page images in chapter post (`pageListSelector`)
---
---`ChapterCategory` - Blogger label of chapter posts (`"Chapter"`)
---
---`Included`, `Excluded` - labels series must have / must not have; `IncludedExtra`, `ExcludedExtra` are added to defaults
---
---`UseNewChapterFeed` - chapter feed is named by `clwd.run` or `#latest` script only (`useNewChapterFeed`)
---
---CSS selectors may use tag names, `#id`, `.class`, `[attr]`, `[attr=value]`, descendant and `>` (read as descendant)
---and `,`. That is what generator lets through.
---
---This file has no language tag in its name, so the extension manager treats it
---as a support file: it is installed with the first catalog and loaded before catalogs.
---It doesn't need other support files.
---Don't use `string.sub` here: Noboru replaces it with a UTF-8 version.

ZeistManga = {Version = 2}

local find, match, gmatch, gsub, format, byte, char, lower = string.find, string.match, string.gmatch, string.gsub, string.format, string.byte, string.char, string.lower
local concat = table.concat

---Sent with images: some image hosts answer 403 to requests that don't say they are for an image
local IMAGE_HEADER = "Sec-Fetch-Dest: image"

---Series in one list page (`MAX_MANGA_RESULTS`); one more is asked to know if there is next page
local LIST_SIZE = 20
---Chapters in one feed page (`MAX_CHAPTER_RESULTS`)
local CHAPTER_PAGE = 150
---Most feed pages read for one series
local MAX_CHAPTER_PAGES = 40

local DEFAULTS = {
	SupportsLatest = true,
	PopularSelector = "div.PopularPosts div.grid > figure",
	PopularTitleSelector = "figcaption > a",
	PopularUrlSelector = "figcaption > a",
	PageSelector = "div.check-box div.separator",
	ChapterCategory = "Chapter",
	UseNewChapterFeed = false
}

local DEFAULT_INCLUDED = {"Series", "Manga", "Manhwa", "Manhua", "Doujinshi", "Web Novel (JP)", "Web Novel (KR)", "Web Novel (CN)"}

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

ZeistManga.inlineText = inlineText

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

ZeistManga.getAttr = getAttr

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

ZeistManga.slice = slice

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
	name = lower(name)
	local depth = 0
	local init = s
	while true do
		local ts, te, closing, tagName = find(html, "<(/?)(%w+)[^>]*>", init)
		if not ts then
			return size, size + 1
		end
		if lower(tagName) == name then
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

-- CSS selectors ---------------------------------------------------------------------

local VOID = {}
for name in gmatch("img br hr input meta link source area base col embed param track wbr", "%S+") do
	VOID[name] = true
end

---@param text string CSS selector
---@return table | nil alternatives: list of lists of simple selectors `{Tag, Id, Classes, Attrs}`
---Reads CSS selector (`nil` if it uses something this file doesn't know)
local function parseSelector(text)
	local alternatives = {}
	for alternative in gmatch(gsub(text, ">", " ") .. ",", "([^,]*),") do
		local parts = {}
		for compound in gmatch(alternative, "%S+") do
			local simple = {Classes = {}, Attrs = {}}
			local pos = 1
			local tag = match(compound, "^([%w%*]+)")
			if tag then
				simple.Tag = tag ~= "*" and lower(tag) or nil
				pos = #tag + 1
			end
			while pos <= #compound do
				local s, e, value = find(compound, "^#([%w_%-]+)", pos)
				if s then
					simple.Id = value
				else
					s, e, value = find(compound, "^%.([%w_%-]+)", pos)
					if s then
						simple.Classes[#simple.Classes + 1] = value
					else
						local name, attrValue
						s, e, name = find(compound, "^%[([%w_%-]+)%]", pos)
						if not s then
							s, e, name, attrValue = find(compound, "^%[([%w_%-]+)=[\"']?([^%]\"']*)[\"']?%]", pos)
						end
						if not s then
							return nil
						end
						simple.Attrs[#simple.Attrs + 1] = {name, attrValue}
					end
				end
				pos = e + 1
			end
			parts[#parts + 1] = simple
		end
		if #parts == 0 then
			return nil
		end
		alternatives[#alternatives + 1] = parts
	end
	if #alternatives == 0 then
		return nil
	end
	return alternatives
end

ZeistManga.parseSelector = parseSelector

---@param name string tag name
---@param attrs string text of tag after its name
---@param simple table
---@return boolean
local function tagMatches(name, attrs, simple)
	if simple.Tag and lower(name) ~= simple.Tag then
		return false
	end
	attrs = " " .. attrs
	if simple.Id and getAttr(attrs, "id") ~= simple.Id then
		return false
	end
	if #simple.Classes > 0 then
		local classes = " " .. gsub(getAttr(attrs, "class") or "", "%s+", " ") .. " "
		for i = 1, #simple.Classes do
			if not find(classes, " " .. simple.Classes[i] .. " ", 1, true) then
				return false
			end
		end
	end
	for i = 1, #simple.Attrs do
		local attrName, attrValue = simple.Attrs[i][1], simple.Attrs[i][2]
		if attrValue then
			if getAttr(attrs, attrName) ~= attrValue then
				return false
			end
		elseif not find(attrs .. " ", "%s" .. escapePattern(attrName) .. "[%s=/>]") then
			return false
		end
	end
	return true
end

---@param html string
---@param s integer
---@param e integer
---@param simple table
---@param out table
---Adds elements matching `simple` that start between `s` and `e` (elements inside a match aren't looked at)
local function scan(html, s, e, simple, out)
	local init = s
	while true do
		local ts, te, name, attrs = find(html, "<(%w+)([^>]*)>", init)
		if not ts or ts > e then
			return
		end
		local lname = lower(name)
		if tagMatches(name, attrs, simple) then
			if VOID[lname] or match(attrs, "/$") then
				out[#out + 1] = {S = ts, OpenEnd = te, InnerEnd = te, After = te + 1}
				init = te + 1
			else
				local innerEnd, after = elementEnd(html, ts)
				out[#out + 1] = {S = ts, OpenEnd = te, InnerEnd = innerEnd, After = after}
				init = after
			end
		elseif lname == "script" or lname == "style" then
			-- skip code: its text may have tags in strings
			local _, closeEnd = find(html, "</" .. lname .. "%s*>", te + 1)
			init = (closeEnd or te) + 1
		else
			init = te + 1
		end
	end
end

---@param html string
---@param ranges table list of `{s, e}`
---@param selector table from `parseSelector`
---@return table elements `{S, OpenEnd, InnerEnd, After}` sorted by position
---Elements of `ranges` that match `selector` (a range's own first tag counts)
local function select(html, ranges, selector)
	local found, seen = {}, {}
	for a = 1, #selector do
		local parts = selector[a]
		local current = ranges
		for p = 1, #parts do
			local out = {}
			for r = 1, #current do
				scan(html, current[r][1], current[r][2], parts[p], out)
			end
			if p < #parts then
				-- next part looks inside these elements
				current = {}
				for i = 1, #out do
					if out[i].InnerEnd > out[i].OpenEnd then
						current[#current + 1] = {out[i].OpenEnd + 1, out[i].InnerEnd}
					end
				end
			else
				current = out
			end
		end
		for i = 1, #current do
			if not seen[current[i].S] then
				seen[current[i].S] = true
				found[#found + 1] = current[i]
			end
		end
	end
	table.sort(found, function(x, y)
		return x.S < y.S
	end)
	return found
end

ZeistManga.select = select

---@param html string
---@param element table
---@return string text of opening tag
local function openTag(html, element)
	return slice(html, element.S, element.OpenEnd)
end

---@param html string
---@param element table
---@return string HTML inside element
local function innerHtml(html, element)
	return slice(html, element.OpenEnd + 1, element.InnerEnd)
end

-- links -------------------------------------------------------------------------------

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
		return self.Zeist.Origin .. url
	end
	return self.Zeist.Origin .. "/" .. url
end

---@param url string
---@return string | nil
---Path of absolute link without host and query (`"/2024/01/name.html"`, like `HttpUrl.encodedPath`)
local function linkPath(url)
	local path = match(url, "^https?://[^/]+(/[^?#]*)") or match(url, "^(/[^?#]*)")
	if not path or path == "/" then
		return nil
	end
	return path
end

ZeistManga.linkPath = linkPath

---@param text string
---@return string
---Percent-encodes everything but letters, digits and `-._~`
local function encode(text)
	return (gsub(text, "[^%w%-%._~]", function(c)
		return format("%%%02X", byte(c))
	end))
end

---@param text string
---@return string
---Undoes form encoding of search text Noboru gives (`+` and `%XX`, `%%XX`)
local function decodeSearch(text)
	text = gsub(text, "%+", " ")
	text = gsub(text, "%%%%(%x%x)", function(hex)
		return char(tonumber(hex, 16))
	end)
	text = gsub(text, "%%(%x%x)", function(hex)
		return char(tonumber(hex, 16))
	end)
	return text
end

---@param segment string
---@return boolean
---Checks if path segment is Blogger image size (`s1600`, `w600-h315-p-k-no-nu`)
local function isSize(segment)
	local rest = match(segment, "^[swh]%d+(.*)$")
	if not rest then
		return false
	end
	while rest ~= "" do
		local nextRest = match(rest, "^%-%l+%d*(.*)$")
		if not nextRest then
			return false
		end
		rest = nextRest
	end
	return true
end

---Width of covers asked from Blogger (covers are drawn at most about 220 px wide; Keiyoushi asks 600)
local COVER_SIZE = "w300"

---@param url string
---@param size string Blogger size like `"s0"` (full size) or `"w300"`
---@return string
---Link of Blogger image at `size` (other links aren't changed)
local function bloggerSize(url, size)
	if not (find(url, "^https?://[^/]+%.blogspot%.com/") or find(url, "^https?://[^/]+%.googleusercontent%.com/")) then
		return url
	end
	if find(url, "/img/a/[^/=]+$") then
		return url .. "=" .. size
	end
	local prefix, segment, rest = match(url, "^(.*/)([^/]+)(/[^/]*)$")
	if segment and isSize(segment) then
		url = prefix .. size .. rest
	end
	local head, last = match(url, "^(.*[/=])([^/=]+)$")
	if last and isSize(last) then
		url = head .. size
	end
	return url
end

---@param url string
---@return string
---Link of Blogger image at its full size (`toOriginalSize` of Keiyoushi ZeistManga)
local function originalSize(url)
	return bloggerSize(url, "s0")
end

ZeistManga.originalSize = originalSize

---@param url string
---@return integer | nil
---Size number of Blogger image link (`1600` for `/s1600/`, `0` for full size), `nil` if link names none
local function bloggerSizeNumber(url)
	local segment = match(url, "/([^/]+)/[^/]*$")
	if segment and isSize(segment) then
		return tonumber(match(segment, "^[swh](%d+)"))
	end
	local last = match(url, "=([^/=]+)$")
	if last and isSize(last) then
		return tonumber(match(last, "^[swh](%d+)"))
	end
	return nil
end

---@param url string
---@return string
---Link of Blogger cover at size that is enough for Noboru (links that already name a fitting size are kept)
local function coverSize(url)
	local size = bloggerSizeNumber(url)
	-- other small sizes are kept: Blogger may make a new copy of an image at better quality and so bigger
	if size and size >= 150 and size <= 400 then
		return url
	end
	return bloggerSize(url, COVER_SIZE)
end

ZeistManga.coverSize = coverSize

---@param url string
---@return string
---Cover link without cropping (`getThumbnail` of Keiyoushi ZeistManga, but 300 px wide instead of 600)
local function thumbnail(url)
	url = gsub(url, "/s[^/]-%-c/", "/" .. COVER_SIZE .. "/")
	local head = match(url, "^(.*)=s.+%-c$")
	if head then
		url = head .. "=" .. COVER_SIZE
	end
	return coverSize(url)
end

ZeistManga.thumbnail = thumbnail

-- requests ----------------------------------------------------------------------------

---@param text string
---@return string | nil
---Reason why site didn't give its page (`nil` if page looks normal)
local function blockReason(text)
	if text == "" then
		return "empty response"
	elseif find(text, "<title>Just a moment", 1, true) or find(text, "cf-chl-widget", 1, true) or find(text, 'id="challenge-form"', 1, true) or find(text, "Attention Required! | Cloudflare", 1, true) then
		return "Cloudflare challenge"
	elseif find(text, "router.parklogic.com", 1, true) or find(text, "assets.abovedomains.com", 1, true) then
		return "domain is parked"
	end
	return nil
end

ZeistManga.blockReason = blockReason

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

---@param self table parser
---@param link string
---@param what string
---@return table feed
---Downloads Blogger feed and reads its JSON
local function requestFeed(self, link, what)
	local text = request(self, link)
	local ok, json = pcall(decode_json, text)
	if not ok or type(json) ~= "table" then
		checkBlocked(self, text, what)
		error(format("%s: feed isn't JSON (%s)", self.Name, what), 0)
	end
	return type(json.feed) == "table" and json.feed or {}
end

---@param value any
---@return string | nil
---`$t` text of feed value
local function feedText(value)
	if type(value) == "table" and type(value["$t"]) == "string" then
		return value["$t"]
	end
	return nil
end

---@param entry table
---@return string | nil
---Link of post page of feed entry
local function entryLink(entry)
	if type(entry.link) ~= "table" then
		return nil
	end
	for i = 1, #entry.link do
		local link = entry.link[i]
		if type(link) == "table" and link.rel == "alternate" and type(link.href) == "string" then
			return link.href
		end
	end
	return nil
end

---@param entry table
---@param label string
---@return boolean
local function hasLabel(entry, label)
	if type(entry.category) ~= "table" then
		return false
	end
	for i = 1, #entry.category do
		local category = entry.category[i]
		if type(category) == "table" and category.term == label then
			return true
		end
	end
	return false
end

---@param self table parser
---@param labels string | nil feed label (`/-/label`), may have `/`
---@param kind string | nil `"default"` or `"summary"`
---@return string
---Link of feed (`apiUrl` of Keiyoushi ZeistManga)
local function apiUrl(self, labels, kind)
	local url = self.Zeist.Origin .. "/feeds/posts/" .. (kind or "summary") .. "/"
	if labels and labels ~= "" then
		local segments = {}
		for segment in gmatch(labels, "[^/]+") do
			segments[#segments + 1] = encode(segment)
		end
		url = url .. "-/" .. concat(segments, "/")
	end
	return url .. "?alt=json"
end

---@param self table parser
---@param query string | nil plain search text
---@return string
---`q` value with labels of series (`addCategoryLabels` of Keiyoushi ZeistManga)
local function categoryQuery(self, query)
	local cfg = self.Zeist
	local parts = {"{"}
	for i = 1, #cfg.IncludedList do
		parts[#parts + 1] = 'label:"' .. cfg.IncludedList[i] .. '" '
	end
	parts[#parts + 1] = "}"
	for i = 1, #cfg.ExcludedList do
		parts[#parts + 1] = '-label:"' .. trim(cfg.ExcludedList[i]) .. '" '
	end
	if query and trim(query) ~= "" then
		parts[#parts + 1] = trim(query)
	end
	return trim(concat(parts))
end

---@param self table parser
---@param feed table
---@param dt table
---Adds series of feed to `dt` (`parseSearchManga` of Keiyoushi ZeistManga)
local function addFeedSeries(self, feed, dt)
	local entries = type(feed.entry) == "table" and feed.entry or {}
	local count = 0
	for i = 1, math.min(#entries, LIST_SIZE) do
		local entry = entries[i]
		local href = type(entry) == "table" and entryLink(entry)
		local path = href and linkPath(href)
		local name = path and feedText(entry.title)
		if name and name ~= "" then
			local cover
			local thumb = entry["media$thumbnail"]
			if type(thumb) == "table" and type(thumb.url) == "string" then
				cover = thumbnail(thumb.url)
			else
				local content = feedText(entry.content)
				local tag = content and match(content, "<img%s[^>]*>")
				cover = tag and absolute(self, getAttr(tag, "src"))
				cover = cover and coverSize(cover)
			end
			local image = cover and {Link = cover, Header1 = "Referer: " .. self.Link .. "/", Header2 = IMAGE_HEADER} or ""
			local url = self.Zeist.Origin .. path
			local manga = CreateManga(decodeEntities(name), path, image, self.ID, url, url)
			if manga then
				dt[#dt + 1] = manga
				count = count + 1
			end
		end
	end
	dt.NoPages = #entries <= LIST_SIZE
	return count
end

---@param self table parser
---@param page integer
---@param query string | nil plain search text
---@param dt table
---Fills `dt` with series of latest list or search
local function getFeedList(self, page, query, dt)
	local params = {"q=" .. encode(categoryQuery(self, query))}
	if not query then
		params[#params + 1] = "orderby=published"
	end
	params[#params + 1] = "max-results=" .. (LIST_SIZE + 1)
	params[#params + 1] = "start-index=" .. (LIST_SIZE * (page - 1) + 1)
	local feed = requestFeed(self, apiUrl(self) .. "&" .. concat(params, "&"), query and "search" or "list")
	addFeedSeries(self, feed, dt)
end

---@param self table parser
---@param dt table
---Fills `dt` with series of popular widget on home page (`parsePopularManga` of Keiyoushi ZeistManga)
local function getPopular(self, dt)
	local cfg = self.Zeist
	local html = request(self, cfg.Origin .. "/")
	local items = select(html, {{1, #html}}, cfg.Popular)
	local seen = {}
	for i = 1, #items do
		local item = items[i]
		local range = {{item.S, item.InnerEnd}}
		local urlElement = select(html, range, cfg.PopularUrl)[1]
		local titleElement = select(html, range, cfg.PopularTitle)[1]
		local href = urlElement and absolute(self, getAttr(" " .. openTag(html, urlElement), "href"))
		local path = href and linkPath(href)
		if path and titleElement and not seen[path] then
			seen[path] = true
			local name = inlineText(innerHtml(html, titleElement))
			local cover
			local _, _, imgTag = find(html, "(<img%s[^>]*>)", item.S)
			if imgTag and find(html, "<img%s", item.S) <= item.InnerEnd then
				cover = absolute(self, getAttr(imgTag, "src"))
				cover = cover and coverSize(cover)
			end
			local image = cover and {Link = cover, Header1 = "Referer: " .. self.Link .. "/", Header2 = IMAGE_HEADER} or ""
			local url = cfg.Origin .. path
			local manga = CreateManga(name ~= "" and name or path, path, image, self.ID, url, url)
			if manga then
				dt[#dt + 1] = manga
			end
		end
		if i % 8 == 0 then
			coroutine.yield(false)
		end
	end
	if #dt == 0 then
		checkBlocked(self, html, "popular")
		-- widget not found: show latest series instead of empty list
		getFeedList(self, 1, nil, dt)
	end
	dt.NoPages = true
end

-- chapters ----------------------------------------------------------------------------

---@param html string
---@param id string
---@return string | nil HTML inside element with id
local function innerOfId(html, id)
	local s = findId(html, id)
	return s and (elementInner(html, s)) or nil
end

---@param html string
---@return string
---Description of series page (`#synopsis`)
local function parseDescription(html)
	local inner = innerOfId(html, "synopsis")
	if not inner then
		local s = findClass(html, "%w+", "synopsis")
		inner = s and (elementInner(html, s)) or nil
	end
	return inner and blockText(inner) or ""
end

ZeistManga.parseDescription = parseDescription

---@param html string inside element
---@return string | nil text of first script
local function firstScript(html)
	return html and match(html, "<script[^>]*>(.-)</script>") or nil
end

---@param self table parser
---@param html string series page
---@param title string name of series
---@return string | nil feed link
---Feed with chapters of series (`getChapterFeedUrl` of Keiyoushi ZeistManga)
local function chapterFeedUrl(self, html, title)
	local cfg = self.Zeist
	local clwd = innerOfId(html, "clwd")
	local clwdScript = clwd and firstScript(clwd)
	local function newFeed()
		local label
		if clwdScript then
			label = match(clwdScript, "clwd%.run%([\"'](.-)[\"']%)")
		else
			local latest = firstScript(innerOfId(html, "latest"))
			label = latest and match(latest, "label%s*=%s*'([^']+)'")
		end
		return label and apiUrl(self, decodeEntities(label)) or nil
	end
	local function oldFeed()
		local myUL = innerOfId(html, "myUL")
		local tag = myUL and match(myUL, "<script%s[^>]*>")
		local src = tag and getAttr(tag, "src")
		local path = src and match(src, "^([^?]+)%?")
		if not path then
			return nil
		end
		path = gsub(path, "/feeds/posts/default", "/feeds/posts/summary")
		return (find(path, "^https?://") and path or (cfg.Origin .. path)) .. "?alt=json"
	end
	if cfg.UseNewChapterFeed then
		return newFeed()
	end
	if not clwdScript then
		local link = oldFeed() or newFeed()
		if link then
			return link
		end
	end
	local feed = clwdScript and match(clwdScript, "clwd%.run%([\"'](.-)[\"']%)")
	feed = feed and decodeEntities(feed) or title
	return apiUrl(self, cfg.ChapterCategory .. "/" .. feed)
end

---@param url string
---@param params table
---@return string
---Link with query values set (old values of same names removed)
local function setParams(url, params)
	for name in pairs(params) do
		local esc = escapePattern(name)
		url = gsub(url, "([?&])" .. esc .. "=[^&]*&?", "%1")
	end
	url = gsub(url, "[?&]$", "")
	local names = {}
	for name in pairs(params) do
		names[#names + 1] = name
	end
	table.sort(names)
	for i = 1, #names do
		url = url .. (find(url, "?", 1, true) and "&" or "?") .. names[i] .. "=" .. params[names[i]]
	end
	return url
end

---@param self table parser
---@param manga table
---@param dt table
---Fills `dt` with chapters of `manga` (oldest first) and its description
local function getChapters(self, manga, dt)
	local cfg = self.Zeist
	local html = request(self, cfg.Origin .. manga.Link)
	dt.Description = parseDescription(html)
	local feedUrl = chapterFeedUrl(self, html, manga.Name)
	if not feedUrl then
		checkBlocked(self, html, "chapters")
		error(format("%s: chapter feed not found", self.Name), 0)
	end
	local entries = {}
	for _ = 1, MAX_CHAPTER_PAGES do
		local params = {["start-index"] = #entries + 1, ["max-results"] = CHAPTER_PAGE}
		if not find(feedUrl, "[?&]orderby=") then
			params.orderby = "published"
		end
		local feed = requestFeed(self, setParams(feedUrl, params), "chapters")
		local list = type(feed.entry) == "table" and feed.entry or {}
		for i = 1, #list do
			entries[#entries + 1] = list[i]
		end
		local total = tonumber(feedText(feed["openSearch$totalResults"]) or "") or 0
		if #list == 0 or #entries >= total then
			break
		end
	end
	local chapters, seen = {}, {}
	for i = 1, #entries do
		local entry = entries[i]
		if type(entry) == "table" and hasLabel(entry, cfg.ChapterCategory) then
			local href = entryLink(entry)
			local path = href and linkPath(href)
			local name = feedText(entry.title)
			if path and name and not seen[path] then
				seen[path] = true
				chapters[#chapters + 1] = {
					Name = decodeEntities(name),
					Link = path,
					Pages = {},
					Manga = manga
				}
			end
		end
	end
	-- feed is newest first
	for i = #chapters, 1, -1 do
		dt[#dt + 1] = chapters[i]
	end
end

-- pages -------------------------------------------------------------------------------

---Post body of chapter (images are read from it when `PageSelector` finds nothing)
local POST_BODY = parseSelector("div.check-box")

---@param self table parser
---@param html string
---@return table links of images
---Images of chapter post (`pageListParse` of Keiyoushi ZeistManga)
local function parsePages(self, html)
	local links = {}
	local blocks = select(html, {{1, #html}}, self.Zeist.Pages)
	if #blocks == 0 then
		-- some posts have images in post body without blocks the selector names
		blocks = select(html, {{1, #html}}, POST_BODY)
	end
	for i = 1, #blocks do
		local block = blocks[i]
		local part = slice(html, block.S, block.InnerEnd)
		for tag in gmatch(part, "<[iI][mM][gG]%s[^>]*>") do
			local link = absolute(self, getAttr(tag, "src"))
			if link then
				links[#links + 1] = originalSize(link)
			end
		end
	end
	return links
end

ZeistManga.parsePages = parsePages

---@param self table parser
---@param chapter table
---@param dt table
---Fills `dt` with links of pages of `chapter`
local function prepareChapter(self, chapter, dt)
	local url = self.Zeist.Origin .. chapter.Link
	local html = request(self, url)
	local links = parsePages(self, html)
	if #links == 0 then
		checkBlocked(self, html, "pages")
	end
	for i = 1, #links do
		dt[#dt + 1] = {Link = links[i], Header1 = "Referer: " .. url, Header2 = IMAGE_HEADER}
	end
end

---@param list table | nil
---@param extra table | nil
---@return table
local function joinLists(list, extra)
	local result = {}
	for _, v in ipairs(list or {}) do
		result[#result + 1] = v
	end
	for _, v in ipairs(extra or {}) do
		result[#result + 1] = v
	end
	return result
end

---@param parser table created by `Parser:new`
---@param settings table | nil
---@return table parser
---Gives ZeistManga functions to `parser`
function ZeistManga.setup(parser, settings)
	local cfg = {}
	for k, v in pairs(DEFAULTS) do
		cfg[k] = v
	end
	for k, v in pairs(settings or {}) do
		cfg[k] = v
	end
	parser.Link = gsub(parser.Link, "/+$", "")
	cfg.Origin = match(parser.Link, "^(https?://[^/]+)") or parser.Link
	cfg.Popular = assert(parseSelector(cfg.PopularSelector), "bad PopularSelector")
	cfg.PopularTitle = assert(parseSelector(cfg.PopularTitleSelector), "bad PopularTitleSelector")
	cfg.PopularUrl = assert(parseSelector(cfg.PopularUrlSelector), "bad PopularUrlSelector")
	cfg.Pages = assert(parseSelector(cfg.PageSelector), "bad PageSelector")
	cfg.IncludedList = joinLists(cfg.Included or DEFAULT_INCLUDED, cfg.IncludedExtra)
	cfg.ExcludedList = joinLists(cfg.Excluded or {"Anime", "Novel", "Novela", cfg.ChapterCategory}, cfg.ExcludedExtra)
	parser.Zeist = cfg

	function parser:getPopularManga(page, dt)
		if self.Zeist.SupportsLatest then
			if page > 1 then
				dt.NoPages = true
				return
			end
			getPopular(self, dt)
		else
			getFeedList(self, page, nil, dt)
		end
	end

	function parser:getLatestManga(page, dt)
		getFeedList(self, page, nil, dt)
	end

	function parser:searchManga(search, page, dt)
		getFeedList(self, page, decodeSearch(search or ""), dt)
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
