---Madara theme for Noboru-Mihon catalogs.
---
---A Lua port of the Madara site template from keiyoushi/extensions-source
---(lib-multisrc/madara, Apache License 2.0). Each generated catalog file creates
---its parser with `Parser:new` and then calls `MadaraTheme.setup(parser, settings)`.
---
---Settings (all optional):
---
---`Ajax` - lists come from `wp-admin/admin-ajax.php` (`true`, Keiyoushi `Madara`)
---or from archive pages (`false`, Keiyoushi `MadaraNoAjax`)
---
---`Chapters` - `"MangaPage"`, `"MangaAjax"`, `"MangaAjaxPaginated"`, `"AdminAjax"` or `"AdminAjaxGetChapters"`
---
---`Path` - folder of series on the site (`mangaSubString`, `"manga"` by default)
---
---`FilterNonManga` - hide novels in ajax lists (`true` by default)
---
---`PageParam` - query parameter of paginated chapter lists (`"t"` by default)
---
---`OrderParam`, `SearchParam` - query parameters of archive pages (`"m_orderby"`, `"s"`)
---
---`Template`, `PageSize` - ajax list template and size
---
---This file has no language tag in its name, so the extension manager treats it
---as a support file: it is installed with the first catalog and loaded before catalogs.
---Don't use `string.sub` here: Noboru replaces it with a UTF-8 version.

MadaraTheme = {Version = 2}

local find, match, gmatch, gsub, format = string.find, string.match, string.gmatch, string.gsub, string.format
local concat = table.concat

local DEFAULTS = {
	Ajax = true,
	Chapters = "MangaPage",
	Path = "manga",
	FilterNonManga = true,
	PageParam = "t",
	OrderParam = "m_orderby",
	SearchParam = "s",
	Template = "madara-core/content/content-archive",
	PageSize = 25
}

---Form data of chapter list requests that need none: Keiyoushi sends an empty form, but
---a field that sites ignore is safer for the Vita network library than an empty POST body
local AJAX_PLACEHOLDER = "noboru=1"

---Pages of paginated chapter lists read at most (keeps broken sites from looping)
local MAX_CHAPTER_PAGES = 60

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
	return code < 128 and string.char(code) or ""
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

MadaraTheme.decodeEntities = decodeEntities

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

MadaraTheme.inlineText = inlineText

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

MadaraTheme.blockText = blockText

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

MadaraTheme.getAttr = getAttr

---@param html string
---@param tag string tag name pattern like `"div"` or `"%w+"`
---@param class string class name
---@param init integer | nil
---@return integer | nil start, integer | nil finish of opening tag
---Finds next opening tag with class `class`
local function findClass(html, tag, class, init)
	-- quotes are optional: minified pages write `class=item-summary`
	local pattern = "<" .. tag .. "%s[^>]-class%s*=%s*[\"']?[^\"'>]-%f[%w_%-]" .. escapePattern(class) .. "%f[^%w_%-][^>]*>"
	return find(html, pattern, init or 1)
end

MadaraTheme.findClass = findClass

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
		return self.Madara.Origin .. url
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

MadaraTheme.linkPath = linkPath

---Covers are drawn 180 px wide in lists (about 220 px in Details), so smaller copies are enough
local COVER_MIN_WIDTH = 180

---@param srcset string
---@return string | nil
---Biggest image of `srcset` attribute
local function srcsetImage(srcset)
	local best, bestSize, first
	for candidate in gmatch(srcset, "[^,]+") do
		local url, descriptor = match(candidate, "^%s*(%S+)%s*(%S*)")
		if url and find(url, "^https?://") then
			first = first or url
			local size = tonumber(match(descriptor or "", "^([%d%.]+)[wx]$"))
			if size and (not bestSize or size > bestSize) then
				best, bestSize = url, size
			end
		end
	end
	return best or first
end

---@param srcset string
---@param minWidth integer
---@return string | nil link, integer | nil width
---Smallest image of `srcset` that is at least `minWidth` wide, or the widest if none is
---(`nil` if `srcset` gives no widths)
local function srcsetFit(srcset, minWidth)
	local fit, fitWidth, widest, widestWidth
	for candidate in gmatch(srcset, "[^,]+") do
		local url, descriptor = match(candidate, "^%s*(%S+)%s*(%S*)")
		local width = tonumber(match(descriptor or "", "^(%d+)w$"))
		if url and width and find(url, "^https?://") then
			if width >= minWidth and (not fitWidth or width < fitWidth) then
				fit, fitWidth = url, width
			end
			if not widestWidth or width > widestWidth then
				widest, widestWidth = url, width
			end
		end
	end
	if fit then
		return fit, fitWidth
	end
	return widest, widestWidth
