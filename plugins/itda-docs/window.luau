--!strict
-- 마크다운 열기를 itda-docs 뷰어(브라우저 블록)로 돌린다. 서버는 문서가 있는 기계의 호스트 쪽(host.luau)이 띄운다.
-- iPad 의 Tern 에서도 이 파일이 돈다. 거기서는 프로세스와 cx.browser 를 쓸 수 없다.

local policy = require("./lib/policy")

type Document = { path: string, host: number }

local IOS = tern.runtime.os == "ios"

-- 이 창에서 연 뷰어의 주소와 문서.
local documents: { [string]: Document } = {}
local opening: { [string]: boolean } = {}

local function enabled(): boolean
	return tern.kv.get("enabled") ~= false
end

local function fall_back(cx: WindowCx, path: string, how: How, why: string)
	tern.log.warn("itda-docs viewer failed", path, why)
	cx:toast("warning", "itda-docs 로 열지 못해 Tern 편집기로 엽니다", why)
	cx:open(path, how)
end

local function pane_showing(cx: WindowCx, url: string): number?
	for _, info in cx.session:panes() do
		if info.url and policy.same_document(url, info.url) then
			return info.pane
		end
	end
	return nil
end

local function show(cx: WindowCx, doc: Document, url: string, owner: number?, how: How)
	documents[url] = doc
	local shown = pane_showing(cx, url)
	if shown then
		cx.layout:focus(shown)
		return
	end
	if owner and cx.session:pane(owner) and cx.session:focused() ~= owner then
		cx.layout:focus(owner)
	end
	if IOS then
		cx:open(url)
		return
	end
	local target = cx.session:focused()
	if not target then
		fall_back(cx, doc.path, how, "옆에 열 블록이 없습니다")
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
			if not next_cx then
				return
			end
			local block = if result and result.ok then result.ok.block else nil
			if type(block) ~= "number" then
				local why = if result and result.error then result.error.message else tostring(err)
				fall_back(next_cx, doc.path, how, why)
				return
			end
			documents[url] = doc
			-- 자동화 대상이 아니라 사용자의 블록으로 돌려준다.
			next_cx.browser:call({ op = "release", block = block })
			if how == "tab" then
				next_cx.layout:move_to_new_tab(block)
			end
		end)
end

local function open_viewer(cx: WindowCx, doc: Document, how: How)
	local key = doc.host .. ":" .. doc.path
	if opening[key] then
		return
	end
	opening[key] = true
	local owner = cx.session:focused()
	cx.hosts
		:send(doc.host, { op = "open", path = doc.path }, { timeout_ms = 12000 })
		:next(function(answer: any, err: any, next_cx: WindowCx?)
			opening[key] = nil
			if not next_cx then
				return
			end
			if type(answer) == "table" and type(answer.url) == "string" then
				show(next_cx, doc, answer.url, owner, how)
			else
				local why = if type(answer) == "table" and answer.error then answer.error else err
				fall_back(next_cx, doc.path, how, tostring(why))
			end
		end)
end

local function host_named(cx: WindowCx, name: string): ManagedHost?
	for _, host in cx.hosts:list() do
		if host.name == name and host.state == "connected" then
			return host
		end
	end
	return nil
end

tern.route.open(function(req, cx)
	if not policy.claims(req) or not enabled() then
		return nil
	end
	local host = host_named(cx, req.host)
	-- iPad 안의 파일에는 서버를 띄울 호스트가 없다.
	if not host or (IOS and host.kind == "local") then
		return nil
	end
	open_viewer(cx, { path = req.path, host = host.id }, req.how)
	return { handled = true }
end)

-- 이 창에서 사라진 문서를 알린다. 다른 창에 떠 있을 수 있으므로 끝낼지는 호스트가 정한다.
tern.on("pane_closed", function(_ev: PaneLifecycleEvent, cx: WindowCx)
	local gone: { [number]: { string } } = {}
	for url, doc in table.clone(documents) do
		if not pane_showing(cx, url) then
			documents[url] = nil
			local paths = gone[doc.host] or {}
			table.insert(paths, doc.path)
			gone[doc.host] = paths
		end
	end
	for host, paths in gone do
		cx.hosts:send(host, { op = "closed", paths = paths })
	end
end)

-- 포커스된 블록이 보여 주는 마크다운.
local function focused_document(cx: WindowCx): Document?
	local pane = cx.session:focused()
	local info = if pane then cx.session:pane(pane) else nil
	if not info then
		return nil
	end
	if info.url then
		for url, doc in documents do
			if policy.same_document(url, info.url) then
				return doc
			end
		end
	elseif info.kind == "file" and info.path and policy.is_markdown(info.path) then
		return { path = info.path, host = cx.hosts:current().id }
	end
	return nil
end

local function has_document(cx: WindowCx): boolean
	return focused_document(cx) ~= nil
end

tern.command({
	id = "view",
	title = "itda-docs 뷰어로 보기",
	icon = "file",
	available = has_document,
	run = function(cx)
		local doc = focused_document(cx)
		if doc then
			open_viewer(cx, doc, "beside")
		end
	end,
})

tern.command({
	id = "source",
	title = "Tern 편집기로 원문 열기",
	icon = "file",
	available = has_document,
	run = function(cx)
		local doc = focused_document(cx)
		if doc then
			cx:open(doc.path, "beside")
		end
	end,
})

tern.command({
	id = "app",
	title = "itda-docs 앱에서 열기",
	icon = "file",
	-- 다른 기기에서 누르면 그 자리에 없는 화면에 창이 뜬다.
	available = function(cx)
		return not IOS and cx.hosts:current().kind == "local" and has_document(cx)
	end,
	run = function(cx)
		local doc = focused_document(cx)
		if not doc then
			return
		end
		cx.hosts:send(doc.host, { op = "app", path = doc.path }):next(function(answer: any, err: any, next_cx: WindowCx?)
			local why = if type(answer) == "table" then answer.error else err
			if why and next_cx then
				next_cx:toast("error", "itda-docs 앱에서 열지 못했습니다", tostring(why))
			end
		end)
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
