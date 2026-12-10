local M = {}

local function compare_position(a, b)
    if a.line ~= b.line then
        return a.line - b.line
    end
    return a.character - b.character
end

local function contains(outer, inner)
    local start = compare_position(outer.start, inner.start)
    local finish = compare_position(outer["end"], inner["end"])
    return start <= 0
        and finish >= 0
        and compare_position(inner.start, outer["end"]) < 0
        and (start < 0 or finish > 0)
end

---Keep a server's DocumentSymbol tree or reconstruct it from enclosing declaration ranges.
---@param symbols (lsp.DocumentSymbol|lsp.SymbolInformation)[]
---@return lsp.DocumentSymbol[]
function M.document_tree(symbols)
    if not symbols[1] or not symbols[1].location then
        return symbols
    end

    local flat = vim.list_slice(symbols)
    table.sort(flat, function(a, b)
        local left, right = a.location.range, b.location.range
        local start = compare_position(left.start, right.start)
        if start ~= 0 then
            return start < 0
        end
        local finish = compare_position(left["end"], right["end"])
        return finish == 0 and a.name < b.name or finish > 0
    end)

    local roots, scopes = {}, {}
    for _, symbol in ipairs(flat) do
        local range = symbol.location.range
        while scopes[#scopes] and not contains(scopes[#scopes].range, range) do
            table.remove(scopes)
        end
        local siblings = roots
        -- The name alone is ambiguous for e.g. two methods named run in different classes.
        if type(symbol.containerName) == "string" then
            for i = #scopes, 1, -1 do
                local scope = scopes[i]
                if scope.name == symbol.containerName then
                    scope.children = scope.children or {}
                    siblings = scope.children
                    break
                end
            end
        end
        local node =
            { name = symbol.name, kind = symbol.kind, range = range, selectionRange = range }
        table.insert(siblings, node)
        table.insert(scopes, node)
    end
    return roots
end

return M
