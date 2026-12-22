-- CodeCompanion -> my own model server ("duloc"). Alt+E: plain English -> a command on the `:` line. Never runs it.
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
      schema = vim.tbl_extend('error', {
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

require('codecompanion').setup {
  adapters = {
    http = {
      duloc = duloc(),
      duloc_cmd = duloc({ stream = false }, {
        chat_output = function(self, data, tools)
          local result = require('codecompanion.adapters.http.openai_legacy').handlers.chat_output(self, data, tools)
          local content = result and result.output and result.output.content
          if content then result.output.content = clean(content) end
          return result
        end,
      }, {
        -- Commands need exact answers: no randomness, and no penalty for repeating words from the request.
        temperature = { order = 2, mapping = 'parameters', type = 'number', default = 0, desc = 'Randomness' },
        presence_penalty = { order = 3, mapping = 'parameters', type = 'number', default = 0, desc = 'Repetition penalty' },
      }),
    },
  },
  interactions = {
    chat = { adapter = 'duloc' },
    inline = { adapter = 'duloc' },
    cmd = {
      adapter = 'duloc_cmd',
      opts = {
        system_prompt = [[You turn a plain English request into one Neovim command-line (Ex) command.
- Reply with the command only, on one line, starting with ":". No markdown, backticks or explanation.
- It must be valid in Neovim and do exactly what was asked, nothing more.
- Act on the whole file only if the request is about the whole file; otherwise use the current line.
- If only normal-mode keys can do it, use ":normal! keys".]],
      },
    },
  },
}

vim.keymap.set('n', '<M-e>', function()
  vim.ui.input({ prompt = 'Describe a command: ' }, function(request)
    if not request or vim.trim(request) == '' then return end
    vim.notify 'Asking Qwen4 (about a minute if duloc is off)...'
    vim.system(
      { 'duloc-up' },
      { text = true },
      vim.schedule_wrap(function(up)
        if up.code ~= 0 then return vim.notify(vim.trim(up.stderr), vim.log.levels.ERROR) end
        require('codecompanion').cmd { args = request }
      end)
    )
  end)
end, { desc = 'AI: plain [E]nglish to a command' })
