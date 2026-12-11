require("ytret.remap")

local function feed(keys)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "xt", false)
end

describe("Alt-D on the command line", function()
    local line, pos

    before_each(function()
        line, pos = nil, nil
        vim.keymap.set("c", "<F12>", function()
            line, pos = vim.fn.getcmdline(), vim.fn.getcmdpos()
        end)
    end)

    after_each(function() vim.keymap.del("c", "<F12>") end)

    it("deletes through the next word and keeps the prompt and cursor in place", function()
        feed(":é --世界 tail<Home><Right><M-d><F12><Esc>")
        assert.equals("é tail", line)
        assert.equals(#"é" + 1, pos)
    end)

    it("keeps the prompt open at the end of the line", function()
        feed(":echo<End><M-d><F12><Esc>")
        assert.equals("echo", line)
        assert.equals(5, pos)
    end)
end)

describe("backspace in replace mode", function()
    before_each(function() vim.api.nvim_buf_set_lines(0, 0, -1, false, { "abcd" }) end)

    it("insert mode still deletes a single char", function()
        vim.api.nvim_win_set_cursor(0, { 1, 2 })
        feed("i<BS><Esc>")
        assert.equals("acd", vim.api.nvim_get_current_line())
    end)

    it("replace mode restores replaced chars like vanilla <BS>", function()
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        feed("RX<BS><Esc>")
        assert.equals(
            "abcd",
            vim.api.nvim_get_current_line(),
            "expected replaced char restored, not deleted"
        )
        assert.equals(0, vim.api.nvim_win_get_cursor(0)[2])
    end)

    it("virtual replace mode restores replaced chars like vanilla <BS>", function()
        vim.api.nvim_win_set_cursor(0, { 1, 0 })
        feed("gRX<BS><Esc>")
        assert.equals(
            "abcd",
            vim.api.nvim_get_current_line(),
            "expected replaced char restored, not deleted"
        )
        assert.equals(0, vim.api.nvim_win_get_cursor(0)[2])
    end)
end)
