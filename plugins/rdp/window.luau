--!strict
-- 명령 팔레트에서 PC 를 골라 블록으로 연다. iPad 에서도 이 파일이 돌고, 중계는 연결된 Mac 의 host.luau 가 띄운다.

local address = require("./lib/address")

local function problem(cx: WindowCx, title: string, answer: any, err: any)
	local why = if type(answer) == "table" and answer.error then answer.error else err
	tern.log.warn(title, tostring(why))
	cx:toast("error", title, tostring(why))
end

local function origin(url: string): string?
	return url:match("^(https?://[^/]+)")
end

local function show(cx: WindowCx, url: string)
	local here = origin(url)
	for _, info in cx.session:panes() do
		if info.url and origin(info.url) == here then
			cx.layout:focus(info.pane)
			return
		end
	end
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

local function connect(cx: WindowCx, host: number, id: string)
	cx.hosts:send(host, { op = "open", id = id }, { timeout_ms = 12000 }):next(function(answer: any, err: any, next_cx: WindowCx?)
		if not next_cx then
			return
		end
		if type(answer) == "table" and type(answer.url) == "string" then
			show(next_cx, answer.url)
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
			next_cx.hosts:send(host, { op = "add", text = text }):next(function(answer: any, err: any, last: WindowCx?)
				if not last then
					return
				end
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
	cx.hosts:send(host, { op = "list" }):next(function(answer: any, err: any, next_cx: WindowCx?)
		if not next_cx then
			return
		end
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
	description = "저장한 주소와 기억한 서버 인증서를 지웁니다",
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
					next_cx.hosts:send(host, { op = "remove", id = item.id }):next(function(answer: any, err: any, last: WindowCx?)
						if not last then
							return
						end
						if type(answer) == "table" and answer.ok then
							last:toast("info", item.label .. " 을(를) 지웠습니다")
						else
							problem(last, "지우지 못했습니다", answer, err)
						end
					end)
				end)
		end)
	end,
})
