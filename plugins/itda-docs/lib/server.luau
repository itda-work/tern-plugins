--!strict
-- 문서 하나에 `itda-docs md serve` 프로세스 하나를 띄우고 끝낸다.

export type Server = { path: string, child: Child?, pane: number?, missed: number, done: boolean }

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

function server.stop(s: Server)
	s.done = true
	local child = s.child
	s.child = nil
	if child then
		child:kill()
	end
end

-- ready(url, err, cx) 는 한 번만 불린다. exited() 는 주소를 낸 뒤 서버가 끝나면 불린다.
function server.start(
	bin: string,
	path: string,
	ready: (string?, string?, WindowCx?) -> (),
	exited: () -> ()
): Server
	local s: Server = { path = path, child = nil, pane = nil, missed = 0, done = false }
	local answered = false
	local errors: { string } = {}
	local timeout: any = nil

	local function answer(url: string?, err: string?, cx: WindowCx?)
		if answered then
			return
		end
		answered = true
		if timeout then
			timeout:cancel()
		end
		ready(url, err, cx)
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
		stdout = function(line: string, cx: WindowCx?)
			local ok, info = pcall(tern.json.decode, line)
			local url = if ok and type(info) == "table" and type(info.urls) == "table" then info.urls[1] else nil
			if type(url) == "string" then
				answer(url, nil, cx)
			end
		end,
		stderr = function(line: string)
			if #errors < 5 then
				table.insert(errors, line)
			end
		end,
		exit = function(result: any, cx: WindowCx?)
			s.child = nil
			local stopped = s.done
			s.done = true
			if not answered then
				local why = if #errors > 0 then errors[1] else "종료 코드 " .. tostring(result.status)
				answer(nil, why, cx)
			elseif not stopped then
				exited()
			end
		end,
	})

	timeout = tern.timer(START_TIMEOUT_MS, function(cx: WindowCx?)
		if not answered then
			server.stop(s)
			answer(nil, "시작 시간 초과", cx)
		end
	end)
	return s
end

return server
