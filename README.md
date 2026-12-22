# schemalint.nvim

A small Neovim client for [schemalint](https://github.com/kristiandupont/schemalint), the PostgreSQL database-schema linter.

![a screenshot of the diagnostics window](./screenshot.png)

> [!NOTE]
> Here's an example that you can look at: [https://github.com/luigimorel/schemalint.nvim-example](https://github.com/luigimorel/schemalint.nvim-example)

This plugin intentionally targets PostgreSQL only. It does not implement a second linter or introspection engine: it invokes the project's installed `schemalint` CLI and translates its findings into Neovim diagnostics and quickfix entries.

## Requirements

- Neovim 0.9+
- Node.js and npm
- A `.schemalintrc.js`, or `.schemalintrc.cjs`,or a `.schemalintrc.json` file in the project root, configured for PostgreSQL

The upstream `schemalint` CLI is declared as an npm dependency in this plugin's
`package.json`. You do not need to install it separately in every project.

PostgreSQL-compatible derivatives may work when they expose the PostgreSQL wire protocol and the catalog features used by `schemalint`. Compatibility is not guaranteed by this plugin; the linter itself uses `extract-pg-schema` and `pg`.

## Installation (lazy.nvim)

```lua
{
  "luigimorel/schemalint.nvim",
  build = "./install.sh",
  ft = { "sql", "pgsql" },
  config = function()
    require("schemalint").setup({
      lint_on_save = false,
      notify = true,
    })
  end,
}
```

The `build` step runs `npm install --omit=dev` inside the plugin directory and
installs the upstream CLI alongside the Lua files. `schemalint.nvim` resolves
that bundled executable automatically. If you update the plugin, lazy.nvim
runs the build step again when needed.

For manual installation from a clone:

```sh
git clone https://github.com/luigimorel/schemalint.nvim   ~/.local/share/nvim/lazy/schemalint.nvim
cd ~/.local/share/nvim/lazy/schemalint.nvim
./install.sh
```

## Usage

- `:SchemaLint` — run the linter in the project root.
- `:SchemaLintFix` — open a floating window containing suggested SQL migrations.
- `:SchemaLintClear` — clear diagnostics and quickfix results.

The plugin searches upward for `.schemalintrc.js`, `.schemalintrc.cjs`, or `.schemalintrc.json`.
The upstream CLI currently defaults to `.schemalintrc.js`; alternate config paths are passed using `--config`.
The bundled CLI is resolved from this plugin's own `node_modules/.bin` directory,
then from the current project, then from `PATH`.

## Configuration

```lua
require("schemalint").setup({
  executable = nil,       -- nil = discover local node_modules/.bin/schemalint
  config = nil,            -- nil = discover config file
  lint_on_save = false,    -- opt in; database introspection can be expensive
  notify = true,
  diagnostic_signs = true,
})
```

## Notes

`schemalint` inspects the live database configured in `.schemalintrc.js`; it does not lint unsaved SQL text in the current buffer. Findings identify database objects (for example `public.users.email`), not source-code line numbers. Accordingly, this plugin publishes diagnostics at line 1 of the current buffer as an editor-visible summary and preserves the exact database identifier, rule and message in each diagnostic's `user_data`. The quickfix list is the more accurate, buffer-independent view.

The upstream CLI emits human-readable text rather than a machine-readable format. This adapter parses the current upstream report format:
`<identifier>: error <rule> : <message>`.
