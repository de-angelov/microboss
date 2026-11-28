-- Find the nearest TypeScript/JavaScript project marker for an absolute file.
-- Kept independent of server startup so it can be reused by LSP dispatch.
local M = {}

local function dirname(path)
	local dir = path:match("^(.*)/[^/]*$")
	if dir == nil or dir == "" then return "/" end
	return dir
end

local function basename(path)
	return path:match("([^/]+)$") or ""
end

local function exists(path)
	local file = io.open(path, "r")
	if file == nil then return false end
	file:close()
	return true
end

function M.find(bufferPath)
	if type(bufferPath) ~= "string" or bufferPath:sub(1, 1) ~= "/" then
		return nil
	end

	local bufferDir = dirname(bufferPath)
	local current = bufferDir
	while true do
		-- Do not treat dependencies' own manifests as project roots.
		local inNodeModules = current == "/node_modules" or
			current:find("/node_modules/", 1, true) ~= nil or
			basename(current) == "node_modules"
		if not inNodeModules then
			for _, marker in ipairs({"tsconfig.json", "jsconfig.json", "package.json"}) do
				if exists(current .. "/" .. marker) then return current end
			end
		end
		if current == "/" then break end
		current = dirname(current)
	end
	return bufferDir
end

-- Find the nearest Angular workspace independently of the TypeScript root.
function M.findAngular(bufferPath)
	if type(bufferPath) ~= "string" or bufferPath:sub(1, 1) ~= "/" then
		return nil
	end

	local current = dirname(bufferPath)
	while true do
		if exists(current .. "/angular.json") then return current end
		if current == "/" then break end
		current = dirname(current)
	end
	return nil
end

return M
