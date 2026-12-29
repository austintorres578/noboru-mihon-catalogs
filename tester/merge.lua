--[[
Merges new test results with the saved ones.

Usage: lua merge.lua <saved results.tsv> <new results.tsv>  (merged results go to stdout)

A catalog that fails once is marked FAIL? and stays in index.json. It becomes FAIL
(left out of index.json) only when it fails again in the next run, so one bad day
of a site doesn't remove it. Any PASS or PARTIAL brings it back at once.
]]

local function read(path)
	local t = {}
	local f = io.open(path, "rb")
	if not f then
		return t
	end
	for line in f:lines() do
		local file, status, note = line:match("^([^\t]+)\t([^\t]+)\t?(.*)$")
		if file then
			t[file] = {status, note}
		end
	end
	f:close()
	return t
end

local saved, new = read(arg[1]), read(arg[2])
local files = {}
for file in pairs(new) do
	files[#files + 1] = file
end
table.sort(files)
for _, file in ipairs(files) do
	local status, note = new[file][1], new[file][2]
	if status == "FAIL" then
		local old = saved[file] and saved[file][1]
		if old ~= "FAIL" and old ~= "FAIL?" then
			status = "FAIL?"
		end
	end
	io.write(file, "\t", status, "\t", note, "\n")
end
