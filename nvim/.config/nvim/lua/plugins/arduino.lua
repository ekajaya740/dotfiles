local maps = {
	{ "<Leader>ac", ":InoCheck<CR>", "Compile and verify sketch" },
	{ "<Leader>au", ":InoUpload<CR>", "Upload sketch to board" },
	{ "<Leader>ar", ":InoUploadReset<CR>", "Upload with manual reset" },
	{ "<Leader>am", ":InoMonitor<CR>", "Open serial monitor" },
	{ "<Leader>as", ":InoStatus<CR>", "Show board, port, and FQBN status" },
	{ "<Leader>al", ":InoLib<CR>", "Open library manager" },
	{ "<Leader>ag", ":InoGUI<CR>", "Set board and port" },
	{ "<Leader>ap", ":InoSelectPort<CR>", "Select port" },
	{ "<Leader>ab", ":InoSelectBoard<CR>", "Select board" },
}

local function set_buffer_maps(buf)
	for _, map in ipairs(maps) do
		vim.keymap.set("n", map[1], map[2], {
			buffer = buf,
			silent = true,
			desc = map[3],
		})
	end
end

return {
	"yuukiflow/Arduino-Nvim",
	ft = "arduino",
	dependencies = {
		"nvim-telescope/telescope.nvim",
	},
	opts = {
		picker_backend = "telescope",
		-- Keep the plugin's global <Esc> and <Leader>a* maps out of other buffers.
		use_default_keymaps = false,
	},
	config = function(_, opts)
		require("Arduino-Nvim").setup(opts)

		-- The plugin still installs a global <Esc> map when setup runs.
		pcall(vim.keymap.del, "n", "<Esc>")

		if vim.bo.filetype == "arduino" then
			set_buffer_maps(vim.api.nvim_get_current_buf())
		end

		local group = vim.api.nvim_create_augroup("ArduinoNvimBufferMaps", { clear = true })
		vim.api.nvim_create_autocmd("FileType", {
			group = group,
			pattern = "arduino",
			callback = function(args)
				set_buffer_maps(args.buf)
			end,
		})
	end,
}
