local M = {}

local fzf_actions = require("fzf-lua.actions")
local fzf_lua = require("fzf-lua")
local fzf_path = require("fzf-lua.path")
local fzf_utils = require("fzf-lua.utils")
local fzf_win = require("fzf-lua.win")
local tabs = require("ytret.tabs")
local window_picker = require("yt-window-picker")
local yt_path = require("ytret.path")
local uv = vim.uv or vim.loop

---Grab the current fzf-lua TUI state (fullscreen, preview position & size, preview hidden)
---before the picker closes. Returns nil if no fzf window is open.
local function siphon_winopts()
    local w = fzf_win.__SELF()
    if not w then
        return nil
    end
    local layout = w:normalize_preview_layout()
    local preview = vim.deepcopy(w.winopts.preview)
    local direction = (layout.pos == "up" or layout.pos == "down") and "vertical" or "horizontal"
    -- Preserve flex and its threshold, updating only the active orientation's position/size.
    preview[direction] = layout.str
    preview.hidden = not not w.preview_hidden
    return {
        fullscreen = not not w.fullscreen,
        preview = preview,
    }
end

---Apply previously-siphoned TUI state onto an opts table (mutates opts.winopts).
local function apply_winopts(opts, state)
    if not state then
        return
    end
    opts.winopts = opts.winopts or {}
    opts.winopts.fullscreen = state.fullscreen
    opts.winopts.preview = vim.tbl_deep_extend("force", opts.winopts.preview or {}, state.preview)
end

---Restart through fzf-lua so colors, live reloads and filter actions stay intact.
local function toggle_grep_sort(_, action_opts)
    local args = vim.deepcopy(action_opts.__call_opts or {})
    args.resume = true
    args._path_sorted = not action_opts._path_sorted
    args._unsorted_rg_opts = action_opts._unsorted_rg_opts or action_opts.rg_opts
    -- Default rg_opts ends in -e: its next argument must remain the search pattern.
    args.rg_opts = (args._path_sorted and "--sort=path " or "") .. args._unsorted_rg_opts
    args.fzf_opts = args.fzf_opts or {}
    args.fzf_opts["--no-sort"] = args._path_sorted
    apply_winopts(args, siphon_winopts())
    args.winopts = args.winopts or {}
    -- Start from the plain title: fzf-lua will rebuild h/i/f flags on restart.
    local title = action_opts._unsorted_title or action_opts.winopts.title
    if type(title) == "table" then
        title = title[1][1]
    end
    args._unsorted_title = title or "Grep"
    args.winopts.title = args._path_sorted
            and {
                { args._unsorted_title, action_opts.hls.title },
                { " s ", action_opts.hls.title_flags },
            }
        or args._unsorted_title
    action_opts.__call_fn(args)
end

local function has_real_target(selected, action_opts)
    if not selected or not selected[1] or selected[1] == "" then
        return false
    end

    local ok, entry = pcall(fzf_path.entry_to_file, selected[1], action_opts, action_opts._uri)
    if not ok or not entry then
        return false
    end

    if entry.uri then
        return true
    end

    if entry.bufnr and vim.api.nvim_buf_is_valid(entry.bufnr) then
        return true
    end

    local fullpath = entry.bufname or entry.path
    if not fullpath or fullpath == "" then
        return false
    end

    if not fzf_path.is_absolute(fullpath) then
        fullpath = fzf_path.join({
            action_opts.cwd or action_opts._cwd or fzf_utils.cwd(),
            fullpath,
        })
    end

    return uv.fs_stat(fullpath) ~= nil
end

local function with_picked_window(open_action)
    return function(selected, action_opts)
        if not has_real_target(selected, action_opts) then
            return
        end

        local target = window_picker.pick_window()
        if not target then
            return
        end

        vim.api.nvim_set_current_win(target)
        open_action(selected, action_opts)
    end
end

local function with_picked_tab(open_action)
    return function(selected, action_opts)
        if not has_real_target(selected, action_opts) then
            return
        end
        tabs.open_in_picked_tab(function() open_action(selected, action_opts) end)
    end
end

