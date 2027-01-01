--!strict
-- iPad 의 플러그인 폴더와 견주고, 모두 받아 확인한 뒤에 쓴다.

local manifest = require("./manifest")

export type Change = { dir: string, files: { { path: string, data: string } } }

local target = {}

-- 받은 경로가 플러그인 폴더를 벗어나지 못하게 한다.
function target.valid_path(path: string): boolean
	if path == "" or #path > 512 or path:match("[%c\\]") then
		return false
	end
	for part in (path .. "/"):gmatch("(.-)/") do
		if part == "" or part:sub(1, 1) == "." then
			return false
		end
	end
	return true
end

-- 폴더 이름은 사용자가 바꿨을 수 있어 plugin.toml 의 id 로 찾는다.
function target.folders(root: string): { [string]: string }
	local folders: { [string]: string } = {}
	local ok, names = pcall(tern.fs.list, root)
	for _, name in if ok then names else {} do
		local info = if name:sub(1, 1) ~= "." then manifest.read(root .. "/" .. name) else nil
		if info and not folders[info.id] then
			folders[info.id] = root .. "/" .. name
		end
	end
	return folders
end

function target.differs(dir: string?, files: { any }): boolean
	if not dir then
		return true
	end
	for _, file in files do
		local ok, data = pcall(tern.fs.read, dir .. "/" .. tostring(file.path), nil)
		if not ok or tern.sha256(data) ~= file.hash then
			return true
		end
	end
	return false
end

-- 받은 플러그인 하나를 확인한다. 하나라도 이상하면 통째로 쓰지 않는다.
function target.check(package: any, dir: string): (Change?, string?)
	if type(package) ~= "table" or type(package.files) ~= "table" or #package.files == 0 then
		return nil, "받은 내용이 비었습니다"
	end
	local files = {}
	for _, file in package.files do
		if type(file) ~= "table" or type(file.path) ~= "string" or type(file.data) ~= "string" then
			return nil, "받은 내용의 형식이 다릅니다"
		end
		if not target.valid_path(file.path) then
			return nil, "받은 파일 이름이 올바르지 않습니다"
		end
		local ok, data = pcall(tern.base64.decode, file.data)
		if not ok or tern.sha256(data) ~= file.hash then
			return nil, file.path .. " 이(가) 깨졌습니다"
		end
		table.insert(files, { path = file.path, data = data })
	end
	return { dir = dir, files = files }, nil
end

-- 바뀐 것을 한 번에 쓴다. Tern 이 다시 불러와 이 코드가 내려가도 시작한 쓰기는 끝난다.
function target.write(changes: { Change }, done: (string?) -> ())
	local left, problem = 1, nil :: string?
	local function finish(err: any)
		problem = problem or (if err then tostring(err) else nil)
		left -= 1
		if left == 0 then
			done(problem)
		end
	end
	for _, change in changes do
		for _, file in change.files do
			local path = change.dir .. "/" .. file.path
			left += 1
			local ok, err = pcall(tern.fs.mkdir, path:match("^(.*)/") or change.dir)
			if ok then
				tern.fs.write(path, file.data):next(function(_: any, why: any)
					finish(why)
				end)
			else
				finish(err)
			end
		end
	end
	finish(nil)
end

return target
