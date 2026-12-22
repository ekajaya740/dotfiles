-- TLA+ formatting without enabling conform. LazyVim's formatter registry is
-- the same path LazyVim's save hook and <leader>fm use, so this stays scoped
-- to `tla` buffers and leaves every other filetype on its LSP formatter.

local function tlafmt(buf)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local result = vim.system({ "tlafmt", "--stdin" }, {
		stdin = table.concat(lines, "\n") .. "\n",
		text = true,
	}):wait(3000)

	if result.code ~= 0 then
		error(result.stderr ~= "" and result.stderr or ("tlafmt exited " .. result.code))
	end

	vim.lsp.util.apply_text_edits({
		{
			range = {
				start = { line = 0, character = 0 },
				["end"] = { line = #lines, character = 0 },
			},
			newText = result.stdout,
		},
	}, buf, "utf-16")
end

LazyVim.format.register({
	name = "tlafmt",
	priority = 100,
	primary = true,
	format = tlafmt,
	sources = function(buf)
		if vim.bo[buf].filetype == "tla" and vim.fn.executable("tlafmt") == 1 then
			return { "tlafmt" }
		end
		return {}
	end,
})
