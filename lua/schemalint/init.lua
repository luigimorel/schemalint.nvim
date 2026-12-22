local M = {}
local config = {
  executable = nil,
  config = nil,
  lint_on_save = false,
  notify = true,
  diagnostic_signs = true,
}

local namespace = vim.api.nvim_create_namespace("schemalint")
local last_migrations = {}
local running = false

local function notify(message, level)
  if config.notify then
    vim.notify("[schemalint] " .. message, level or vim.log.levels.INFO)
  end
end

local function find_root(start)
  local markers = {
    ".schemalintrc.js",
    ".schemalintrc.cjs",
    ".schemalintrc.json",
  }
  local path = vim.fs.normalize(start or vim.fn.getcwd())
  if vim.fn.filereadable(path) == 1 then
    path = vim.fs.dirname(path)
  end

  local found = vim.fs.find(markers, { path = path, upward = true })
  if #found > 0 then
    return vim.fs.dirname(found[1]), found[1]
  end

  -- Allow running from a project root even if config is supplied explicitly.
  local git = vim.fs.find(".git", { path = path, upward = true })
  if #git > 0 then
    return vim.fs.dirname(git[1]), nil
  end
  return path, nil
end

local function executable_for(root)
  if config.executable then
    return config.executable
  end

  local plugin_dir = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h:h")
  local bundled_bin = plugin_dir .. "/node_modules/.bin/schemalint"
  if vim.fn.executable(bundled_bin) == 1 then
    return bundled_bin
  end

  local local_bin = root .. "/node_modules/.bin/schemalint"
  if vim.fn.executable(local_bin) == 1 then
    return local_bin
  end

  if vim.fn.executable("schemalint") == 1 then
    return "schemalint"
  end
  return nil
end

local function parse_output(output)
  local diagnostics, migrations = {}, {}
  local in_migrations = false

  for line in (output .. "\n"):gmatch("(.-)\n") do
    if line:match("^%s*Suggested fix%s*$") then
      in_migrations = true
    elseif in_migrations then
      if line:match("%S") then
        migrations[#migrations + 1] = line
      end
    else
      -- Strip ANSI escape sequences before parsing.
      line = line:gsub("\27%[[%d;]*m", "")
      local identifier, rule, message =
        line:match("^%s*(.-):%s*error%s+([%w_%-]+)%s*:%s*(.-)%s*$")

      if identifier and rule then
        diagnostics[#diagnostics + 1] = {
          identifier = identifier,
          rule = rule,
          message = message,
        }
      end
    end
  end

  return diagnostics, migrations
end

local function publish_results(diagnostics, migrations, bufnr)
  last_migrations = migrations
  local qf = {}

  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.diagnostic.reset(namespace, bufnr)
    local items = {}
    for _, item in ipairs(diagnostics) do
      items[#items + 1] = {
        lnum = 0,
        col = 0,
        severity = vim.diagnostic.severity.ERROR,
        source = "schemalint",
        message = string.format("%s [%s]: %s", item.identifier, item.rule, item.message),
        user_data = item,
      }
    end
    vim.diagnostic.set(namespace, bufnr, items, {})
  end

  for _, item in ipairs(diagnostics) do
    qf[#qf + 1] = {
      bufnr = bufnr,
      lnum = 1,
      col = 1,
      type = "E",
      text = string.format("%s: %s: %s", item.identifier, item.rule, item.message),
      user_data = item,
    }
  end
  vim.fn.setqflist({}, " ", {
    title = "schemalint",
    items = qf,
  })
end

function M.lint()
  if running then
    notify("a lint run is already in progress", vim.log.levels.WARN)
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local file = vim.api.nvim_buf_get_name(bufnr)
  local root, discovered_config = find_root(file ~= "" and file or vim.fn.getcwd())
  local executable = executable_for(root)

  if not executable then
    notify(
      "could not find schemalint. Install it in this project with `npm install --save-dev schemalint`.",
      vim.log.levels.ERROR
    )
    return
  end

  local config_file = config.config or discovered_config
  if not config_file then
    notify("no .schemalintrc.js/.cjs/.json found. Configure the PostgreSQL connection first.", vim.log.levels.ERROR)
    return
  end

  local args = {}
  local default_config = root .. "/.schemalintrc.js"
  if config_file ~= default_config then
    -- The upstream CLI resolves --config relative to its working directory.
    -- Convert discovered absolute paths to paths relative to the project root.
    local config_arg = config_file
    local prefix = root:gsub("/$", "") .. "/"
    if config_file:sub(1, #prefix) == prefix then
      config_arg = config_file:sub(#prefix + 1)
    end
    args = { "--config", config_arg }
  end

  running = true
  notify("checking PostgreSQL schema…")

  vim.system(vim.list_extend({ executable }, args), {
    cwd = root,
    text = true,
  }, function(result)
    vim.schedule(function()
      running = false
      local output = (result.stdout or "") .. "\n" .. (result.stderr or "")
      local diagnostics, migrations = parse_output(output)
      publish_results(diagnostics, migrations, bufnr)

      if result.code == 0 then
        notify("no issues detected")
      elseif #diagnostics > 0 then
        notify(string.format("%d schema issue(s) found", #diagnostics), vim.log.levels.WARN)
      else
        notify("schemalint failed; see :messages for CLI output", vim.log.levels.ERROR)
        vim.notify(output, vim.log.levels.ERROR)
      end
    end)
  end)
end

function M.show_fixes()
  if #last_migrations == 0 then
    notify("no suggested migrations from the last run", vim.log.levels.INFO)
    return
  end

  local lines = { "-- Suggested migrations from schemalint", "-- Review before executing.", "" }
  vim.list_extend(lines, last_migrations)

  local width = math.min(100, math.max(50, vim.o.columns - 8))
  local height = math.min(#lines, math.max(5, vim.o.lines - 8))
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = "sql"
  vim.bo[buf].modifiable = false

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    style = "minimal",
    border = "rounded",
    title = " schemalint suggested SQL ",
    title_pos = "center",
    width = width,
    height = height,
    row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(1, math.floor((vim.o.columns - width) / 2)),
  })
  vim.keymap.set("n", "q", function()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end, { buffer = buf, silent = true })
end

function M.clear()
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    vim.diagnostic.reset(namespace, bufnr)
  end
  vim.fn.setqflist({}, "r", { title = "schemalint", items = {} })
  last_migrations = {}
  notify("diagnostics cleared")
end

function M.setup(opts)
  config = vim.tbl_deep_extend("force", config, opts or {})

  if config.diagnostic_signs then
    vim.fn.sign_define("DiagnosticSignError", { text = "E", texthl = "DiagnosticSignError" })
  end

  vim.api.nvim_create_user_command("SchemaLint", M.lint, {
    desc = "Lint the configured PostgreSQL database schema",
  })
  vim.api.nvim_create_user_command("SchemaLintFix", M.show_fixes, {
    desc = "Show suggested PostgreSQL migration SQL",
  })
  vim.api.nvim_create_user_command("SchemaLintClear", M.clear, {
    desc = "Clear schemalint diagnostics and quickfix list",
  })

  if config.lint_on_save then
    local group = vim.api.nvim_create_augroup("SchemaLint", { clear = true })
    vim.api.nvim_create_autocmd("BufWritePost", {
      group = group,
      pattern = { "*.sql", "*.pgsql" },
      callback = function()
        M.lint()
      end,
      desc = "Lint PostgreSQL schema after saving SQL files",
    })
  end
end

return M
