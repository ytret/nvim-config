local document_tree = require("ytret.symbols").document_tree

local function flat_symbol(name, first, last, container)
    return {
        name = name,
        kind = vim.lsp.protocol.SymbolKind.Variable,
        containerName = container,
        location = {
            uri = "file:///example.py",
            range = {
                start = { line = first, character = 0 },
                ["end"] = { line = last, character = 0 },
            },
        },
    }
end

describe("document symbol tree", function()
    it("keeps locals under the containing method when method names repeat", function()
        local tree = document_tree({
            flat_symbol("last", 8, 9, "run"),
            flat_symbol("Second", 6, 11, vim.NIL),
            flat_symbol("run", 7, 10, "Second"),
            flat_symbol("run", 1, 4, "First"),
            flat_symbol("first", 2, 3, "run"),
            flat_symbol("First", 0, 5, vim.NIL),
        })

        assert.equals(2, #tree)
        assert.equals("First", tree[1].name)
        assert.equals("run", tree[1].children[1].name)
        assert.equals("first", tree[1].children[1].children[1].name)
        assert.equals("Second", tree[2].name)
        assert.equals("run", tree[2].children[1].name)
        assert.equals("last", tree[2].children[1].children[1].name)
    end)

    it("keeps symbols with matching names but no enclosing range at the root", function()
        local tree = document_tree({ flat_symbol("run", 0, 1), flat_symbol("local", 2, 3, "run") })

        assert.equals(2, #tree)
        assert.is_nil(tree[1].children)
        assert.equals("local", tree[2].name)
    end)

    it("uses native document symbol children and selection ranges", function()
        local selection =
            { start = { line = 2, character = 4 }, ["end"] = { line = 2, character = 9 } }
        local tree =
            { { name = "parent", children = { { name = "child", selectionRange = selection } } } }

        assert.equals(tree, document_tree(tree))
    end)
end)
