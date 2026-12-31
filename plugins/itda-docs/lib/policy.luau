--!strict
-- 어떤 열기 요청을 itda-docs 가 맡을지 정한다. 부수 효과가 없다.

local policy = {}

-- cli 는 넣지 않는다: EDITOR='tern open --wait' 로 쓰는 편집이 뷰어로 새면
-- 명령이 실패한다. carly 는 에이전트가 읽고 고치려고 여는 것이라 뺀다.
local ORIGINS: { [string]: boolean } = {
	palette = true,
	files = true,
	drop = true,
	link = true,
	system = true,
}

function policy.is_markdown(path: string): boolean
	local ext = string.match(string.lower(path), "%.([^./]+)$")
	return ext == "md" or ext == "markdown"
end

function policy.claims(req: OpenRequest): boolean
	return policy.is_markdown(req.path)
		and ORIGINS[req.origin] == true
		-- 줄 번호가 붙은 링크는 원문의 그 줄을 보려는 것이다.
		and req.line == nil
		-- 파일 블록 안에서 갈아 끼우는 열기는 편집 흐름이다.
		and req.how ~= "replace"
end

return policy
