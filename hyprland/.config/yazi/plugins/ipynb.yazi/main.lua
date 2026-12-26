local M = {}

local JQ_FILTER = [[
if (.cells | type) != "array" then error("not a notebook") else
  (.metadata.kernelspec.language // .metadata.language_info.name // "python") as $lang |
  .cells[] |
  (.source | if type == "array" then join("") else (. // "") end | sub("\n+$"; "")) as $body |
  if $body == "" then empty
  elif .cell_type == "markdown" then $body + "\n"
  elif .cell_type == "code" then
    (.execution_count | if . != null then " [" + tostring + "]" else "" end) as $ec |
    "```" + $lang + $ec + "\n" + $body + "\n```\n"
  else
    "```\n" + $body + "\n```\n"
  end
end
]]

local RESET = "\27[0m"
local BOLD = "\27[1m"
local DIM_CYAN = "\27[2;36m"
local BOLD_CYAN = "\27[1;36m"
local BOLD_BLUE = "\27[1;34m"
local MAGENTA = "\27[35m"
local GREEN = "\27[32m"
local YELLOW = "\27[33m"
local CYAN = "\27[36m"
local GRAY = "\27[90m"
local ITALIC_GRAY = "\27[3;90m"

local PY_KEYWORDS = {
	["and"] = true, ["as"] = true, ["assert"] = true, ["async"] = true, ["await"] = true,
	["break"] = true, ["case"] = true, ["class"] = true, ["continue"] = true, ["def"] = true,
	["del"] = true, ["elif"] = true, ["else"] = true, ["except"] = true, ["finally"] = true,
	["for"] = true, ["from"] = true, ["global"] = true, ["if"] = true, ["import"] = true,
	["in"] = true, ["is"] = true, ["lambda"] = true, ["match"] = true, ["nonlocal"] = true,
	["not"] = true, ["or"] = true, ["pass"] = true, ["raise"] = true, ["return"] = true,
	["try"] = true, ["while"] = true, ["with"] = true, ["yield"] = true,
}

local PY_CONSTANTS = {
	["True"] = true, ["False"] = true, ["None"] = true, ["self"] = true, ["cls"] = true,
}

local function highlight_python(line)
	local out = {}
	local n = #line
	local i = 1
	local expect_name = false

	while i <= n do
		local c = line:sub(i, i)

		if c == "#" then
			out[#out + 1] = GRAY .. line:sub(i) .. RESET
			break
		elseif c == '"' or c == "'" then
			local quote = c
			local triple = line:sub(i, i + 2) == (quote .. quote .. quote)
			local j = i + (triple and 3 or 1)
			while j <= n do
				local ch = line:sub(j, j)
				if ch == "\\" then
					j = j + 2
				elseif triple and line:sub(j, j + 2) == (quote .. quote .. quote) then
					j = j + 3
					break
				elseif not triple and ch == quote then
					j = j + 1
					break
				else
					j = j + 1
				end
			end
			out[#out + 1] = GREEN .. line:sub(i, j - 1) .. RESET
			i = j
			expect_name = false
		elseif c == "@" then
			local _, e = line:find("^@[%w_%.]+", i)
			if e then
				out[#out + 1] = YELLOW .. line:sub(i, e) .. RESET
				i = e + 1
			else
				out[#out + 1] = c
				i = i + 1
			end
			expect_name = false
		elseif c:match("[%a_]") then
			local _, e = line:find("^[%a_][%w_]*", i)
			local word = line:sub(i, e)
			if expect_name then
				out[#out + 1] = BOLD_BLUE .. word .. RESET
				expect_name = false
			elseif PY_KEYWORDS[word] then
				out[#out + 1] = MAGENTA .. word .. RESET
				expect_name = (word == "def" or word == "class")
			elseif PY_CONSTANTS[word] then
				out[#out + 1] = CYAN .. word .. RESET
			else
				out[#out + 1] = word
			end
			i = e + 1
		elseif c:match("%d") then
			local _, e = line:find("^0[xXbBoO][%x_]+", i)
			if not e then
				_, e = line:find("^%d[%d_%.eE%+%-]*", i)
			end
			out[#out + 1] = YELLOW .. line:sub(i, e) .. RESET
			i = e + 1
			expect_name = false
		else
			out[#out + 1] = c
			if not c:match("%s") then
				expect_name = false
			end
			i = i + 1
		end
	end

	return table.concat(out)
end

local function highlight_md_inline(text)
	text = text:gsub("`([^`]+)`", YELLOW .. "`%1`" .. RESET)
	text = text:gsub("%*%*([^%*]+)%*%*", BOLD .. "%1" .. RESET)
	return text
end

local function highlight_markdown(line)
	if line:match("^#+%s+") then
		return BOLD_CYAN .. line .. RESET
	elseif line:match("^%s*>") then
		return ITALIC_GRAY .. line .. RESET
	elseif line:match("^%s*%-%-%-+$") or line:match("^%s*%*%*%*+$") then
		return GRAY .. line .. RESET
	end

	local bullet, rest = line:match("^(%s*[-*+]%s+)(.*)$")
	if not bullet then
		bullet, rest = line:match("^(%s*%d+%.%s+)(.*)$")
	end
	if bullet then
		return YELLOW .. bullet .. RESET .. highlight_md_inline(rest)
	end

	return highlight_md_inline(line)
end

local function cache_url_for(job)
	return ya.file_cache({ file = job.file, skip = 0 })
end

function M:preload(job)
	local cache = cache_url_for(job)
	if not cache or fs.cha(cache) then
		return true
	end

	local child = Command("jq")
		:arg({ "-r", JQ_FILTER, tostring(job.file.path) })
		:stdout(Command.PIPED)
		:stderr(Command.PIPED)
		:spawn()

	if not child then
		return false
	end

	local tmp_path = tostring(cache) .. ".tmp"
	local out_file = io.open(tmp_path, "w")
	if not out_file then
		child:start_kill()
		return false
	end

	local in_code = false
	local ok = true
	while true do
		local next_line, event = child:read_line()
		if event == 1 then
			ok = false
			break
		elseif event ~= 0 then
			break
		end

		local raw = next_line:gsub("\r?\n$", "")
		local styled
		if raw:match("^%s*```") then
			in_code = not in_code
			styled = DIM_CYAN .. raw .. RESET .. "\n"
		elseif in_code then
			styled = highlight_python(raw) .. "\n"
		else
			styled = highlight_markdown(raw) .. "\n"
		end
		out_file:write(styled)
	end

	out_file:close()
	local status = child:wait()
	if not ok or not status or not status.success then
		os.remove(tmp_path)
		return false
	end

	os.rename(tmp_path, tostring(cache))
	return true
end

function M:peek(job)
	local cache = cache_url_for(job)
	local ok = self:preload(job)
	if not ok or not cache or not fs.cha(cache) then
		return require("json"):peek(job)
	end

	local f = io.open(tostring(cache), "r")
	if not f then
		return require("json"):peek(job)
	end

	local opt = { ansi = true, tab_size = rt.preview.tab_size, wrap = rt.preview.wrap, width = job.area.w }
	local limit = job.area.h
	local i, lines = 0, {}

	for line in f:lines() do
		local wrapped = ui.lines(line .. "\n", opt)
		local from = math.max(1, job.skip - i + 1)
		local to = math.min(#wrapped, job.skip + limit - i)
		i = i + #wrapped
		for j = from, to do
			lines[#lines + 1] = wrapped[j]
		end
		if i >= job.skip + limit then
			break
		end
	end
	f:close()

	if job.skip > 0 and i < job.skip + limit then
		ya.emit("peek", { math.max(0, i - limit), only_if = job.file.url, upper_bound = true })
	else
		ya.preview_widget(job, ui.Text(lines):area(job.area))
	end
end

function M:seek(job) require("code"):seek(job) end

return M