local function lsp_file_edit_prefer_rel(selected, action_opts)
    if not selected or #selected ~= 1 then
        return fzf_actions.file_edit(selected, action_opts)
    end

    local ok, entry = pcall(fzf_path.entry_to_file, selected[1], action_opts, action_opts._uri)
    if not ok or not entry then
        return fzf_actions.file_edit(selected, action_opts)
    end

    local abs_path
    if entry.uri and entry.uri:match("^file://") then
        abs_path = vim.uri_to_fname(entry.uri)
    elseif entry.path and fzf_path.is_absolute(entry.path) then
        abs_path = entry.path
    end

    if not abs_path or abs_path == "" then
        return fzf_actions.file_edit(selected, action_opts)
    end

    if not fzf_utils.is_term_buffer(0) then
        vim.cmd("normal! m`")
    end

    local target_bufnr = yt_path.bufadd_prefer_rel(abs_path)
    if target_bufnr == 0 or not yt_path.set_buf_listed(target_bufnr) then
        return fzf_actions.file_edit(selected, action_opts)
    end

    if entry.line > 0 or entry.col > 0 then
        pcall(vim.api.nvim_win_set_cursor, 0, {
            math.max(1, entry.line),
            math.max(0, entry.col - 1),
        })
    end

    if not action_opts.no_action_zz and not fzf_utils.is_term_buffer(0) then
        vim.cmd("norm! zvzz")
    end
end

local function symbol_picker_opts(prompt, cwd)
    return {
        cwd = cwd,
        prompt = prompt,
        previewer = "builtin",
        _fmt = { from = function(entry) return (entry:gsub("\t.*$", "")) end },
        fzf_opts = {
            ["--delimiter"] = "\t",
            ["--with-nth"] = "2..",
            -- Match the name field (or the path for a workspace file header).
            ["--nth"] = "-1",
            ["--tabstop"] = "1",
            ["--multi"] = true,
            ["--no-sort"] = true,
        },
        actions = {
            ["enter"] = lsp_file_edit_prefer_rel,
            ["ctrl-t"] = with_picked_tab(lsp_file_edit_prefer_rel),
        },
    }
end

local function filter_symbols(contents, opts)
    local function open(query, match_labels, state)
        local args = vim.deepcopy(opts)
        args.query = query
        if match_labels then
            args.prompt = args.prompt:gsub("> $", " (Labels)> ")
            args.fzf_opts["--nth"] = ".."
        end
        apply_winopts(args, state)
        args.actions["alt-k"] = {
            fn = function(_, action_opts)
                open(action_opts.last_query, not match_labels, siphon_winopts())
            end,
            reuse = true,
            desc = match_labels and "match symbol names" or "match symbol labels",
        }
        return fzf_lua.fzf_exec(contents, args)
    end
    return open(nil, false)
end

function M.document_symbols()
    local method = "textDocument/documentSymbol"
    local bufnr = vim.api.nvim_get_current_buf()
    if #vim.lsp.get_clients({ bufnr = bufnr, method = method }) == 0 then
        vim.notify("LSP: no document symbol provider", vim.log.levels.INFO)
        return
    end

    local win = vim.api.nvim_get_current_win()
    local cwd = vim.fn.getcwd()
    local tick = vim.api.nvim_buf_get_changedtick(bufnr)
    local uri = vim.uri_from_bufnr(bufnr)
    vim.lsp.buf_request_all(bufnr, method, { textDocument = { uri = uri } }, function(responses)
        if
            vim.api.nvim_get_current_win() ~= win
            or vim.api.nvim_get_current_buf() ~= bufnr
            or vim.api.nvim_buf_get_changedtick(bufnr) ~= tick
        then
            return
        end

        local icons = require("fzf-lua.config").globals["lsp.document_symbols"].symbol_icons
        local symbols = require("ytret.symbols")
        local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
        local entries = {}
        local function append(branch, prefix, encoding)
            for i, symbol in ipairs(branch) do
                local last = i == #branch
                local pos = symbol.selectionRange.start
                local col =
                    vim.str_byteindex(lines[pos.line + 1] or "", encoding, pos.character, false)
                local kind = vim.lsp.protocol.SymbolKind[symbol.kind] or "Unknown"
                local icon = icons[kind] and icons[kind] .. " " or ""
                local label = ("%s%s[%s%s]\t%s"):format(
                    prefix,
                    last and "└─ " or "├─ ",
                    icon,
                    kind,
                    (symbol.name:gsub("[%c]", " "))
                )
                table.insert(entries, ("%s:%d:%d:\t%s"):format(uri, pos.line + 1, col + 1, label))
                if symbol.children then
                    append(symbol.children, prefix .. (last and "   " or "│  "), encoding)
                end
            end
        end

        for id, response in vim.spairs(responses) do
            local client = vim.lsp.get_client_by_id(id)
            if client and type(response.result) == "table" then
                append(symbols.document_tree(response.result), "", client.offset_encoding)
            end
        end
        if #entries == 0 then
            vim.notify("LSP: no document symbols found", vim.log.levels.INFO)
            return
        end
        filter_symbols(entries, symbol_picker_opts("Document Symbols> ", cwd))
    end)
