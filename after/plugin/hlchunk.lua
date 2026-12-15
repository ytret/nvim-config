local function is_python_window() return vim.bo.filetype == "python" end

vim.api.nvim_create_autocmd("FileType", {
    pattern = "python",
    once = true,
    callback = function()
        require("hlchunk").setup({
            indent = {
                enable = true,
                filter_list = { is_python_window },
                style = function() return vim.o.background == "light" and "#d8d8d8" or "#383838" end,
            },
        })
    end,
})
