-- CodeCompanion -> my own model server ("duloc"). Alt+E: plain English -> a command on the `:` line. Never runs it.
-- Alt+Shift+E does the same but thinks first (about 10 s), for requests with several parts.
-- The server address and key are in ~/.config/duloc/, not here: this repo is public.
vim.pack.add {
  'https://github.com/nvim-lua/plenary.nvim',
  { src = 'https://github.com/olimorris/codecompanion.nvim', version = vim.version.range '20.*' },
}

local function duloc(opts, handlers, schema)
  return function()
    return require('codecompanion.adapters').extend('openai_compatible', {
      opts = opts,
      env = { url = 'cmd:cat ~/.config/duloc/url', api_key = 'cmd:cat ~/.config/duloc/api-key' },
      schema = vim.tbl_extend('force', {
        model = { default = 'qwen4:fast', choices = { 'qwen4:fast', 'qwen4' } },
      }, schema or {}),
      handlers = handlers,
    })
  end
end

-- CodeCompanion types the answer as if you had, so a line break would press Enter and an answer
-- without a leading ":" would run as normal-mode keys. Keep one line, no control characters, with ":".
local function clean(text)
  for line in text:gmatch '[^\r\n]+' do
    line = vim.trim((line:gsub('%c', '')))
    if line ~= '' and not line:match '^```' then return ':' .. line:gsub('^`+', ''):gsub('`+$', ''):gsub('^:+%s*', '') end
  end
end

local exact = {
  chat_output = function(self, data, tools)
    local result = require('codecompanion.adapters.http.openai_legacy').handlers.chat_output(self, data, tools)
    local content = result and result.output and result.output.content
    local command = content and clean(content)
    if result and result.output then result.output.content = command end
    if not command then vim.schedule(function() vim.notify('No command came back. Try other words.', vim.log.levels.WARN) end) end
    return result
  end,
}

local fast_prompt = [[You turn a plain English request into one Neovim command-line (Ex) command.
- Reply with the command only, on one line, starting with ":". No markdown, backticks or explanation.
- It must be valid in Neovim and do exactly what was asked, nothing more.
- Act on the whole file only if the request is about the whole file; otherwise use the current line.
- If only normal-mode keys can do it, use ":normal! keys".]]
local think_prompt = fast_prompt
  .. [[

- To change every matching line use :g/pattern/ with :s, :normal! or another Ex command. In the replacement part of :s, \r is a line break and & is the matched text.
- Never use placeholders, registers, macros or key names such as <Esc> in the command.
Examples:
add a blank line after every line containing TODO -> :g/TODO/s/$/\r/
put a line of dashes above each line starting with Chapter -> :g/^Chapter/s/^/---\r/
wrap every line in quotes -> :%s/.*/"&"/]]

require('codecompanion').setup {
  adapters = {
    http = {
      duloc = duloc(),
      duloc_cmd = duloc({ stream = false }, exact, {
        -- Commands need exact answers: no randomness, and no penalty for repeating words from the request.
        temperature = { order = 2, mapping = 'parameters', type = 'number', default = 0, desc = 'Randomness' },
        presence_penalty = { order = 3, mapping = 'parameters', type = 'number', default = 0, desc = 'Repetition penalty' },
      }),
      duloc_think = duloc({ stream = false }, exact, {
        model = { default = 'qwen4', choices = { 'qwen4' } },
        reasoning_effort = { order = 2, mapping = 'parameters', type = 'string', default = 'low', desc = 'Thinking' },
        max_tokens = { order = 3, mapping = 'parameters', type = 'number', default = 3000, desc = 'Answer limit' },
      }),
    },
  },
  interactions = {
    chat = { adapter = 'duloc' },
    inline = { adapter = 'duloc' },
    cmd = {
      adapter = 'duloc_cmd',
      opts = { system_prompt = fast_prompt },
    },
  },
}

local function ask(adapter, system_prompt, wait)
  vim.ui.input({ prompt = 'Describe a command: ' }, function(request)
    if not request or vim.trim(request) == '' then return end
    vim.notify('Asking Qwen4 (' .. wait .. ', or a minute more if duloc is off)...')
    local function send(up)
      if up.code ~= 0 then return vim.notify(vim.trim(up.stderr), vim.log.levels.ERROR) end
      -- Both are read as the request is sent
      local cmd = require('codecompanion.config').interactions.cmd
      cmd.adapter, cmd.opts.system_prompt = adapter, system_prompt
      require('codecompanion').cmd { args = request }
    end
    vim.system({ 'duloc-up' }, { text = true }, vim.schedule_wrap(send))
  end)
end

vim.keymap.set('n', '<M-e>', function() ask('duloc_cmd', fast_prompt, 'about 1 s') end, { desc = 'AI: plain [E]nglish to a command' })
vim.keymap.set('n', '<M-E>', function() ask('duloc_think', think_prompt, 'about 10 s') end, { desc = 'AI: plain [E]nglish to a command, thinking first' })