end

---@param srcset string
---@param link string
---@return integer | nil
---Width of `link`: from its `srcset` entry or from WordPress size in file name (`cover-175x238.jpg`)
local function knownWidth(srcset, link)
	for candidate in gmatch(srcset, "[^,]+") do
		local url, descriptor = match(candidate, "^%s*(%S+)%s*(%S*)")
		local width = tonumber(match(descriptor or "", "^(%d+)w$"))
		if url == link and width then
			return width
		end
	end
	return tonumber(match(link, "%-(%d+)x%d+%.%a+$"))
end

MadaraTheme.srcsetFit = srcsetFit

local IMAGE_ATTRIBUTES = {"data-src", "data-lazy-src", "data-lzl-src", "data-cfsrc", "data-manga-src"}

---@param self table parser
---@param tag string text of `<img ...>` tag
---@return string | nil
---Link of image (like `imageFromElement` of Keiyoushi Madara)
local function imageFromTag(self, tag)
	for i = 1, #IMAGE_ATTRIBUTES do
		local link = absolute(self, getAttr(tag, IMAGE_ATTRIBUTES[i]))
		if link then
			return link
		end
	end
	local srcset = getAttr(tag, "srcset") or getAttr(tag, "data-srcset")
	if srcset then
		local link = absolute(self, srcsetImage(srcset))
		if link then
			return link
		end
	end
	return absolute(self, getAttr(tag, "src"))
end

---@param self table parser
---@param tag string text of `<img ...>` tag
---@return string | nil
---Link of cover: like `imageFromTag`, but a smaller copy from `srcset` when that one is bigger than needed
local function coverFromTag(self, tag)
	local normal = imageFromTag(self, tag)
	local srcset = getAttr(tag, "data-srcset") or getAttr(tag, "srcset")
	if not srcset then
		return normal
	end
	local fit, fitWidth = srcsetFit(srcset, COVER_MIN_WIDTH)
	fit = absolute(self, fit)
	if not fit then
		return normal
	end
	local width = normal and knownWidth(srcset, normal)
	if width and width <= fitWidth then
		-- site already gives a small cover
		return normal
	end
	return fit
end

MadaraTheme.coverFromTag = coverFromTag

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

MadaraTheme.blockReason = blockReason

---@param self table parser
---@param link string
---@param options table | nil `{Post = form data, Xhr = boolean, Referer = string}`
---@return string
---Downloads text of `link` (must be called inside catalog coroutine)
local function request(self, link, options)
	options = options or {}
	local result = {}
	local task = {
		Type = "StringRequest",
		Link = link,
		Table = result,
		Index = "text",
		Header1 = "Referer: " .. (options.Referer or (self.Link .. "/")),
		Header2 = "Accept-Encoding: identity"
	}
	if options.Xhr then
		task.Header3 = "X-Requested-With: XMLHttpRequest"
	end
	if options.Post then
		task.HttpMethod = POST_METHOD
		task.PostData = options.Post
		task.ContentType = XWWW
	end
	Threads.insertTask(result, task)
	while Threads.check(result) do
		coroutine.yield(false)
	end
	return (gsub(result.text or "", "%z+$", ""))
end

MadaraTheme.request = request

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

---@param html string
---@return string | nil
---Post ID of series page (like `Document.mangaId()` of Keiyoushi Madara)
local function mangaId(html)
	local s, e = find(html, "<[^>]-id%s*=%s*[\"']?manga%-chapters%-holder[^>]*>")
	if s then
		local id = getAttr(match(html, "^(<[^>]*>)", s) or "", "data-id")
		if id and id ~= "" then
			return id
		end
	end
	local tag = match(html, "<input[^>]-class%s*=%s*[\"']?[^\"'>]-rating%-post%-id[^>]*>")
	local id = tag and getAttr(tag, "value")
	if id and id ~= "" then
		return id
	end
	id = match(html, "<a[^>]-%sdata%-post%s*=%s*[\"']?(%d+)")
	if id then
		return id
	end
	id = match(html, "<link[^>]-rel%s*=%s*[\"']?shortlink[^>]-[?&]p=(%d+)") or match(html, "<link[^>]-[?&]p=(%d+)[^>]-rel%s*=%s*[\"']?shortlink")
	if id then
		return id
	end
	tag = match(html, "<[^>]-id%s*=%s*[\"']?manga%-reading%-nav%-head[^>]*>")
	id = tag and getAttr(tag, "data-id")
	if id and id ~= "" then
		return id
	end
	return nil
