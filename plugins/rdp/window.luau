--!strict
-- 명령 팔레트에서 PC 를 골라 블록으로 연다. iPad 에서도 이 파일이 돌고, 중계는 연결된 Mac 의 host.luau 가 띄운다.

local address = require("./lib/address")

local function problem(cx: WindowCx, title: string, answer: any, err: any)
	local why = if type(answer) == "table" and answer.error then answer.error else err
	tern.log.warn(title, tostring(why))
	cx:toast("error", title, tostring(why))
end

-- Tern 이 호스트 쪽을 다시 불러오면 기다리던 답이 오류도 없이 사라진다. 짧게 끊어 다시 묻는다.
-- 여러 번 받아도 결과가 같은 요청에만 쓴다.
local ASK_TIMEOUT_MS = 3000
local ASK_TRIES = 5

type Answered = (any, any, WindowCx) -> ()
local function request(cx: WindowCx, host: number, data: any, done: Answered)
	local function try(try_cx: WindowCx, left: number)
		try_cx.hosts:send(host, data, { timeout_ms = ASK_TIMEOUT_MS }):next(function(answer: any, err: any, next_cx: WindowCx?)
			if not next_cx then
				return
			end
			if err and left > 1 then
				try(next_cx, left - 1)
			else
				done(answer, err, next_cx)
			end
		end)
	end
	try(cx, ASK_TRIES)
end

-- 비밀번호는 이 기기의 키체인에만 둔다. PC 마다 {user, password} 하나다.
local function secret_name(id: string): string
	return "login-" .. tern.sha256(id):sub(1, 40)
end

local function read_login(text: string?): any
	local ok, login = pcall(tern.json.decode, text or "")
	if ok and type(login) == "table" and type(login.user) == "string" and type(login.password) == "string" then
		return { user = login.user, password = login.password }
	end
	return nil
end

local function origin(url: string): string?
	return url:match("^(https?://[^/]+)")
end

local function focus_open(cx: WindowCx, url: string): boolean
	local here = origin(url)
	for _, info in cx.session:panes() do
		if info.url and origin(info.url) == here then
			cx.layout:focus(info.pane)
			return true
		end
	end
	return false
end

local function show(cx: WindowCx, url: string)
	local target = cx.session:focused()
	if tern.runtime.os == "ios" or not target then
		cx:open(url)
		return
	end
	-- 사용자의 블록으로 연다: 공용 저장소를 쓰고 자동화 제어를 바로 놓는다.
	cx.browser
		:call({ op = "open", owner = target, url = url, how = "beside", profile = tern.json.null })
		:next(function(result: BrowserResult?, err: any, next_cx: WindowCx?)
			if not next_cx then
				return
			end
			local block = if result and result.ok then result.ok.block else nil
			if type(block) == "number" then
				next_cx.browser:call({ op = "release", block = block })
			else
				problem(next_cx, "블록을 열지 못했습니다", result, err)
			end
		end)
end

-- 페이지에서 로그인에 성공하면 저장하거나 지우고, 결과를 페이지에 알린다.
local function wait_save(cx: WindowCx, host: number, id: string, ticket: string)
	cx.hosts:send(host, { op = "wait_save", id = id, ticket = ticket }, { timeout_ms = 600000 })
		:next(function(wanted: any)
			if type(wanted) ~= "table" or not (wanted.save or wanted.forget) then
				return
			end
			local login = if wanted.save then read_login(tern.json.encode(wanted)) else nil
			if wanted.save and not login then
				return
			end
			tern.secrets
				.set(secret_name(id), if login then tern.json.encode(login) else nil)
				:next(function(_: any, err: any, next_cx: WindowCx?)
					if not next_cx then
						return
					end
					if err then
						problem(next_cx, "키체인을 바꾸지 못했습니다", nil, err)
					end
					next_cx.hosts:send(host, { op = "save_done", id = id, ticket = ticket, ok = err == nil })
					-- 같은 페이지에서 끊고 다시 로그인하며 바꿀 수 있다.
					wait_save(next_cx, host, id, ticket)
				end)
		end)
end

