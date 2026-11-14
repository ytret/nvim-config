local rm = require("render-markdown")

rm.setup({
    enabled = false, -- do not immediately render files on opening
    anti_conceal = { enabled = false },
})

vim.keymap.set({"n"}, "<leader>rm", rm.buf_toggle)
