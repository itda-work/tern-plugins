--!strict
-- 호스트 쪽: 블록과 렌즈. 페인이 도는 기계에서 돌고, 핸들러 하나에 2 초까지다.

local ui = tern.ui

type State = { count: number }

tern.block.define("main", {
	init = function(_cx, _args, saved): State
		return { count = if saved then saved.count else 0 }
	end,
	view = function(state: State)
		return { main = ui.text("Count: " .. state.count) }
	end,
	key = function(state: State, key)
		if key.text == "+" then
			state.count += 1
			return true
		end
		return false
	end,
	save = function(state: State)
		return { count = state.count }
	end,
})
