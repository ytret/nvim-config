local context = require("treesitter-context")

local max_lines = 1

context.setup({
    enable = true,
    max_lines = max_lines,
    multiline_threshold = 1,
    trim_scope = "inner",
    on_attach = function(buf)
        return vim.tbl_contains({
            "bash",
            "c",
            "cpp",
            "go",
            "javascript",
            "lua",
            "make",
            "python",
            "rust",
            "sh",
        }, vim.bo[buf].filetype)
    end,
})

local function resize(delta)
    max_lines = math.max(1, max_lines + delta)
    context.setup({ enable = context.enabled(), max_lines = max_lines })
end

vim.keymap.set("n", "<leader>c]", function() resize(1) end, { desc = "Show more code context" })
vim.keymap.set("n", "<leader>c[", function() resize(-1) end, { desc = "Show less code context" })
vim.keymap.set("n", "<leader>cl", "<cmd>TSContext toggle<cr>", { desc = "Toggle code context" })
