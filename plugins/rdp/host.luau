--!strict
-- PC 목록을 보관하고 중계 프로그램을 띄운다. Mac 의 데몬에서 돌아, iPad 가 열어도 중계는 Mac 에 뜬다.

local address = require("./lib/address")
type Pc = address.Pc

type Relay = { child: Child?, url: string?, waiting: { (any) -> () }, timeout: any }

local START_TIMEOUT_MS = 8000
-- 페이지가 1분마다 살아 있음을 알린다. 블록이 닫히면 이 시간 뒤에 중계가 스스로 끝난다.
local IDLE = "10m"

local HOME = tern.getenv("HOME") or ""
local BINARIES = {
	HOME .. "/.local/bin/rdp-relay",
	"/opt/homebrew/bin/rdp-relay",
	"/usr/local/bin/rdp-relay",
}

local relays: { [string]: Relay } = {}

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

local function address_for(pc: Pc, url: string): string
	return if pc.user then (url:gsub("/#", "/?user=" .. percent(pc.user):gsub("%%", "%%%%") .. "#", 1)) else url
end

local function settle(relay: Relay, answer: any)
	if relay.timeout then
		relay.timeout:cancel()
		relay.timeout = nil
	end
	local waiting = relay.waiting
	relay.waiting = {}
	for _, reply in waiting do
		reply(answer)
	end
end

local function stop(target: string)
	local relay = relays[target]
	relays[target] = nil
	if relay and relay.child then
		relay.child:kill()
	end
end

local function open(pc: Pc, reply: (any) -> ())
	local function answer(result: any)
		reply(if result.url then { url = address_for(pc, result.url) } else result)
	end
	local running = relays[pc.address]
	if running then
		if running.url then
			answer({ url = running.url })
		else
			table.insert(running.waiting, answer)
		end
		return
	end
	local bin = binary()
	if not bin then
		reply({ error = "중계 프로그램(rdp-relay)이 없습니다. relay/rdp/install.sh 로 설치하세요" })
		return
	end

	local relay: Relay = { child = nil, url = nil, waiting = { answer }, timeout = nil }
	relays[pc.address] = relay
	local argv = { bin, "--target", pc.address, "--exit-with-stdin", "--idle", IDLE }
	local pin = certificates()[pc.address]
	if pin then
		table.insert(argv, "--pin")
		table.insert(argv, pin)
	end
	-- pcall 을 거치면 옵션의 타입을 추론하지 못해 따로 적는다.
	local options: SpawnOptions = {
		stdout = function(line: string)
			local parsed, info = pcall(tern.json.decode, line)
			if not parsed or type(info) ~= "table" then
				return
			end
			if type(info.url) == "string" then
				relay.url = info.url
				settle(relay, { url = info.url })
			elseif type(info.cert) == "string" and relays[pc.address] == relay then
				-- 처음 본 인증서를 기억한다. 다음 중계부터는 다르면 막는다.
				local certs = certificates()
				if not certs[pc.address] then
					certs[pc.address] = info.cert
					tern.kv.set("certs", certs)
				end
			end
		end,
		exit = function(result: any)
			relay.child = nil
			if relays[pc.address] == relay then
				relays[pc.address] = nil
			end
			settle(relay, { error = "중계 프로그램이 끝났습니다 (" .. tostring(result.status) .. ") " .. result.stderr })
		end,
	}
	local ok, child = pcall(tern.process.spawn, argv, options)
	if not ok then
		relays[pc.address] = nil
		settle(relay, { error = tostring(child) })
		return
	end
	relay.child = child
	relay.timeout = tern.timer(START_TIMEOUT_MS, function()
		relay.timeout = nil
		stop(pc.address)
		settle(relay, { error = "중계 프로그램이 응답하지 않습니다" })
	end)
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
			return { error = "목록에 없는 PC 입니다" }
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
			local certs = certificates()
			certs[gone.address] = nil
			tern.kv.set("certs", certs)
			stop(gone.address)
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
	end
	return { error = "알 수 없는 요청" }
end)

tern.on("unload", function()
	for target in table.clone(relays) do
		stop(target)
	end
end)