end

local function workspace_symbol_entries(responses, cwd)
    local files = {}
    for _, response in pairs(responses) do
        local symbols = type(response.result) == "table" and response.result or {}
        for _, symbol in ipairs(symbols) do
            local uri = symbol.location.uri
            local range = symbol.location.range
            files[uri] = files[uri] or {}
            table.insert(files[uri], {
                symbol = symbol,
                line = range and range.start.line + 1 or 1,
                col = range and range.start.character + 1 or 1,
            })
        end
    end

    local entries = {}
    for uri, locations in vim.spairs(files) do
        table.sort(locations, function(a, b)
            if a.line ~= b.line then
                return a.line < b.line
            end
            if a.col ~= b.col then
                return a.col < b.col
            end
            return a.symbol.name < b.symbol.name
        end)

        local path = vim.uri_to_fname(uri)
        local label = (uri:match("^file://") and vim.fs.relpath(cwd, path)) or path
        table.insert(entries, ("%s:1:1:\t%s"):format(uri, label:gsub("[%c]", " ")))
        for i, location in ipairs(locations) do
            local symbol = location.symbol
            local branch = i == #locations and "└─ " or "├─ "
            local container = symbol.containerName
            local kind = vim.lsp.protocol.SymbolKind[symbol.kind] or "Unknown"
            local label = ("%s[%s]"):format(branch, kind)
            if container and container ~= "" then
                label = label .. " " .. container:gsub("[%c]", " ") .. " ›"
            end
            table.insert(
                entries,
                ("%s:%d:%d:\t%s\t%s"):format(
                    uri,
                    location.line,
                    location.col,
                    label,
                    (symbol.name:gsub("[%c]", " "))
                )
            )
        end
    end
    return entries
end

local function workspace_symbols_picker(bufnr, cwd, query, live)
    local method = "workspace/symbol"
    local clients = vim.lsp.get_clients({ bufnr = bufnr, method = method })
    if #clients == 0 then
        vim.notify("LSP: no workspace symbol provider", vim.log.levels.INFO)
        return
    end

    local stop_request
    local function cancel_request()
        if stop_request then
            stop_request()
            stop_request = nil
        end
    end

    local function contents(search)
        return function(write)
            cancel_request()
            local active, cancel = true, nil
            stop_request = function()
                active = false
                if cancel then
                    cancel()
                end
                write(nil)
            end
            -- fzf-lua can call the data producer from a fast event.
            vim.schedule(function()
                if not active then
                    return
                end
                if #vim.lsp.get_clients({ bufnr = bufnr, method = method }) == 0 then
                    cancel_request()
                    return
                end
                cancel = vim.lsp.buf_request_all(
                    bufnr,
                    method,
                    { query = search },
                    function(results)
                        if not active then
                            return
                        end
                        stop_request = nil
                        for _, entry in ipairs(workspace_symbol_entries(results, cwd)) do
                            write(entry)
                        end
                        write(nil)
                    end
                )
            end)
        end
    end

    local opts = symbol_picker_opts("Workspace Symbols> ", cwd)
    opts.exec_empty_query = true
    opts.winopts = { on_close = cancel_request }
    opts.actions["ctrl-g"] = {
        fn = function() workspace_symbols_picker(bufnr, cwd, query, not live) end,
        desc = live and "filter workspace results" or "search workspace live",
    }
    if live then
        opts.query = query
        return fzf_lua.fzf_live(function(args)
            query = args[1] or ""
            return contents(query)
        end, opts)
    end
    return filter_symbols(contents(query), opts)
end

function M.workspace_symbols()
    return workspace_symbols_picker(vim.api.nvim_get_current_buf(), vim.fn.getcwd(), "", true)
end

