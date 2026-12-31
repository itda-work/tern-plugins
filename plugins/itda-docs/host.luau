--!strict
-- 문서 서버를 맡는다. 문서가 있는 기계의 데몬에서 돌아, 어느 창이나 iPad 가 열어도 문서 하나에 서버 하나다.

local policy = require("./lib/policy")
local server = require("./lib/server")

-- itda-docs 의 serve 는 포트 47800~47810 만 쓴다. 앱의 공유 기능이 쓸 자리를 남긴다.
local MAX_SERVERS = 6
local SWEEP_MS = 30000
-- 닫혔다는 알림을 받으면 이 간격으로 두 번 본다.
local QUICK_MS = 1500
-- 주소를 준 뒤 블록이 뜰 때까지 기다리는 시간.
local GRACE_MS = 30000

local servers: { [string]: server.Server } = {}
local quick = 0
local timer: any = nil

local function drop(path: string)
	local s = servers[path]
	if s then
		servers[path] = nil
		server.stop(s)
	end
end

local schedule: () -> ()

local function sweep()
	server.shown_urls(function(urls)
		-- 목록을 읽지 못했으면 아무것도 끝내지 않는다. 서버는 자기 만료로 끝난다.
		if urls then
			for path, s in table.clone(servers) do
				local url = s.url
				if url then
					local shown = false
					for _, other in urls do
						if policy.same_document(url, other) then
							shown = true
							break
						end
					end
					if shown then
						s.seen, s.missed = true, 0
					elseif s.seen or tern.now() - s.ready_at > GRACE_MS then
						-- 블록을 옮기는 순간에 끝내지 않도록 두 번 연달아 없을 때만 정리한다.
						s.missed += 1
						if s.missed >= 2 then
							drop(path)
						end
					end
				end
			end
		end
		schedule()
	end)
end

function schedule()
	if timer then
		timer:cancel()
		timer = nil
	end
	if next(servers) == nil then
		quick = 0
		return
	end
	local wait = SWEEP_MS
	if quick > 0 then
		quick -= 1
		wait = QUICK_MS
	end
	timer = tern.timer(wait, function()
		timer = nil
		sweep()
	end)
end

local function open(path: string, reply: (any) -> ())
	local running = servers[path]
	if running then
		if running.url then
			running.missed, running.ready_at = 0, tern.now()
			reply({ url = running.url })
		else
			table.insert(running.waiting, reply)
		end
		return
	end

	local bin = server.binary()
	if not bin then
		reply({ error = "itda-docs.app 을 찾지 못했습니다" })
		return
	end
	local n = 0
	for _ in servers do
		n += 1
	end
	if n >= MAX_SERVERS then
		reply({ error = "뷰어는 " .. MAX_SERVERS .. "개까지 엽니다" })
		return
	end

	local s: server.Server
	s = server.start(bin, path, function(url, err)
		if not url and servers[path] == s then
			servers[path] = nil
		end
		for _, answer in s.waiting do
			answer(if url then { url = url } else { error = err or "알 수 없는 오류" })
		end
		s.waiting = {}
		schedule()
	end, function()
		if servers[path] == s then
			servers[path] = nil
		end
	end)
	table.insert(s.waiting, reply)
	servers[path] = s
end

tern.on("message", function(ev: HostMessage): any
	local data = ev.data
	if data.op == "open" and type(data.path) == "string" and policy.is_markdown(data.path) then
		open(data.path, function(answer)
			ev:reply(answer)
		end)
		return nil
	elseif data.op == "closed" and type(data.paths) == "table" then
		for _, path in data.paths do
			local s = servers[path]
			if s and s.url then
				s.seen = true
			end
		end
		quick = 2
		schedule()
		return { ok = true }
	elseif data.op == "app" and type(data.path) == "string" and policy.is_markdown(data.path) then
		local bin = server.binary()
		if not bin then
			return { error = "itda-docs.app 을 찾지 못했습니다" }
		end
		tern.process.spawn({ bin, "md", data.path })
		return { ok = true }
	end
	return { error = "알 수 없는 요청" }
end)

tern.on("unload", function()
	for path in table.clone(servers) do
		drop(path)
	end
end)
