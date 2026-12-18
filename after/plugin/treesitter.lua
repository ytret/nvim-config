require("nvim-treesitter").install({
    "bash",
    "c",
    "commonlisp",
    "cpp",
    "go",
    "javascript",
    "lua",
    "make",
    "python",
    "rust",
})

vim.api.nvim_create_autocmd("FileType", {
    callback = function(args) pcall(vim.treesitter.start, args.buf) end,
})

local foldexpr = "v:lua.vim.treesitter.foldexpr()"

vim.api.nvim_create_autocmd("FileType", {
    pattern = {
        "bash",
        "c",
        "cpp",
        "dts",
        "lisp",
        "lua",
        "make",
        "python",
        "sh",
    },
    callback = function()
        vim.opt.foldmethod = "expr"
        vim.opt.foldexpr = foldexpr
        vim.opt.foldlevel = 99
        vim.opt.foldlevelstart = 99
    end,
})

vim.api.nvim_create_autocmd("VimEnter", {
    once = true,
    desc = "Refresh Tree-sitter folds after startup",
    callback = vim.schedule_wrap(function()
        -- Neovim clears Tree-sitter's fold cache during VimEnter. Invalidate the
        -- window's folds too so it reads the rebuilt cache on the next redraw.
        for _, win in ipairs(vim.api.nvim_list_wins()) do
            local opts = vim.wo[win][0]
            if opts.foldmethod == "expr" and opts.foldexpr == foldexpr then
                opts.foldexpr = foldexpr
            end
        end
    end),
})