-- 저장한 비밀번호가 있으면 중계에 맡긴 뒤 블록을 연다. 없거나 읽지 못해도 블록은 연다.
local function open_page(cx: WindowCx, host: number, id: string, url: string, ticket: string)
	local function finish(last: WindowCx)
		show(last, url)
		wait_save(last, host, id, ticket)
	end
	tern.secrets.get(secret_name(id)):next(function(text: string?, err: any, next_cx: WindowCx?)
		if not next_cx then
			return
		end
		if err then
			problem(next_cx, "저장한 비밀번호를 읽지 못했습니다", nil, err)
		end
		local login = read_login(text)
		if not login then
			finish(next_cx)
			return
		end
		request(next_cx, host, { op = "login", id = id, ticket = ticket, login = login }, function(_, _, last)
			finish(last)
		end)
	end)
end

local function connect(cx: WindowCx, host: number, id: string)
	request(cx, host, { op = "open", id = id }, function(answer, err, next_cx)
		if type(answer) == "table" and type(answer.url) == "string" then
			-- 이미 열려 있으면 그 블록으로 간다.
			if not focus_open(next_cx, answer.url) then
				open_page(next_cx, host, id, answer.url, answer.ticket)
			end
		else
			problem(next_cx, "원격 데스크톱을 열지 못했습니다", answer, err)
		end
	end)
end

local function add(cx: WindowCx, host: number)
	cx:prompt({ placeholder = "주소 (예: 192.168.0.10, user@office-pc)", icon = "globe", action = "추가하고 연결" })
		:next(function(text: string?, _err: any, next_cx: WindowCx?)
			if not next_cx or not text or text:match("^%s*$") then
				return
			end
			request(next_cx, host, { op = "add", text = text }, function(answer, err, last)
				if type(answer) == "table" and type(answer.id) == "string" then
					connect(last, host, answer.id)
				else
					problem(last, "PC 를 추가하지 못했습니다", answer, err)
				end
			end)
		end)
end

-- 저장한 PC 목록을 읽어 넘긴다.
local function with_pcs(cx: WindowCx, run: (WindowCx, number, { any }) -> ())
	local host = cx.hosts:current().id
	request(cx, host, { op = "list" }, function(answer, err, next_cx)
		if type(answer) ~= "table" or type(answer.pcs) ~= "table" then
			problem(next_cx, "PC 목록을 읽지 못했습니다", answer, err)
			return
		end
		local items = {}
		for _, pc in answer.pcs do
			table.insert(items, { label = address.label(pc), icon = "globe", id = pc.id })
		end
		run(next_cx, host, items)
	end)
end

tern.command({
	id = "open",
	title = "원격 데스크톱 열기",
	description = "저장한 Windows PC 를 RDP 로 엽니다",
	icon = "globe",
	run = function(cx)
		with_pcs(cx, function(list_cx, host, items)
			if #items == 0 then
				add(list_cx, host)
				return
			end
			table.insert(items, { label = "PC 추가…", icon = "plus", add = true })
			list_cx:pick({ items = items, placeholder = "연결할 PC", icon = "globe", action = "연결" })
				:next(function(item: any, _err: any, next_cx: WindowCx?)
					if not item or not next_cx then
						return
					end
					if item.add then
						add(next_cx, host)
					else
						connect(next_cx, host, item.id)
					end
				end)
		end)
	end,
})

tern.command({
	id = "remove",
	title = "원격 데스크톱 PC 지우기",
	description = "저장한 주소와 비밀번호, 기억한 서버 인증서를 지웁니다",
	icon = "trash",
	run = function(cx)
		with_pcs(cx, function(list_cx, host, items)
			if #items == 0 then
				list_cx:toast("info", "저장한 PC 가 없습니다")
				return
			end
			list_cx:pick({ items = items, placeholder = "지울 PC", icon = "trash", action = "지우기" })
				:next(function(item: any, _err: any, next_cx: WindowCx?)
					if not item or not next_cx then
						return
					end
					request(next_cx, host, { op = "remove", id = item.id }, function(answer, err, last)
						if type(answer) ~= "table" or not answer.ok then
							problem(last, "지우지 못했습니다", answer, err)
							return
						end
						tern.secrets.set(secret_name(item.id), nil):next(function(_: any, why: any, done_cx: WindowCx?)
							if done_cx and why then
								problem(done_cx, "저장한 비밀번호를 지우지 못했습니다", nil, why)
							elseif done_cx then
								done_cx:toast("info", item.label .. " 을(를) 지웠습니다")
							end
						end)
					end)
				end)
		end)
	end,
})
