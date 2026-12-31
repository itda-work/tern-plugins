--!strict
-- 받아쓰기 대화상자를 띄우고, 받은 글을 클립보드에 복사한 뒤 닫는다.
-- 아이패드 키보드의 받아쓰기는 터미널에는 들어가지 않지만 텍스트 필드에는 들어간다.

local MOUNT = "dictation"

tern.command({
	id = "open",
	title = "받아쓰기",
	icon = "mic",
	-- 아이패드에서는 이 키를 설정 › 키보드 › Key row 의 Your keys 에 올려 누른다.
	keys = { "ctrl+alt+m" },
	run = function(cx)
		local pane = cx.session:focused()

		local function back(next_cx: WindowCx)
			if pane and next_cx.session:pane(pane) then
				next_cx.layout:focus(pane)
			end
		end

		tern.ui.unmount(MOUNT)
		tern.ui.mount(MOUNT, {
			slot = "overlay.modal",
			model = {},
			event = function(ev, next_cx)
				if ev.ev == "copy" then
					next_cx:copy(ev.value)
					next_cx:toast("success", "클립보드에 복사했습니다")
				elseif ev.ev ~= "cancel" then
					return
				end
				tern.ui.unmount(MOUNT)
				back(next_cx)
			end,
			closed = function(reason, err, next_cx)
				if reason == "failed" then
					next_cx:toast("error", "받아쓰기 창을 열지 못했습니다", err)
				end
				back(next_cx)
			end,
		})
	end,
})
