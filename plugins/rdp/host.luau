--!strict
-- PC 목록을 보관하고 중계 프로그램을 띄운다. Mac 의 데몬에서 돌아, iPad 가 열어도 중계는 Mac 에 뜬다.

local address = require("./lib/address")
type Pc = address.Pc

type State = { url: string, cert: string }

local START_TIMEOUT_MS = 8000
local PROBE_TIMEOUT_MS = 2000
local ADOPT_EVERY_MS = 200
-- 블록을 연 뒤 이 시간 안에 로그인하면 비밀번호를 저장할 수 있다.
local SAVE_TIMEOUT_MS = 600000
-- 중계는 플러그인보다 오래 산다. Tern 은 아무 플러그인이나 바뀌면 모두 다시 불러오므로, unload 에서
-- 끝내면 열린 접속이 끊긴다. 대신 페이지가 1분마다 살아 있음을 알리고, 블록이 닫히면 이 시간 뒤에
-- 중계가 스스로 끝난다. 다시 불러온 뒤에는 중계가 적어 둔 파일로 찾아 이어 쓴다.
local IDLE = "10m"

local HOME = tern.getenv("HOME") or ""
local BINARIES = {
	HOME .. "/.local/bin/rdp-relay",
	"/opt/homebrew/bin/rdp-relay",
	"/usr/local/bin/rdp-relay",
}

-- 띄우거나 찾는 중인 주소. 답을 기다리는 요청을 모은다.
local opening: { [string]: { (any) -> () } } = {}

local function binary(): string?
	local override = tern.getenv("TERN_RDP_RELAY")
	if override and override ~= "" then
		return override
	end
	for _, path in BINARIES do
		if tern.fs.exists(path) then
			return path
		end
	end
	return nil
end

local function load(): { Pc }
	local saved: any = tern.kv.get("pcs")
	return if type(saved) == "table" then saved else {}
end

local function find(id: any): Pc?
	for _, pc in load() do
		if pc.id == id then
			return pc
		end
	end
	return nil
end

local function certificates(): { [string]: string }
	local saved: any = tern.kv.get("certs")
	return if type(saved) == "table" then saved else {}
end

local function percent(s: string): string
	return (s:gsub("[^%w%-%._~]", function(c)
		return string.format("%%%02X", c:byte())
	end))
end

-- 번호표는 저장한 로그인 정보의 짝을 맞추는 데만 쓴다. 비밀이 아니며, 접근은 주소의 열쇠가 막는다.
local function address_for(pc: Pc, url: string, ticket: string): string
	local query = "?ticket=" .. ticket
	if pc.user then
		query ..= "&user=" .. percent(pc.user)
	end
	local at = url:find("#", 1, true) or #url + 1
	return url:sub(1, at - 1) .. query .. url:sub(at)
end

local function state_path(target: string): string
	return tern.plugin.data .. "/relay-" .. target:gsub("[^%w%.%-]", "_") .. ".json"
end

local function read_state(target: string): State?
	local ok, text = pcall(tern.fs.read, state_path(target), 4096)
	if not ok then
		return nil
	end
	local parsed, state = pcall(tern.json.decode, text)
	if parsed and type(state) == "table" and type(state.url) == "string" and type(state.cert) == "string" then
		return state
	end
	return nil
end

-- 떠 있는 중계에 열쇠와 함께 묻는다. 다른 프로그램이 같은 포트를 쓰고 있으면 열쇠가 맞지 않는다.
type Ask = { body: string?, timeout_ms: number? }
local function ask(state: State, method: string, path: string, done: (boolean, string) -> (), opts: Ask?)
	local origin, key = state.url:match("^(http://127%.0%.0%.1:%d+)/#(%x+)$")
	if not origin or not key then
		done(false, "")
		return
	end
	tern.fetch(origin .. path, {
		method = method,
		headers = { Origin = origin, ["X-Relay-Key"] = key },
		body = opts and opts.body,
		timeout_ms = opts and opts.timeout_ms or PROBE_TIMEOUT_MS,
	}, function(result)
		done(result.status == 200 or result.status == 204, result.body)
	end)
end

-- 사용자가 확인한 인증서를 옮겨 적는다. 다음 중계부터는 다르면 막는다.
local function keep_certificate(target: string, state: State)
	local certs = certificates()
	if state.cert ~= "" and not certs[target] then
		certs[target] = state.cert
		tern.kv.set("certs", certs)
	end
end

-- 띄우는 중에 Tern 이 이 파일을 다시 불러와도 중계는 계속 뜬다. 또 띄우지 않도록 시작한 때를 적어 둔다.
local function starting(): { [string]: number }
	local saved: any = tern.kv.get("starting")
	return if type(saved) == "table" then saved else {}
end

local function mark_starting(target: string, at: number?)
	local all = starting()
	all[target] = at :: any
	tern.kv.set("starting", all)
end

local function is_starting(target: string): boolean
	local at = starting()[target]
	local age = if at then os.time() - at else -1
	return age >= 0 and age * 1000 <= START_TIMEOUT_MS
end

