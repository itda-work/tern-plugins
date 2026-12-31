--!strict
-- 마크다운 열기를 itda-docs 뷰어(브라우저 블록)로 돌린다.

local policy = require("./lib/policy")
local server = require("./lib/server")

-- itda-docs 의 serve 는 포트 47800~47810 만 쓴다. 앱의 공유 기능이 쓸 자리를 남긴다.
local MAX_SERVERS = 6

-- 다른 창에서 닫은 블록은 이 창의 pane_closed 로 오지 않을 수 있어 주기적으로 확인한다.
local SWEEP_MS = 30000

local servers: { [string]: server.Server } = {}

local function enabled(): boolean
	return tern.kv.get("enabled") ~= false
end

local function count(): number
	local n = 0
	for _ in servers do
		n += 1
	end
	return n
end

local function drop(path: string)
	local s = servers[path]
	if s then
		servers[path] = nil
		server.stop(s)
	end
end

local sweeping = false

local function watch_blocks()
	if sweeping or next(servers) == nil then
		return
	end
	sweeping = true
	tern.timer(SWEEP_MS, function(cx: WindowCx?)
		sweeping = false
		if cx then
			for path, s in table.clone(servers) do
				if s.pane then
					-- 블록을 옮기는 순간에 끝내지 않도록 두 번 연달아 없을 때만 정리한다.
					s.missed = if cx.session:pane(s.pane) then 0 else s.missed + 1
					if s.missed >= 2 then
						drop(path)
					end
				end
			end
		end
		watch_blocks()
	end)
end

local function fall_back(cx: WindowCx, path: string, how: How, why: string)
	tern.log.warn("itda-docs viewer failed", path, why)
	cx:toast("warning", "itda-docs 로 열지 못해 Tern 편집기로 엽니다", why)
	cx:open(path, how)
end

local function show(cx: WindowCx, s: server.Server, url: string, owner: number?, how: How)
	local target = owner
	if not target or not cx.session:pane(target) then
		target = cx.session:focused()
	end
	if not target then
		drop(s.path)
		fall_back(cx, s.path, how, "옆에 열 블록이 없습니다")
		return
	end
	cx.browser
		:call({
			op = "open",
			owner = target,
			url = url,
			how = if how == "below" then "below" else "beside",
			profile = tern.json.null,
		})
		:next(function(result: BrowserResult?, err: any, next_cx: WindowCx?)
			local block = if result and result.ok then result.ok.block else nil
			if type(block) ~= "number" then
				drop(s.path)
				local why = if result and result.error then result.error.message else tostring(err)
				if next_cx then
					fall_back(next_cx, s.path, how, why)
				end
				return
			end
			s.pane = block
			if next_cx then
				-- 자동화 대상이 아니라 사용자의 블록으로 돌려준다.
				next_cx.browser:call({ op = "release", block = block })
				if how == "tab" then
					next_cx.layout:move_to_new_tab(block)
				end
			end
		end)
end

-- 맡았으면 true. false 면 부른 쪽이 Tern 의 기본 열기로 넘긴다.
local function open_viewer(cx: WindowCx, path: string, how: How): boolean
	local running = servers[path]
	if running then
		if running.pane and cx.session:pane(running.pane) then
			cx.layout:focus(running.pane)
			return true
		elseif not running.pane then
			return true -- 아직 시작하는 중이다
		end
		drop(path)
	end

	local bin = server.binary()
	if not bin then
		return false
	end
	if count() >= MAX_SERVERS then
		cx:toast("info", "itda-docs 뷰어는 " .. MAX_SERVERS .. "개까지 엽니다", "Tern 편집기로 엽니다")
		return false
	end

	local owner = cx.session:focused()
	local s: server.Server
	s = server.start(bin, path, function(url, err, ready_cx)
		if not ready_cx then
			drop(path)
		elseif url then
			show(ready_cx, s, url, owner, how)
		else
			servers[path] = nil
			fall_back(ready_cx, path, how, err or "알 수 없는 오류")
		end
	end, function()
		if servers[path] == s then
			servers[path] = nil
		end
	end)
	servers[path] = s
	watch_blocks()
	return true
end

local function is_local(cx: WindowCx, host: string): boolean
	for _, h in cx.hosts:list() do
		if h.kind == "local" then
			return h.name == host
		end
	end
	return false
end

tern.route.open(function(req, cx)
	if not policy.claims(req) or not enabled() or not is_local(cx, req.host) then
		return nil
	end
	if open_viewer(cx, req.path, req.how) then
		return { handled = true }
	end
	return nil
end)

tern.on("pane_closed", function(ev)
	for path, s in servers do
		if s.pane == ev.pane then
			drop(path)
			return
		end
	end
end)

tern.on("unload", function()
	for path in table.clone(servers) do
		drop(path)
	end
end)

-- 포커스된 블록이 보여 주는 마크다운의 경로.
local function focused_document(cx: WindowCx): string?
	local pane = cx.session:focused()
	if not pane then
		return nil
	end
	for path, s in servers do
		if s.pane == pane then
			return path
		end
	end
	local info = cx.session:pane(pane)
	if info and info.kind == "file" and info.path and policy.is_markdown(info.path) then
		return info.path
	end
	return nil
end

tern.command({
	id = "view",
	title = "itda-docs 뷰어로 보기",
	icon = "file",
	available = function(cx)
		return focused_document(cx) ~= nil
	end,
	run = function(cx)
		local path = focused_document(cx)
		if path and not open_viewer(cx, path, "beside") then
			cx:toast("error", "itda-docs 뷰어를 열 수 없습니다", "itda-docs.app 이 있는지 확인하세요")
		end
	end,
})

tern.command({
	id = "source",
	title = "Tern 편집기로 원문 열기",
	icon = "file",
	available = function(cx)
		return focused_document(cx) ~= nil
	end,
	run = function(cx)
		local path = focused_document(cx)
		if path then
			cx:open(path, "beside")
		end
	end,
})

tern.command({
	id = "app",
	title = "itda-docs 앱에서 열기",
	icon = "file",
	available = function(cx)
		return focused_document(cx) ~= nil
	end,
	run = function(cx)
		local path, bin = focused_document(cx), server.binary()
		if not path then
			return
		elseif not bin then
			cx:toast("error", "itda-docs.app 을 찾지 못했습니다")
			return
		end
		tern.process.spawn({ bin, "md", path })
	end,
})

tern.command({
	id = "toggle",
	title = "마크다운 기본 뷰어 켜기/끄기",
	icon = "file",
	run = function(cx)
		local on = not enabled()
		tern.kv.set("enabled", on)
		cx:toast("success", if on then "마크다운을 itda-docs 로 엽니다" else "마크다운을 Tern 편집기로 엽니다")
	end,
})
