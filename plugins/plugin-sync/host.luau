--!strict
-- Mac 쪽. iPad 가 물으면 설치된 플러그인의 목록과 파일을 준다.

local source = require("./lib/source")

local HOME = tern.getenv("HOME") or ""
local TERNS = {
	HOME .. "/.local/bin/tern",
	"/opt/homebrew/bin/tern",
	"/usr/local/bin/tern",
	"/Applications/Tern.app/Contents/MacOS/tern",
}

local function plugins_dir(done: (string?) -> ())
	-- 시험에서는 실행마다 다른 데이터 폴더를 쓴다.
	if tern.getenv("PLUGIN_SYNC_TEST") == "1" then
		done(tern.plugin.data .. "/source")
		return
	end
	for _, bin in TERNS do
		if tern.fs.exists(bin) then
			tern.process.run({ bin, "plugin", "dir" }, { timeout_ms = 5000 }, function(result)
				done(if result.status == 0 then result.stdout:match("^%s*(.-)%s*$") else nil)
			end)
			return
		end
	end
	done(nil)
end

-- 이 Mac 을 가리키는 무작위 값. iPad 는 허락할 때 받은 값과 같은 Mac 에서만 받는다.
local function identity(done: (string?) -> ())
	local saved: any = tern.kv.get("id")
	if type(saved) == "string" and #saved >= 32 then
		done(saved)
		return
	end
	tern.process.run({ "/usr/bin/uuidgen" }, { timeout_ms = 5000 }, function(result)
		local id = result.stdout:match("^%s*([%x%-]+)%s*$")
		if result.status ~= 0 or not id or #id < 32 then
			done(nil)
			return
		end
		-- 기다리는 사이 다른 기기의 요청이 먼저 만들었을 수 있다.
		local other: any = tern.kv.get("id")
		if type(other) ~= "string" then
			tern.kv.set("id", id)
		end
		done(if type(other) == "string" then other else id)
	end)
end

tern.on("message", function(ev: HostMessage): any
	local data = ev.data
	local only: string? = if data.op == "get" and type(data.id) == "string" then data.id else nil
	if data.op ~= "list" and not only then
		return { error = "알 수 없는 요청" }
	end
	identity(function(id)
		if not id then
			ev:reply({ error = "이 Mac 의 식별값을 만들지 못했습니다" })
			return
		end
		plugins_dir(function(root)
			if not root then
				ev:reply({ error = "Mac 의 플러그인 폴더를 찾지 못했습니다" })
				return
			end
			ev:reply({ source = id, plugins = tern.json.array(source.packages(root, only)) })
		end)
	end)
	return nil
end)
