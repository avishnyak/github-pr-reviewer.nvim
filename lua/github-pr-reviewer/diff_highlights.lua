local M = {}

-- Cobalt2's Git decoration colors.
local added, changed, deleted = "#3ad900", "#ffc600", "#ff628c"

function M.setup()
  local function define()
    local dark = vim.o.background == "dark"
    local backgrounds = {
      PRReviewDiffAdd = { dark and "#203b30" or "#d9efda", 22 },
      PRReviewDiffDelete = { dark and "#452c3b" or "#f7dce3", 52 },
      PRReviewDiffAddText = { dark and "#2c5037" or "#b9dfbd", 28 },
      PRReviewDiffDeleteText = { dark and "#613749" or "#efb9cb", 88 },
      PRReviewDiffFiller = { dark and "#222c36" or "#e6e6e6", 238 },
    }
    for name, color in pairs(backgrounds) do
      vim.api.nvim_set_hl(0, name, { bg = color[1], ctermbg = color[2] })
    end
    vim.api.nvim_set_hl(0, "PRReviewCountAdd", { fg = added, ctermfg = 76 })
    vim.api.nvim_set_hl(0, "PRReviewCountChange", { fg = changed, ctermfg = 220 })
    vim.api.nvim_set_hl(0, "PRReviewCountDelete", { fg = deleted, ctermfg = 204 })
  end

  define()
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = vim.api.nvim_create_augroup("PRReviewDiffHighlights", { clear = true }),
    callback = define,
  })
end

function M.apply_split(win, line_group)
  local original = vim.wo[win].winhighlight
  vim.api.nvim_win_call(win, function()
    vim.opt_local.winhighlight:append({
      DiffAdd = line_group,
      DiffChange = line_group,
      DiffText = line_group .. "Text",
      DiffDelete = "PRReviewDiffFiller",
    })
  end)
  return original
end

-- Build the old source once so syntax rules can see the context around deleted lines.
function M.removed_lines(bufnr, hunks)
  local lines, starts = {}, {}
  local current = 0
  for index, hunk in ipairs(hunks) do
    local start = hunk.new_count == 0 and hunk.new_start or hunk.new_start - 1
    vim.list_extend(lines, vim.api.nvim_buf_get_lines(bufnr, current, start, false))
    starts[index] = #lines + 1
    vim.list_extend(lines, hunk.removed_lines)
    current = start + hunk.new_count
  end
  vim.list_extend(lines, vim.api.nvim_buf_get_lines(bufnr, current, -1, false))

  local result = {}
  local scratch = vim.api.nvim_create_buf(false, true)
  local ok, err = pcall(vim.api.nvim_buf_call, scratch, function()
    vim.api.nvim_buf_set_lines(scratch, 0, -1, false, lines)
    local syntax_limit = vim.bo[bufnr].synmaxcol
    vim.bo[scratch].synmaxcol = syntax_limit
    local syntax = vim.bo[bufnr].syntax
    if syntax == "" then
      syntax = vim.bo[bufnr].filetype
    end
    if syntax:match("^[%w_.-]+$") then
      vim.cmd.runtime({ "syntax/" .. syntax .. ".vim", bang = true })
    end

    local bg = "PRReviewDiffDelete"
    local padding = string.rep(" ", vim.o.columns)
    local syntax_id = vim.fn.synID
    local has_syntax = vim.b[scratch].current_syntax ~= nil
    for index, hunk in ipairs(hunks) do
      local virtual = {}
      for offset, line in ipairs(hunk.removed_lines) do
        local chunks = {}
        local row = starts[index] + offset - 1
        local start, group = 1, 0
        local last_col = has_syntax and math.min(#line, syntax_limit > 0 and syntax_limit or #line) or 0
        -- Coalesce consecutive bytes with the same syntax group into one chunk.
        for col = 1, last_col do
          local next_group = syntax_id(row, col, true)
          if next_group ~= group then
            if col > start then
              local hl = group == 0 and bg or { vim.fn.synIDattr(group, "name"), bg }
              chunks[#chunks + 1] = { line:sub(start, col - 1), hl }
            end
            start, group = col, next_group
          end
        end
        if start <= last_col then
          local hl = group == 0 and bg or { vim.fn.synIDattr(group, "name"), bg }
          chunks[#chunks + 1] = { line:sub(start, last_col), hl }
        end
        chunks[#chunks + 1] = { line:sub(last_col + 1) .. padding, bg }
        virtual[#virtual + 1] = chunks
      end
      result[index] = virtual
    end
  end)
  vim.api.nvim_buf_delete(scratch, { force = true })
  if not ok then
    error(err)
  end
  return result
end

return M
