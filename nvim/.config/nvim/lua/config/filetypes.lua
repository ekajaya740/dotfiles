-- Filetype detection and treesitter wiring for languages Neovim does not map
-- by itself. The parser entries run on `User TSUpdate` because nvim-treesitter
-- main reloads its parser table before every install/update.

vim.filetype.add({
	extension = { bend = "bend" },
})

-- Bend 2's grammar is named `bend2`; the filetype is `bend`.
vim.treesitter.language.register("bend2", "bend")
vim.treesitter.language.register("tlaplus", "tla")

-- Pre-register installed parsers so a Telescope preview can start treesitter
-- before nvim-treesitter's filetype map has loaded (avoids a nil tree).
for _, lang in ipairs({
	"json",
	"javascript",
	"typescript",
	"tsx",
	"yaml",
	"html",
	"css",
	"markdown",
	"markdown_inline",
	"bash",
	"lua",
	"vim",
	"python",
	"go",
	"rust",
	"java",
	"php",
	"ruby",
	"c",
	"cpp",
	"c_sharp",
	"dockerfile",
	"gitignore",
	"vue",
	"svelte",
	"astro",
	"dart",
	"zig",
	"prisma",
	"graphql",
	"scss",
	"http",
	"blade",
	"phpdoc",
	"tlaplus",
	"lean",
	"bend2",
}) do
	pcall(vim.treesitter.language.add, lang)
end

-- nvim-treesitter main ships `tlaplus`; Lean and Bend 2 are not in its table.
vim.api.nvim_create_autocmd("User", {
	pattern = "TSUpdate",
	callback = function()
		local parsers = require("nvim-treesitter.parsers")
		parsers.lean = {
			install_info = {
				url = "https://github.com/Julian/tree-sitter-lean",
				revision = "eb87b4b1387e7962652075f5d1506119a8dfdea4",
				queries = "queries",
			},
			tier = 2,
		}
		parsers.bend2 = {
			install_info = {
				url = "https://github.com/davidawad/tree-sitter-bend2",
				revision = "8ad225d157f7409b59c995a11a86908123b9b20c",
				queries = "queries/bend2",
			},
			tier = 2,
		}
	end,
})

-- TLC model configs. `*.cfg` is shared with many tools, so only claim files
-- that look like TLA+ configs or sit beside a `.tla` module.
local tla_cfg_keywords = {
	ALIAS = true,
	CHECK_DEADLOCK = true,
	CONSTANT = true,
	CONSTANTS = true,
	CONSTRAINT = true,
	INIT = true,
	INVARIANT = true,
	INVARIANTS = true,
	NEXT = true,
	PROPERTIES = true,
	PROPERTY = true,
	SPECIFICATION = true,
	SYMMETRY = true,
	VIEW = true,
}

---@param path string
---@return string?
local function tla_cfg(path)
	local file = io.open(path, "r")
	if file then
		for _ = 1, 40 do
			local line = file:read("*l")
			if not line then
				break
			end
			if line:match("^%s*\\%*") then
				file:close()
				return "tla_cfg"
			end
			local key = line:match("^%s*([A-Z_]+)")
			if key and tla_cfg_keywords[key] then
				file:close()
				return "tla_cfg"
			end
		end
		file:close()
	end
end

vim.filetype.add({
	pattern = { [".*%.cfg"] = tla_cfg },
})
