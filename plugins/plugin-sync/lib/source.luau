--!strict
-- Mac 의 플러그인 폴더에서 iPad 로 보낼 것을 읽는다.

local manifest = require("./manifest")

export type File = { path: string, hash: string, data: string? }
export type Package = { id: string, name: string, version: string, files: { File } }

local MAX_FILES = 200
local MAX_BYTES = 4 * 1024 * 1024
local MAX_DEPTH = 6
-- iPad 에서 쓰지 않는 것. 점으로 시작하는 것도 뺀다.
local SKIP = { tests = true, node_modules = true, ["tern.d.luau"] = true }

local source = {}

local function list(path: string): { string }?
	local ok, names = pcall(tern.fs.list, path)
	return if ok then names else nil
end

local function collect(dir: string, with_data: boolean): { File }?
	local files: { File } = {}
	local bytes = 0
	local function walk(prefix: string, depth: number): boolean
		for _, name in list(dir .. "/" .. prefix) or {} do
			if name:sub(1, 1) ~= "." and not SKIP[name] then
				local path = prefix .. name
				if list(dir .. "/" .. path) then
					if depth >= MAX_DEPTH or not walk(path .. "/", depth + 1) then
						return false
					end
				else
					local ok, data = pcall(tern.fs.read, dir .. "/" .. path, MAX_BYTES)
					if not ok then
						return false
					end
					bytes += #data
					if #files >= MAX_FILES or bytes > MAX_BYTES then
						return false
					end
					table.insert(files, {
						path = path,
						hash = tern.sha256(data),
						data = if with_data then tern.base64.encode(data) else nil,
					})
				end
			end
		end
		return true
	end
	return if walk("", 1) then files else nil
end

-- 창 쪽이 있는 플러그인만 돌려준다. iPad 는 호스트 쪽을 돌리지 않는다.
function source.packages(root: string, only: string?): { Package }
	local found: { Package } = {}
	for _, name in list(root) or {} do
		local dir = root .. "/" .. name
		-- tern plugin link 는 원본 폴더의 경로를 <id>.path 에 적는다.
		if name:sub(-5) == ".path" then
			local ok, target = pcall(tern.fs.read, dir, 4096)
			dir = if ok then target:match("^%s*(.-)%s*$") or "" else ""
		end
		local info = if name:sub(1, 1) ~= "." then manifest.read(dir) else nil
		if info and info.window and (not only or info.id == only) then
			local files = collect(dir, only ~= nil)
			if files then
				table.insert(found, { id = info.id, name = info.name, version = info.version, files = files })
			else
				tern.log.warn("읽지 못했거나 너무 커서 보내지 않습니다", info.id)
			end
		end
	end
	return found
end

return source
