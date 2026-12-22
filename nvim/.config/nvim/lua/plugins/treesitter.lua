-- Parser list moved from the retired nvim-treesitter master config. The main
-- branch takes parsers by language name; LazyVim installs anything missing.
local ensure_installed = {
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
	"dockerfile",
	"gitignore",
	"java",
	"dart",
	"http",
	"vue",
	"svelte",
	"astro",
	"php",
	"phpdoc",
	"blade",
	"python",
	"go",
	"rust",
	"c",
	"cpp",
	"c_sharp",
	"ruby",
	"zig",
	"prisma",
	"graphql",
	"scss",
	"tlaplus",
	"lean",
	"bend2",
}

return {
	{
		"nvim-treesitter/nvim-treesitter",
		opts = function(_, opts)
			opts.ensure_installed = opts.ensure_installed or {}
			for _, lang in ipairs(ensure_installed) do
				if not vim.tbl_contains(opts.ensure_installed, lang) then
					table.insert(opts.ensure_installed, lang)
				end
			end
			return opts
		end,
	},
}
