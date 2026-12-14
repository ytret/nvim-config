require("nvim-treesitter").install({
    "bash",
    "c",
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
vim.api.nvim_create_autocmd("FileType", {
    pattern = {
        "bash",
        "c",
        "cpp",
        "dts",
        "lua",
        "make",
        "python",
        "sh",
    },
    callback = function(_)
        -- vim.wo[0][0] ???
        vim.opt.foldmethod = "expr"
        vim.opt.foldexpr = "v:lua.vim.treesitter.foldexpr()"
        vim.opt.foldlevel = 99
        vim.opt.foldlevelstart = 99
    end,
})
