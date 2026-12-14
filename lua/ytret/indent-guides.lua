local M = {}

local function is_python_window()
    return vim.bo.filetype == "python"
end

function M.setup()
    require("hlchunk").setup({
        indent = {
            enable = true,
            filter_list = { is_python_window },
        },
    })
end

return M
