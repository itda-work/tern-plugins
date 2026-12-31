--!strict
-- 문서 하나에 `itda-docs md serve` 프로세스 하나를 띄우고 끝낸다.

export type Server = {
	path: string,
	child: Child?,
	url: string?,
	ready_at: number,
	seen: boolean,
	missed: number,
	done: boolean,
	waiting: { (any) -> () },
}

local server = {}

local START_TIMEOUT_MS = 8000

local BINARIES = {
	"/Applications/itda-docs.app/Contents/MacOS/itda-docs",
	(tern.getenv("HOME") or "") .. "/Applications/itda-docs.app/Contents/MacOS/itda-docs",
}

function server.binary(): string?
	local override = tern.getenv("ITDA_DOCS_BIN")
	if override and override ~= "" then
		return if tern.fs.exists(override) then override else nil
	end
	for _, path in BINARIES do
		if tern.fs.exists(path) then
			return path
		end
	end
	return nil
end

local TERNS = {
	"/Applications/Tern.app/Contents/MacOS/tern",
	(tern.getenv("HOME") or "") .. "/.local/bin/tern",
}

-- 이 데몬의 모든 세션에 떠 있는 브라우저 블록의 주소. 읽지 못하면 nil 이다.
function server.shown_urls(done: ({ string }?) -> ())
	local bin = tern.getenv("ITDA_DOCS_TERN")
	if not bin or bin == "" then
		bin = nil
		for _, path in TERNS do
			if tern.fs.exists(path) then
				bin = path
				break
			end
		end
	end
	if not bin then
		done(nil)
		return
	end
	tern.process.run({ bin, "inspect", "--json" }, { timeout_ms = 5000 }, function(result)
		local ok, info = pcall(tern.json.decode, result.stdout)
		if result.status ~= 0 or not ok or type(info) ~= "table" or type(info.sessions) ~= "table" then
			done(nil)
			return
		end
		local urls: { string } = {}
		local function collect(value: any)
			if type(value) == "table" then
				if type(value.browser) == "string" then
					table.insert(urls, value.browser)
				end
				for _, child in value do
					collect(child)
				end
			end
		end
		collect(info.sessions)
		done(urls)
	end)
end

function server.stop(s: Server)
	s.done = true
	local child = s.child
	s.child = nil
	if child then
		child:kill()
	end
end

-- ready(url, err) 는 한 번만 불린다. exited() 는 주소를 낸 뒤 서버가 끝나면 불린다.
function server.start(
	bin: string,
	path: string,
	ready: (string?, string?) -> (),
	exited: () -> ()
): Server
	local s: Server = {
		path = path,
		child = nil,
		url = nil,
		ready_at = 0,
		seen = false,
		missed = 0,
		done = false,
		waiting = {},
	}
	local answered = false
	local errors: { string } = {}
	local timeout: any = nil

	local function answer(url: string?, err: string?)
		if answered then
			return
		end
		answered = true
		if timeout then
			timeout:cancel()
		end
		s.url, s.ready_at = url, tern.now()
		ready(url, err)
	end

	s.child = tern.process.spawn({
		"/bin/sh",
		tern.plugin.dir .. "/scripts/serve-guard.sh",
		bin,
		"md",
		"serve",
		"--no-open",
		"--json",
		path,
	}, {
		stdout = function(line: string)
			local ok, info = pcall(tern.json.decode, line)
			local url = if ok and type(info) == "table" and type(info.urls) == "table" then info.urls[1] else nil
			if type(url) == "string" then
				answer(url, nil)
			end
		end,
		stderr = function(line: string)
			if #errors < 5 then
				table.insert(errors, line)
			end
		end,
		exit = function(result: any)
			s.child = nil
			local stopped = s.done
			s.done = true
			if not answered then
				local why = if #errors > 0 then errors[1] else "종료 코드 " .. tostring(result.status)
				answer(nil, why)
			elseif not stopped then
				exited()
			end
		end,
	})

	timeout = tern.timer(START_TIMEOUT_MS, function()
		if not answered then
			server.stop(s)
			answer(nil, "시작 시간 초과")
		end
	end)
	return s
end

return server
