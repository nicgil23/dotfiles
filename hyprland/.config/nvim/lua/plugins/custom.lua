local matugen_path = vim.fn.expand("~/.local/state/quickshell/user/generated/colors.json")
local last_matugen_mtime = nil

local function apply_transparency()
    local transparent_hls = {
        "Normal", "NormalNC", "LineNr", "SignColumn", "EndOfBuffer",
        "NeoTreeNormal", "NeoTreeNormalNC", "TelescopeNormal", "TelescopeBorder",
    }
    for _, hl in ipairs(transparent_hls) do
        vim.api.nvim_set_hl(0, hl, { bg = "NONE", ctermbg = "NONE" })
    end
end

local function apply_matugen_theme(force)
    local stat = vim.uv.fs_stat(matugen_path)
    if stat then
        local mtime = stat.mtime and stat.mtime.sec or nil
        if not force and mtime ~= nil and mtime == last_matugen_mtime then
            return true
        end
        local f = io.open(matugen_path, "r")
        if f then
            local content = f:read("*a")
            f:close()
            local ok, parsed = pcall(vim.json.decode, content)
            if ok and type(parsed) == "table" then
                require("mini.base16").setup({
                    palette = {
                        base00 = parsed.background,
                        base01 = parsed.surface,
                        base02 = parsed.surface_variant,
                        base03 = parsed.outline,
                        base04 = parsed.on_surface_variant,
                        base05 = parsed.on_surface,
                        base06 = parsed.primary_fixed_dim,
                        base07 = parsed.primary,
                        base08 = parsed.error,
                        base09 = parsed.tertiary,
                        base0A = parsed.secondary,
                        base0B = parsed.primary,
                        base0C = parsed.secondary_fixed_dim,
                        base0D = parsed.primary_fixed,
                        base0E = parsed.tertiary_fixed,
                        base0F = parsed.error_container,
                    },
                })
                apply_transparency()
                last_matugen_mtime = mtime
                return true
            end
        end
    end

    require("mini.base16").setup({
        palette = require("mini.base16").mini_palette("#112233", "#ffffff"),
    })
    return false
end

_G.ApplyMatugenTheme = apply_matugen_theme

return {
    {
        "nvim-mini/mini.base16",
        lazy = false,
        priority = 1000,
        config = function()
            apply_matugen_theme(true)
        end,
    },

    -- Configure LazyVim to use default colorscheme so our override is applied cleanly
    {
        "LazyVim/LazyVim",
        opts = {
            colorscheme = "default",
        },
    },

    {
        "saghen/blink.cmp",
        opts = {
            keymap = {
                preset = "enter",
                ["<Tab>"] = { "accept", "snippet_forward", "fallback" },
                ["<S-Tab>"] = { "snippet_backward", "fallback" },
            },
        },
    },

    {
        "folke/which-key.nvim",
        opts = {
            delay = 0,
        },
    },
}