end

MadaraTheme.mangaId = mangaId

local ARCHIVE_ITEMS = {{"div", "page-item-detail"}, {"%w+", "manga__item"}, {"%w+", "c-tabs-item__content"}}

---@param self table parser
---@param html string
---@param dt table
---@return integer count of added series
---Adds series of archive or ajax list to `dt` (like `parseArchive` of Keiyoushi Madara)
local function parseArchive(self, html, dt)
	local starts = classPositions(html, ARCHIVE_ITEMS)
	local seen = {}
	for i = 1, #dt do
		seen[dt[i].Link] = true
	end
	local count = 0
	for i = 1, #starts do
		local s = starts[i]
		local limit = starts[i + 1] or (#html + 1)
		local _, titleEnd = findClass(html, "%w+", "post-title", s)
		if titleEnd and titleEnd < limit then
			local a, aEnd, tag, inner = find(html, "(<a%s[^>]*>)(.-)</a>", titleEnd)
			local href = a and a < limit and getAttr(tag, "href")
			local url = absolute(self, href)
			local path = url and linkPath(url)
			if path and not seen[path] then
				seen[path] = true
				local name = inlineText(inner)
				local imgStart, _, imgTag = find(html, "(<img%s[^>]*>)", s)
				local cover = imgStart and imgStart < limit and coverFromTag(self, imgTag) or nil
				local image = cover and {Link = cover, Header1 = "Referer: " .. self.Link .. "/"} or ""
				local manga = CreateManga(name ~= "" and name or path, path, image, self.ID, url, url)
				if manga then
					dt[#dt + 1] = manga
					count = count + 1
				end
			end
		end
		if i % 8 == 0 then
			coroutine.yield(false)
		end
	end
	return count
end

MadaraTheme.parseArchive = parseArchive

---@param html string
---@return boolean
---Checks if archive page has link to next page
local function hasNextArchivePage(html)
	return findClass(html, "div", "nav-previous") ~= nil or findClass(html, "a", "nextpostslink") ~= nil or find(html, "id%s*=%s*[\"']?navigation%-ajax") ~= nil
end

---@param self table parser
---@param page integer
---@param sort table list of form fields for order
---@param search string | nil
---@return string
---Form data of ajax list request
local function ajaxForm(self, page, sort, search)
	local cfg = self.Madara
	local fields = {
		"action=madara_load_more",
		"page=" .. (page - 1),
		"template=" .. cfg.Template,
		"vars[paged]=1",
		"vars[template]=archive",
		"vars[posts_per_page]=" .. cfg.PageSize,
		"vars[post_type]=wp-manga",
		"vars[post_status]=publish",
		"vars[manga_archives_item_layout]=big_thumbnail"
	}
	if cfg.FilterNonManga then
		fields[#fields + 1] = "vars[meta_query][0][key]=_wp_manga_chapter_type"
		fields[#fields + 1] = "vars[meta_query][0][value]=manga"
	end
	for i = 1, #sort do
		fields[#fields + 1] = sort[i]
	end
	if search and search ~= "" then
		fields[#fields + 1] = "vars[s]=" .. search
	end
	return concat(fields, "&")
end

local AJAX_SORTS = {
	views = {"vars[orderby]=meta_value_num", "vars[meta_key]=_wp_manga_views", "vars[order]=DESC"},
	latest = {"vars[orderby]=meta_value_num", "vars[meta_key]=_latest_update", "vars[order]=DESC"},
	alphabet = {"vars[orderby]=post_title", "vars[order]=ASC"},
	relevance = {}
}

---@param self table parser
---@param page integer
---@param order string `"views"`, `"latest"`, `"alphabet"` or `"relevance"`
---@param search string | nil URL encoded search text
---@param dt table
---Fills `dt` with series of list
local function getList(self, page, order, search, dt)
	local cfg = self.Madara
	local html, count, hasNext
	if search then
		-- Noboru encodes only ASCII signs: encode bytes of other letters too ("%%" becomes "%" when sent)
		search = gsub(search, "[\128-\255]", function(c)
			return format("%%%%%02X", c:byte())
		end)
	end
	if cfg.Ajax then
		html = request(self, self.Link .. "/wp-admin/admin-ajax.php", {Post = ajaxForm(self, page, AJAX_SORTS[order] or {}, search), Xhr = true})
		count = parseArchive(self, html, dt)
		hasNext = count >= cfg.PageSize
	else
		local link
		local pagePart = page > 1 and ("page/" .. page .. "/") or ""
		if search and search ~= "" then
			link = self.Link .. "/" .. pagePart .. "?" .. cfg.SearchParam .. "=" .. search .. "&post_type=wp-manga"
		else
			link = cfg.Origin .. "/" .. cfg.Path .. "/" .. pagePart
			if order ~= "relevance" then
				link = link .. "?" .. cfg.OrderParam .. "=" .. order
			end
		end
		html = request(self, link)
		count = parseArchive(self, html, dt)
		hasNext = count > 0 and hasNextArchivePage(html)
	end
	if count == 0 and #dt == 0 then
		checkBlocked(self, html, "list")
	end
	dt.NoPages = not hasNext
end

---@param self table parser
---@param manga table
---@return string
local function mangaUrl(self, manga)
	return self.Madara.Origin .. "/" .. manga.Link .. "/"
end

---@param html string
---@return string
---Description of series page
local function parseDescription(html)
	local classes = {{"div", "summary__content"}, {"div", "manga-excerpt"}, {"div", "description-summary"}}
	for i = 1, #classes do
		local _, e = findClass(html, classes[i][1], classes[i][2])
		if e then
			local inner = match(html, "^(.-)</div>", e + 1)
			if inner then
				local text = blockText(inner)
				if text ~= "" then
					return text
				end
			end
		end
	end
	return ""
end

MadaraTheme.parseDescription = parseDescription

---@param self table parser
---@param manga table
---@param html string
---@param list table chapters found before (newest first)
---@param seen table
---@return integer count of added chapters
---Adds chapters of `li.wp-manga-chapter` elements to `list`
local function parseChapterList(self, manga, html, list, seen)
	local count = 0
	local starts = classPositions(html, {{"li", "wp-manga-chapter"}})
	for i = 1, #starts do
		local s = starts[i]
		local limit = starts[i + 1] or (#html + 1)
		local liEnd = find(html, "</li>", s, true)
		if liEnd and liEnd < limit then
			limit = liEnd
		end
		local init = s
		while true do
			local a, aEnd, tag, inner = find(html, "(<a%s[^>]*>)(.-)</a>", init)
			if not a or a >= limit then
				break
			end
			init = aEnd + 1
			local href = getAttr(tag, "href")
			local name = inlineText(inner)
			local url = href and absolute(self, href)
			local path = url and linkPath(url)
			if path and name ~= "" then
				local prefix = manga.Link .. "/"
				local link
				if find(path, "^" .. escapePattern(prefix) .. "[^/]+$") then
					-- most chapters are inside folder of series, keep only their name like Keiyoushi does
					link = match(path, "([^/]+)$")
				else
					link = "/" .. path
				end
				if not seen[link] then
					seen[link] = true
					list[#list + 1] = {
						Name = name,
						Link = link,
						Pages = {},
						Manga = manga
					}
					count = count + 1
				end
				break
			end
		end
		if i % 16 == 0 then
			coroutine.yield(false)
		end
	end
	return count
end

MadaraTheme.parseChapterList = parseChapterList

---@param self table parser
---@param manga table
---@param dt table
---Fills `dt` with chapters of `manga` (oldest first) and its description
local function getChapters(self, manga, dt)
	local cfg = self.Madara
	local url = mangaUrl(self, manga)
	local page = request(self, url)
	dt.Description = parseDescription(page)
	local list, seen = {}, {}
	local mode = cfg.Chapters
	if mode == "MangaAjax" then
		parseChapterList(self, manga, request(self, url .. "ajax/chapters/", {Post = AJAX_PLACEHOLDER, Xhr = true, Referer = url}), list, seen)
	elseif mode == "MangaAjaxPaginated" then
		for i = 1, MAX_CHAPTER_PAGES do
			local html = request(self, url .. "ajax/chapters/?" .. cfg.PageParam .. "=" .. i, {Post = AJAX_PLACEHOLDER, Xhr = true, Referer = url})
			if parseChapterList(self, manga, html, list, seen) == 0 then
				break
			end
		end
	elseif mode == "AdminAjax" or mode == "AdminAjaxGetChapters" then
		local id = mangaId(page)
		if id then
			if mode == "AdminAjax" then
				parseChapterList(self, manga, request(self, self.Link .. "/wp-admin/admin-ajax.php", {Post = "action=manga_get_chapters&manga=" .. id, Xhr = true, Referer = url}), list, seen)
			else
				local text = request(self, self.Link .. "/wp-admin/admin-ajax.php", {Post = "action=wp-manga-get-chapters&manga_id=" .. id .. "&offset=0", Xhr = true, Referer = url})
				local ok, json = pcall(decode_json, text)
				local html = ok and type(json) == "table" and type(json.data) == "table" and json.data.html
				if type(html) == "string" then
					parseChapterList(self, manga, html, list, seen)
				end
			end
		end
	end
	-- chapters can be on series page too (and it is only source for "MangaPage")
	if #list == 0 then
		parseChapterList(self, manga, page, list, seen)
	end
	if #list == 0 then
		checkBlocked(self, page, "chapters")
	end
	for i = #list, 1, -1 do
		dt[#dt + 1] = list[i]
	end
end

---@param self table parser
---@param chapter table
---@return string
local function chapterUrl(self, chapter)
	if find(chapter.Link, "^/") then
		return self.Madara.Origin .. chapter.Link .. "/"
	end
	return mangaUrl(self, chapter.Manga) .. chapter.Link .. "/"
end

---@param self table parser
---@param html string
---@param referer string
---@param dt table
---@return integer count of added pages
---Adds images of chapter page to `dt` (like `parsePages` of Keiyoushi Madara)
local function parsePages(self, html, referer, dt)
	local count = 0
	local function add(tag)
		local link = imageFromTag(self, tag)
		if link then
			dt[#dt + 1] = {Link = link, Header1 = "Referer: " .. referer}
			count = count + 1
		end
	end
	local starts = classPositions(html, {{"div", "page-break"}, {"li", "blocks-gallery-item"}})
	for i = 1, #starts do
		local limit = starts[i + 1] or (#html + 1)
		local s, _, tag = find(html, "(<img%s[^>]*>)", starts[i])
		if s and s < limit then
			add(tag)
		end
	end
	if count == 0 then
		local _, contentStart = findClass(html, "div", "reading-content")
		if contentStart then
			local blocks = classPositions(html, {{"%w+", "text-left"}})
			for i = 1, #blocks do
				if blocks[i] > contentStart then
					local init = blocks[i]
					local limit = blocks[i + 1] or (#html + 1)
					while true do
						local s, e, tag = find(html, "(<img%s[^>]*>)", init)
						if not s or s >= limit then
							break
						end
						add(tag)
						init = e + 1
					end
				end
			end
		end
	end
	return count
end

MadaraTheme.parsePages = parsePages

---@param self table parser
---@param chapter table
---@param dt table
---Fills `dt` with links of pages of `chapter`
local function prepareChapter(self, chapter, dt)
	local url = chapterUrl(self, chapter)
	local html = request(self, url)
	if find(html, "id%s*=%s*[\"']?single%-pager") then
		html = request(self, url .. "?style=list", {Referer = url})
	end
	if parsePages(self, html, url, dt) == 0 then
		checkBlocked(self, html, "pages")
		if find(html, "id%s*=%s*[\"']?chapter%-protector%-data") then
			error(self.Name .. ": chapter images are encrypted, this catalog can't read them yet", 0)
		elseif findClass(html, "div", "login-required") or findClass(html, "%w+", "content-blocked") then
			error(self.Name .. ": chapter needs an account on the site", 0)
		end
	end
end

---@param parser table created by `Parser:new`
---@param settings table | nil
---@return table parser
---Gives Madara functions to `parser`
function MadaraTheme.setup(parser, settings)
	local cfg = {}
	for k, v in pairs(DEFAULTS) do
		cfg[k] = v
	end
	for k, v in pairs(settings or {}) do
		cfg[k] = v
	end
	parser.Link = gsub(parser.Link, "/+$", "")
	cfg.Origin = match(parser.Link, "^(https?://[^/]+)") or parser.Link
	cfg.Path = gsub(gsub(cfg.Path, "^/+", ""), "/+$", "")
	parser.Madara = cfg

	function parser:getPopularManga(page, dt)
		getList(self, page, "views", nil, dt)
	end

	function parser:getLatestManga(page, dt)
		getList(self, page, "latest", nil, dt)
	end

	function parser:getAZManga(page, dt)
		getList(self, page, "alphabet", nil, dt)
	end

	function parser:searchManga(search, page, dt)
		getList(self, page, "relevance", search, dt)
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
