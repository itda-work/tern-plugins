--!strict
-- 창 쪽: 명령, 단축키, 라우트, 크롬. 핸들러 하나에 50 ms 까지다.

tern.command({
	id = "open",
	title = "__NAME__ 열기",
	run = function(cx)
		cx:new_block("__ID__.main", {}, "beside")
	end,
})