local function spawn(target: string, done: (any) -> ())
	local bin = binary()
	if not bin then
		done({ error = "중계 프로그램(rdp-relay)이 없습니다. relay/rdp/install.sh 로 설치하세요" })
		return
	end
	tern.fs.mkdir(tern.plugin.data)
	mark_starting(target, os.time())
	local argv = { bin, "--target", target, "--idle", IDLE, "--state", state_path(target) }
	local pin = certificates()[target]
	if pin then
		table.insert(argv, "--pin")
		table.insert(argv, pin)
	end
	local timeout: any = nil
	local function finish(answer: any)
		if timeout then
			timeout:cancel()
			timeout = nil
			mark_starting(target, nil)
			done(answer)
		end
	end
	-- pcall 을 거치면 옵션의 타입을 추론하지 못해 따로 적는다.
	local options: SpawnOptions = {
		stdout = function(line: string)
			local parsed, info = pcall(tern.json.decode, line)
			if parsed and type(info) == "table" and type(info.url) == "string" then
				finish({ url = info.url })
			end
		end,
		exit = function(result: any)
			finish({ error = "중계 프로그램이 끝났습니다 (" .. tostring(result.status) .. ") " .. result.stderr })
		end,
	}
	local ok, child = pcall(tern.process.spawn, argv, options)
	if not ok then
		mark_starting(target, nil)
		done({ error = tostring(child) })
		return
	end
	timeout = tern.timer(START_TIMEOUT_MS, function()
		child:kill()
		finish({ error = "중계 프로그램이 응답하지 않습니다" })
	end)
end

local function open(pc: Pc, reply: (any) -> ())
	local target = pc.address
	local function answer(result: any)
		if result.url then
			local ticket = tern.sha256(target .. tern.now() .. math.random()):sub(1, 16)
			reply({ url = address_for(pc, result.url, ticket), ticket = ticket })
		else
			reply(result)
		end
	end
	if opening[target] then
		table.insert(opening[target], answer)
		return
	end
	opening[target] = { answer }
	local function done(result: any)
		local waiting = opening[target]
		opening[target] = nil
		for _, each in waiting do
			each(result)
		end
	end
	local find_or_spawn: () -> ()
	local function missing()
		if is_starting(target) then
			tern.timer(ADOPT_EVERY_MS, find_or_spawn)
		else
			spawn(target, done)
		end
	end
	function find_or_spawn()
		local state = read_state(target)
		if not state then
			missing()
			return
		end
		keep_certificate(target, state)
		ask(state, "GET", "/alive", function(alive)
			if alive then
				mark_starting(target, nil)
				done({ url = state.url })
			else
				missing()
			end
		end)
	end
	find_or_spawn()
end

-- 떠 있는 중계를 끝내고 적어 둔 것을 지운다.
local function forget(target: string)
	local state = read_state(target)
	if state then
		ask(state, "POST", "/quit", function() end)
		tern.fs.remove(state_path(target))
	end
	local certs = certificates()
	certs[target] = nil
	tern.kv.set("certs", certs)
end

-- 창과 중계 사이에서 로그인 정보를 넘긴다. 여기서는 저장하거나 기록하지 않는다.
local function relay_login(data: any, reply: (any) -> ())
	local pc = find(data.id)
	local state = if pc then read_state(pc.address) else nil
	if not state then
		reply({ error = "떠 있는 중계가 없습니다" })
		return
	end
	local query = "?ticket=" .. percent(tostring(data.ticket))
	if data.op == "login" then
		ask(state, "POST", "/login" .. query, function(ok)
			reply({ ok = ok })
		end, { body = tern.json.encode(data.login) })
	elseif data.op == "wait_save" then
		ask(state, "POST", "/save/wait" .. query, function(ok, body)
			local parsed, wanted = pcall(tern.json.decode, body)
			reply(if ok and parsed and type(wanted) == "table" then wanted else {})
		end, { timeout_ms = SAVE_TIMEOUT_MS })
	else
		ask(state, "POST", "/save/done" .. query, function(ok)
			reply({ ok = ok })
		end, { body = if data.ok == true then "true" else "false" })
	end
end

tern.on("message", function(ev: HostMessage): any
	local data = ev.data
	if data.op == "list" then
		return { pcs = tern.json.array(load()) }
	elseif data.op == "add" and type(data.text) == "string" then
		local pc = address.parse(data.text)
		if not pc then
			return { error = "주소를 읽지 못했습니다: " .. data.text }
		end
		if not find(pc.id) then
			local pcs = load()
			table.insert(pcs, pc)
			tern.kv.set("pcs", pcs)
		end
		return { id = pc.id }
	elseif data.op == "remove" then
		local gone = find(data.id)
		if not gone then
			-- 지운 뒤 답이 사라져 다시 물은 것일 수 있다.
			return { ok = true }
		end
		local rest: { Pc } = {}
		local shared = false
		for _, pc in load() do
			if pc.id ~= gone.id then
				table.insert(rest, pc)
				shared = shared or pc.address == gone.address
			end
		end
		tern.kv.set("pcs", rest)
		if not shared then
			forget(gone.address)
		end
		return { ok = true }
	elseif data.op == "open" then
		local pc = find(data.id)
		if not pc then
			return { error = "목록에 없는 PC 입니다" }
		end
		open(pc, function(result)
			ev:reply(result)
		end)
		return nil
	elseif data.op == "login" or data.op == "wait_save" or data.op == "save_done" then
		relay_login(data, function(result)
			ev:reply(result)
		end)
		return nil
	end
	return { error = "알 수 없는 요청" }
end)
