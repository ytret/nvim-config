local hooks = require("ibl.hooks")
local indent = require("ibl.indent")

local M = {}

local function extend_blank_line(_, bufnr, row, whitespace)
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1]
    if row == 0 or not line or line:find("%S") then
        return whitespace
    end

    -- Keep the previous block's guides when an empty line is followed by a dedent.
    local previous = vim.api.nvim_buf_call(bufnr, function() return vim.fn.prevnonblank(row) end)
    if previous == 0 then
        return whitespace
    end

    local previous_line = vim.api.nvim_buf_get_lines(bufnr, previous - 1, previous, false)[1]
    local options = vim.bo[bufnr]
    local previous_indent = indent.get(previous_line:match("^[ \t]*"), {
        shiftwidth = options.shiftwidth,
        tabstop = options.tabstop,
        vartabstop = options.vartabstop,
    }, true)
    while #previous_indent > 0 and not indent.is_indent(previous_indent[#previous_indent]) do
        table.remove(previous_indent)
    end
    if #previous_indent > #whitespace then
        return previous_indent
    end
    return whitespace
end

function M.setup()
    hooks.register(hooks.type.ACTIVE, function(bufnr) return vim.bo[bufnr].filetype == "python" end)
    hooks.register(hooks.type.WHITESPACE, extend_blank_line)
    require("ibl").setup({ scope = { enabled = false } })
end

return M
