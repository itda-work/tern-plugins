--!strict
-- 사용자가 적은 "[사용자@]주소[:포트]" 를 읽는다.

export type Pc = { id: string, address: string, user: string? }

local address = {}

function address.parse(text: string): Pc?
	local s = text:match("^%s*(.-)%s*$") or ""
	-- 도메인\사용자, 사용자@도메인 도 되도록 마지막 @ 에서 나눈다.
	local user, host = s:match("^(.+)@([^@]+)$")
	host = host or s
	local name, port = host:match("^([%w%.%-]+):(%d+)$")
	name = name or host:match("^[%w%.%-]+$")
	if not name or name:sub(1, 1) == "-" then
		return nil
	end
	local n = if port then tonumber(port) else 3389
	if not n or n < 1 or n > 65535 then
		return nil
	end
	local full = name:lower() .. ":" .. n
	return { id = (if user then user .. "@" else "") .. full, address = full, user = user }
end

function address.label(pc: Pc): string
	return (pc.id:gsub(":3389$", ""))
end

return address
