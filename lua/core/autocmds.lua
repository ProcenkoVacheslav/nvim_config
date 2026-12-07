-- Запрещаем Treesitter запускаться на файлах конфигурации Lua
vim.api.nvim_create_autocmd("FileType", {
  pattern = "lua",
  callback = function()
    pcall(function() vim.treesitter.stop() end)
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "html", "xml", "jinja", "javascriptreact", "typescriptreact" },
  callback = function()
    vim.keymap.set("i", ">", function()
      local line = vim.api.nvim_get_current_line()
      local row, col = unpack(vim.api.nvim_win_get_cursor(0))
      local tag = line:sub(1, col):match("<([%w%-]+)[^>]*$")
      
      if tag and not line:sub(1, col):match("</" .. tag .. ">$") and not line:sub(1, col):match("/$") then
        local close_tag = "</" .. tag .. ">"
        vim.api.nvim_feedkeys(">" .. close_tag, "n", false)
        
        vim.schedule(function()
          vim.api.nvim_win_get_cursor(0)
          vim.api.nvim_win_set_cursor(0, { row, col + 1 })
        end)
        return ""
      else
        return ">"
      end
    end, { expr = true, buffer = true })
  end,
})

-- Автоматическое форматирование кода при сохранении файла
vim.api.nvim_create_autocmd("BufWritePre", {
  pattern = { "*.py", "*.js", "*.css" },
  callback = function()
    local file_ext = vim.bo.filetype
    if file_ext == "python" then
      vim.cmd("%!black -q -")
    elseif file_ext == "javascript" or file_ext == "html" or file_ext == "css" then
      vim.cmd("%!prettier --stdin-filepath " .. vim.fn.expand("%"))
    end
  end,
})

local function auto_activate_venv()
  local venv_names = { "venv", ".venv", "env" }
  local cwd = vim.fn.getcwd()

  for _, name in ipairs(venv_names) do
    local venv_path = cwd .. "/" .. name
    if vim.fn.executable(venv_path .. "/bin/python") == 1 then
      vim.env.VIRTUAL_ENV = venv_path
      vim.env.PATH = venv_path .. "/bin:" .. vim.env.PATH
      vim.notify("Активировано окружение: " .. name, vim.log.levels.INFO)
      break
    end
  end
end

vim.api.nvim_create_autocmd("VimEnter", {
  callback = auto_activate_venv,
})

local my_line_group = vim.api.nvim_create_augroup("MaxLineLengthVisual", { clear = true })

vim.api.nvim_create_autocmd("FileType", {
  group = my_line_group,
  pattern = { "python", "javascript", "cpp" },
  callback = function()
      vim.opt_local.colorcolumn = "80"
  end,
})

vim.api.nvim_create_autocmd("ColorScheme", {
    pattern = "*";
    callback = function()
        class_color = { fg = "#8ABEB7", bold=true }

        vim.api.nvim_set_hl(0, "@lsp.type.class.cpp", class_color)

        vim.api.nvim_set_hl(0, "@lsp-typemod.class.declaration.cpp", class_color)
        vim.api.nvim_set_hl(0, "@lsp-typemod.class.globalScope.cpp", class_color)
        vim.api.nvim_set_hl(0, "@lsp.type.class.declaration.globalScope.cpp", class_color)
    end;
})

-- Навигация по функциям/методам/блокам для конкретных языков
local function jump_to_node(forward)
  local parser_ok, parser = pcall(vim.treesitter.get_parser, 0)
  local nodes = {}
  local cur_row = vim.api.nvim_win_get_cursor(0)[1] - 1

  if parser_ok and parser then
    local target_types = {
      function_definition = true,   -- Python, C, C++
      function_declaration = true,  -- JS, C, C++
      method_definition = true,     -- JS
      arrow_function = true,        -- JS
      rule_set = true,              -- CSS
    }

    local function get_body_start_row(node)
      -- Ищем узел тела функции в зависимости от языка
      local body_nodes = node:field("body")
      if body_nodes and #body_nodes > 0 then
        local body = body_nodes[1]
        -- В Python тело — это 'block', первая строка тела — первый дочерний элемент блока
        if body:type() == "block" and body:named_child_count() > 0 then
          return (body:named_child(0):start())
        end
        -- В C/C++/JS тело — это 'compound_statement' или 'statement_block' ({ ... })
        if body:named_child_count() > 0 then
          return (body:named_child(0):start())
        end
        -- Если тело пустое, прыгаем на начало самого блока тела
        return (body:start())
      end

      -- Для CSS (rule_set) ищем блок со свойствами
      for child in node:iter_children() do
        if child:type() == "block" and child:named_child_count() > 0 then
          return (child:named_child(0):start())
        end
      end

      return (node:start())
    end

    local function collect(node)
      if target_types[node:type()] then
        table.insert(nodes, get_body_start_row(node))
      end
      for child in node:iter_children() do
        collect(child)
      end
    end

    local tree = parser:parse()[1]
    collect(tree:root())
  else
    -- Фолбэк для Python и других языков, если парсер Treesitter ещё не установлен
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    for i, line in ipairs(lines) do
      if line:match("^%s*def%s+") or line:match("^%s*async%s+def%s+") then
        -- Прыгаем на следующую непустую строку (первая строка тела)
        local body_row = i
        while body_row < #lines and lines[body_row + 1]:match("^%s*$") do
          body_row = body_row + 1
        end
        table.insert(nodes, body_row)
      end
    end
  end

  -- Убираем дубликаты и сортируем
  table.sort(nodes)
  local unique_nodes = {}
  for _, r in ipairs(nodes) do
    if unique_nodes[#unique_nodes] ~= r then
      table.insert(unique_nodes, r)
    end
  end

  if forward then
    for _, row in ipairs(unique_nodes) do
      if row > cur_row then
        vim.api.nvim_win_set_cursor(0, { row + 1, 0 })
        vim.cmd("normal! ^")
        return
      end
    end
  else
    for i = #unique_nodes, 1, -1 do
      if unique_nodes[i] < cur_row then
        vim.api.nvim_win_set_cursor(0, { unique_nodes[i] + 1, 0 })
        vim.cmd("normal! ^")
        return
      end
    end
  end
end

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "python", "cpp", "c", "javascript", "css" },
  callback = function(args)
    local opts = { buffer = args.buf, silent = true }
    -- ]f — следующая функция/блок, [f — предыдущая
    vim.keymap.set("n", "]f", function() jump_to_node(true) end, vim.tbl_extend("force", opts, { desc = "Следующая функция" }))
    vim.keymap.set("n", "[f", function() jump_to_node(false) end, vim.tbl_extend("force", opts, { desc = "Предыдущая функция" }))
  end,
})
