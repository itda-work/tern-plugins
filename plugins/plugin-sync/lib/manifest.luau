--!strict
-- plugin.toml 에서 동기화에 필요한 것만 읽는다.

export type Info = { id: string, name: string, version: string, window: boolean }

local manifest = {}

function manifest.valid_id(id: string): boolean
	return #id <= 64 and id:match("^[a-z0-9][a-z0-9_%-]*$") ~= nil
end

function manifest.read(dir: string): Info?
	local ok, text = pcall(tern.fs.read, dir .. "/plugin.toml", 64 * 1024)
	if not ok then
		return nil
	end
	-- 첫 [표] 앞이 최상위 값이다. [[blocks]] 안에도 id 가 있어 나눠 읽는다.
	local all = "\n" .. text
	local top = all:match("^(.-)\n%s*%[") or all
	local function value(key: string): string?
		local found = top:match("\n%s*" .. key .. '%s*=%s*"([^"]*)"')
		return found
	end
	local id = value("id")
	if not id or not manifest.valid_id(id) then
		return nil
	end
	return {
		id = id,
		name = value("name") or id,
		version = value("version") or "",
		window = value("window") ~= nil or all:match("\n%s*%[ui[%.%]]") ~= nil,
	}
end

return manifest
