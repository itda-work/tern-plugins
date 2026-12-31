--!strict
-- 받아쓰기 대화상자. 글은 이 창 안에만 있고 복사할 때 한 번 창 쪽으로 보낸다.

local text = ""

local function button(ui: PaneUI, key: string, label: string)
	ui.el(key, "buttons", "button")
	ui.text(key, label)
	ui.bind(key, "click")
end

local function copy(ui: PaneUI)
	if text:match("%S") then
		ui.send("text", "copy", text)
	else
		ui.focus("text")
	end
end

local program: PaneProgram<any> = {
	mount = function(ui)
		ui.el("shade", "", "div")
		ui.classes("shade", "shade")
		ui.el("card", "shade", "div")
		ui.classes("card", "card")
		ui.attr("card", "role", "dialog")
		ui.attr("card", "aria-label", "받아쓰기")

		ui.el("text", "card", "textarea")
		ui.attr("text", "placeholder", "키보드의 마이크를 누르고 말하세요")
		ui.attr("text", "aria-label", "받아쓴 글")
		ui.bind("text", "input")
		ui.shortcut("text", "cmd+enter", "copy")
		ui.shortcut("text", "ctrl+enter", "copy")

		ui.el("buttons", "card", "div")
		ui.classes("buttons", "buttons")
		button(ui, "cancel", "취소")
		button(ui, "copy", "복사")
		ui.classes("copy", "primary")

		ui.layer("shade", "modal", { focus = "text" })
	end,

	event = function(ui, ev)
		if ev.key == "text" and ev.ev == "input" then
			text = ev.value
		elseif ev.key == "cancel" and ev.ev == "click" then
			ui.send("card", "cancel", "")
		elseif (ev.key == "copy" and ev.ev == "click") or (ev.ev == "shortcut" and ev.value == "copy") then
			copy(ui)
		end
	end,
}

return program
