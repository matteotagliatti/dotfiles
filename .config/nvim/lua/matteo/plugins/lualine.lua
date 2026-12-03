return {
	"nvim-lualine/lualine.nvim",
	dependencies = {
		"nvim-tree/nvim-web-devicons",
	},
	config = function()
		require("lualine").setup({
			options = {
				-- theme = "auto",
				separator = { left = "", right = "" },
			},
			sections = {
				-- left
				lualine_a = { "mode" },
				lualine_b = { "branch", "diff", "diagnostics" },
				lualine_c = {
					{
						"buffers",
						buffers_color = { active = "PmenuSel" },
					},
				},

				-- right
				lualine_x = {},
				lualine_y = { "filetype" },
				lualine_z = { "progress" },
			},
			extensions = {},
		})
	end,
}
