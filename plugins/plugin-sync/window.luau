--!strict
-- iPad 쪽. 허락한 Mac 의 플러그인과 견주어 달라진 것을 가져온다. Mac 의 창에서는 아무것도 하지 않는다.

local manifest = require("./lib/manifest")
local target = require("./lib/target")

local TEST = tern.getenv("PLUGIN_SYNC_TEST") == "1"
if tern.runtime.os ~= "ios" and not TEST then
	return
end

local FIRST_MS = 3000
local EVERY_MS = 60000
local ROOT = if TEST then tern.plugin.data .. "/target" else tern.plugin.dir:match("^(.*)/[^/]+/?$") or ""

local busy = false
-- 물었지만 답하지 않았거나 쓰기에 실패하면, 다시 불러오거나 명령을 쓸 때까지 스스로 하지 않는다.
local paused = false

type Done = (WindowCx?, string?, string?) -> ()

local function get(cx: WindowCx, host: number, source: string, ids: { string }, done: Done)
	local folders = target.folders(ROOT)
	local changes: { target.Change } = {}
	local names: { string } = {}
	local function step(step_cx: WindowCx, index: number)
		local id = ids[index]
		if not id then
			target.write(changes, function(problem)
				if problem then
					paused = true
					done(nil, "플러그인 폴더에 쓰지 못했습니다: " .. problem)
				else
					done(nil, nil, table.concat(names, ", "))
				end
			end)
			return
		end
		step_cx.hosts:send(host, { op = "get", id = id }):next(function(answer: any, err: any, next_cx: WindowCx?)
			local package = if type(answer) == "table" and answer.source == source and type(answer.plugins) == "table"
				then answer.plugins[1]
				else nil
			if not package or package.id ~= id or not next_cx then
				done(next_cx, id .. " 을(를) 받지 못했습니다: " .. tostring(err or (answer and answer.error)))
				return
			end
			local change, why = target.check(package, folders[id] or (ROOT .. "/" .. id))
			if not change then
				done(next_cx, id .. ": " .. tostring(why))
				return
			end
			table.insert(changes, change)
			table.insert(names, tostring(package.name) .. " " .. tostring(package.version))
			step(next_cx, index + 1)
		end)
	end
	step(cx, 1)
end

local function compare(cx: WindowCx, host: number, answer: any, done: Done)
	local folders = target.folders(ROOT)
	local ids: { string } = {}
	for _, package in answer.plugins do
		if type(package.id) == "string" and manifest.valid_id(package.id) and type(package.files) == "table" then
			if target.differs(folders[package.id], package.files) then
				table.insert(ids, package.id)
			end
		end
	end
	if #ids == 0 then
		done(cx, nil, nil)
	else
		get(cx, host, answer.source, ids, done)
	end
end

local function approve(cx: WindowCx, host: ManagedHost, answer: any, done: Done)
	cx:pick({
		placeholder = host.name .. " 의 플러그인을 이 기기로 자동으로 가져올까요?",
		icon = "refresh",
		action = "선택",
		items = {
			{ label = "가져오기", detail = "그 Mac 이 보낸 코드가 이 기기에서 실행됩니다", icon = "check", yes = true },
			{ label = "가져오지 않기", icon = "x", no = true },
		},
	}):next(function(item: any, _err: any, next_cx: WindowCx?)
		if item and item.yes and next_cx then
			tern.kv.set("declined", nil)
			tern.kv.set("source", answer.source)
			compare(next_cx, host.id, answer, done)
			return
		end
		paused = true
		if item and item.no then
			tern.kv.set("declined", true)
		end
		done(next_cx, nil, nil)
	end)
end

local function sync(cx: WindowCx, manual: boolean)
	if busy then
		return
	end
	busy = true
	local saved: any = tern.kv.get("source")
	local hosts: { ManagedHost } = {}
	if saved then
		for _, host in cx.hosts:list() do
			if host.state == "connected" then
				table.insert(hosts, host)
			end
		end
	else
		hosts = { cx.hosts:current() }
	end

	local function done(last: WindowCx?, problem: string?, changed: string?)
		busy = false
		local function tell(tell_cx: WindowCx?)
			if not tell_cx then
				return
			end
			if problem then
				tell_cx:toast("error", "플러그인을 가져오지 못했습니다", problem)
			elseif changed then
				tell_cx:toast("info", "플러그인을 새로 가져왔습니다", changed)
			elseif manual then
				tell_cx:toast("info", "플러그인이 모두 최신입니다")
			end
		end
		if problem then
			tern.log.warn(problem)
		end
		if last then
			tell(last)
		else
			tern.timer(0, tell)
		end
	end

	local function ask(ask_cx: WindowCx, index: number, why: string?)
		local host = hosts[index]
		if not host then
			busy = false
			if manual then
				ask_cx:toast("error", "플러그인을 가져올 Mac 에 연결되어 있지 않습니다", why)
			end
			return
		end
		ask_cx.hosts:send(host.id, { op = "list" }, { timeout_ms = 15000 })
			:next(function(answer: any, err: any, next_cx: WindowCx?)
				if not next_cx then
					busy = false
					return
				end
				local good = type(answer) == "table" and type(answer.source) == "string" and type(answer.plugins) == "table"
				if not good then
					ask(next_cx, index + 1, tostring(err or (answer and answer.error)))
				elseif not saved then
					approve(next_cx, host, answer, done)
				elseif answer.source ~= saved then
					ask(next_cx, index + 1, "연결된 곳이 허락한 Mac 이 아닙니다")
				else
					compare(next_cx, host.id, answer, done)
				end
			end)
	end
	ask(cx, 1, nil)
end

local function tick(cx: WindowCx?)
	if cx and not paused and not tern.kv.get("declined") then
		sync(cx, false)
	end
	tern.timer(EVERY_MS, tick)
end
tern.timer(FIRST_MS, tick)

tern.command({
	id = "sync",
	title = "플러그인 지금 가져오기",
	description = "Mac 에 설치한 플러그인을 이 기기로 가져옵니다",
	icon = "refresh",
	run = function(cx)
		paused = false
		sync(cx, true)
	end,
})

tern.command({
	id = "forget",
	title = "플러그인 자동으로 가져오기 끄기",
	description = "허락한 Mac 을 잊습니다. 가져온 플러그인은 그대로 둡니다",
	icon = "x",
	run = function(cx)
		tern.kv.set("source", nil)
		tern.kv.set("declined", true)
		cx:toast("info", "플러그인을 자동으로 가져오지 않습니다")
	end,
})