function M.setup(opts)
    opts = opts or {}
    opts.fzf_colors = true
    -- Fullscreen windows with equal panes, stacked when the terminal is narrow
    opts.winopts = vim.tbl_deep_extend("force", opts.winopts or {}, {
        fullscreen = true,
        preview = {
            layout = "flex",
            flip_columns = 160,
            horizontal = "right:50%",
            vertical = "down:50%",
        },
    })
    opts.files = vim.tbl_deep_extend("force", opts.files or {}, {
        fzf_opts = {
            ["--history"] = vim.fn.stdpath("data") .. "/fzf-lua-files-history",
        },
        actions = {
            ["default"] = with_picked_window(fzf_actions.file_edit),
            ["ctrl-t"] = with_picked_tab(fzf_actions.file_edit),
            ["ctrl-g"] = function(selected, act_opts)
                local tui_state = siphon_winopts()
                local files_opts = vim.deepcopy(act_opts)
                local last_query = act_opts.last_query or act_opts.query
                files_opts.winopts = vim.deepcopy(files_opts.winopts or {})
                files_opts.winopts.title = "Files"

                local function back_to_files()
                    local back_state = siphon_winopts()
                    local back = vim.deepcopy(files_opts)
                    back.query = last_query
                    apply_winopts(back, back_state)
                    fzf_lua.files(back)
                end

                if vim.tbl_isempty(selected) then
                    local args = { cwd = act_opts.cwd, actions = { ["ctrl-g"] = back_to_files } }
                    apply_winopts(args, tui_state)
                    fzf_lua.live_grep(args)
                    return
                end

                local header = (#selected == 1)
                        and ("Scope: " .. vim.fn.fnamemodify(selected[1], ":~:.") .. "  | <ctrl-g> back to files")
                    or ("Scope: %d files  | <ctrl-g> back to files"):format(#selected)

                local args = {
                    search_paths = selected,
                    cwd = act_opts.cwd,
                    header = header,
                    actions = { ["ctrl-g"] = back_to_files },
                }
                apply_winopts(args, tui_state)
                fzf_lua.live_grep(args)
            end,
        },
    })
    opts.buffers = vim.tbl_deep_extend("force", opts.buffers or {}, {
        actions = {
            ["default"] = with_picked_window(fzf_actions.file_edit),
            ["ctrl-t"] = with_picked_tab(fzf_actions.file_edit),
        },
    })
    opts.grep = vim.tbl_deep_extend("force", opts.grep or {}, {
        rg_opts = "--column --line-number --no-heading --color=always --smart-case --max-columns=4096 --engine=auto -e",
        fzf_opts = {
            ["--history"] = vim.fn.stdpath("data") .. "/fzf-lua-grep-history",
        },
        actions = {
            ["default"] = with_picked_window(fzf_actions.file_edit),
            ["ctrl-t"] = with_picked_tab(fzf_actions.file_edit),
            ["alt-s"] = { fn = toggle_grep_sort, reuse = true, desc = "toggle path sorting" },
        },
    })
    opts.grep_curbuf = vim.tbl_deep_extend("force", opts.grep_curbuf or {}, {
        actions = {
            ["ctrl-t"] = with_picked_tab(fzf_actions.file_edit),
        },
    })
    opts.lsp = vim.tbl_deep_extend("force", opts.lsp or {}, {
        jump1_action = lsp_file_edit_prefer_rel,
        actions = {
            ["enter"] = lsp_file_edit_prefer_rel,
            ["ctrl-t"] = with_picked_tab(lsp_file_edit_prefer_rel),
        },
        document_symbols = {
            -- Keep source order while filtering instead of ranking by fuzzy score.
            fzf_opts = { ["--no-sort"] = true },
            actions = {
                ["ctrl-t"] = with_picked_tab(lsp_file_edit_prefer_rel),
            },
        },
        workspace_symbols = {
            actions = {
                ["ctrl-t"] = with_picked_tab(lsp_file_edit_prefer_rel),
            },
        },
        finder = {
            actions = {
                ["ctrl-t"] = with_picked_tab(lsp_file_edit_prefer_rel),
            },
        },
    })
    opts.diagnostics = vim.tbl_deep_extend("force", opts.diagnostics or {}, {
        actions = {
            ["default"] = with_picked_window(fzf_actions.file_edit),
            ["ctrl-t"] = with_picked_tab(fzf_actions.file_edit),
        },
    })
    opts.keymap = vim.tbl_deep_extend("force", opts.keymap or {}, {
        fzf = {
            ["tab"] = "toggle",
            ["shift-tab"] = "toggle",
            ["ctrl-d"] = "half-page-down",
            ["ctrl-u"] = "half-page-up",
        },
    })
    opts.actions = vim.tbl_deep_extend("force", opts.actions or {}, {
        files = {
            -- Global action tables replace defaults unless inheritance is explicit.
            [1] = true,
            ["alt-f"] = false,
        },
    })

    return opts
end

return M
