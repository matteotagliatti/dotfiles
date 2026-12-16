-- Rex config, ported from ~/.config/tmux/tmux.conf
-- Reload with: prefix r  (or `rex config reload`)
-- Inspect with: `rex config check` / `rex keymap`

local SHELL = "com.superlogical.terminal.shell"
local TERMINAL = "com.superlogical.terminal"
local HOME = os.getenv("HOME")

-- Prefix: ctrl+a ------------------------------------------------------------

local P = "ctrl+a>"
local function prefix(key, action, args)
	rex.bind(P .. key, action, args)
end

-- Press ctrl+a twice to send a literal ctrl+a to the terminal
prefix("ctrl+a", "pane.send_key", { key = "ctrl+a" })

prefix("r", "client.config.reload")

-- Panes + splits --------------------------------------------------------------

prefix("-", "pane.split", { direction = "right" }) -- tmux split-window -h
prefix("shift+-", "pane.split", { direction = "down" }) -- "_", tmux split-window -v
prefix("z", "pane.zoom")

-- Vim-style pane focus (tmux select-pane -L/-D/-U/-R)
prefix("j", "pane.focus.down")
prefix("k", "pane.focus.up")
prefix("l", "pane.focus.right")
prefix("x", "client.tab.close") -- kill-window

-- Tabs (tmux windows) -------------------------------------------------------

prefix("c", "client.tab.new")
prefix("n", "client.tab.next")
prefix("p", "client.tab.previous")

-- Sessions --------------------------------------------------------------------

prefix("shift+s", "session.switch")

-- Like tmux choose-tree: pick any window of any session
rex.action({
	name = "window_picker",
	title = "Switch to Window…",
	keywords = "choose-tree window tab session",
	run = function(ctx)
		local items = {}
		for _, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
			local view = rex.call("session.view", { session_id = s.session_id }) or {}
			for i, w in ipairs(view.windows or {}) do
				local active = w.window_id == view.active_window_id and " *" or ""
				-- sidebar shows the focused terminal's title; default labels are "Window <hex>"
				local t = rex.block.call(TERMINAL, "title", { block_id = w.focused_block_id })
				local name = (t and t.title ~= "" and t.title) or w.label
				table.insert(items, {
					id = s.session_id .. "|" .. w.window_id,
					title = i .. ": " .. name .. active,
					subtitle = s.label,
					icon = "terminal",
				})
			end
		end
		local choice = rex.ui.pick({ title = "Windows", placeholder = "Filter sessions and windows", items = items })
		if choice == nil then
			return
		end
		local session_id, window_id = choice:match("^(.-)|(.+)$")
		rex.client.queue("session.select", { session_id = session_id, window_id = window_id })
	end,
})
prefix("s", "window_picker")
prefix("shift+n", "session.next")
prefix("shift+p", "session.previous")
prefix("shift+x", "session.close") -- kill-session

rex.bind("alt+up", "session.previous")
rex.bind("alt+down", "session.next")

-- Helpers ---------------------------------------------------------------------

-- Working directory of the pane an action was run from (tmux #{pane_current_path})
local function pane_cwd(ctx)
	local args = { block_id = ctx.block_id }
	local r = rex.block.call(TERMINAL, "pwd", args)
	if r and r.pwd then
		local path = r.pwd:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(h)
			return string.char(tonumber(h, 16))
		end)
		return path
	end
	local p = rex.block.call(TERMINAL, "process", args)
	if p then
		if p.foreground and p.foreground.cwd then
			return p.foreground.cwd
		end
		for _, a in ipairs(p.ancestors or {}) do
			if a.cwd then
				return a.cwd
			end
		end
	end
	return HOME
end

-- Like tmux display-popup -E -w 80% -h 80%: a floating pane that closes when
-- the program exits
local function popup(ctx, argv)
	local _, err = rex.session.new_layer({
		bounds = { 0.1, 0.1, 0.8, 0.8 },
		focus = true,
		layout = rex.layout.block({
			flavor = SHELL,
			options = { command = argv, cwd = pane_cwd(ctx) },
		}),
	})
	if err ~= nil then
		error(err, 0)
	end
end

-- Popups ----------------------------------------------------------------------

rex.action({
	name = "lazygit",
	title = "Lazygit",
	run = function(ctx)
		popup(ctx, { "lazygit" })
	end,
})
prefix("g", "lazygit")

-- Sessionizer -----------------------------------------------------------------
-- Port of tmux-sessionizer: pick an existing session or a project directory
-- under ~/Dev/*/ and switch to (or create) a session named after it.

local SEARCH_ROOT = HOME .. "/Dev"

local function list_project_dirs()
	local r = rex.exec(
		{ "find", "-L", SEARCH_ROOT, "-mindepth", "2", "-maxdepth", "2", "-type", "d", "-not", "-name", ".*" },
		{ timeout = 5 }
	)
	local dirs = {}
	if r and r.ok then
		for line in r.stdout:gmatch("[^\n]+") do
			table.insert(dirs, line)
		end
	end
	table.sort(dirs)
	return dirs
end

local function file_exists(path)
	local f = io.open(path, "r")
	if f then
		f:close()
		return true
	end
	return false
end

rex.action({
	name = "sessionizer",
	title = "Sessionizer: Open Project…",
	keywords = "project tmux-sessionizer fzf",
	run = function(ctx)
		local sessions = (rex.call("session.list") or {}).sessions or {}
		local by_label = {}
		local items = {}

		for _, s in ipairs(sessions) do
			by_label[s.label] = s.session_id
			if s.session_id ~= ctx.session_id then
				table.insert(items, {
					id = "session:" .. s.session_id,
					title = s.label,
					subtitle = "session",
					icon = "terminal",
				})
			end
		end

		for _, dir in ipairs(list_project_dirs()) do
			table.insert(items, {
				id = "dir:" .. dir,
				title = dir:match("([^/]+)$"),
				subtitle = dir:gsub("^" .. HOME, "~"),
				icon = "folder",
			})
		end

		local choice = rex.ui.pick({
			title = "Sessionizer",
			placeholder = "Filter projects and sessions",
			items = items,
		})
		if choice == nil then
			return
		end

		local session_id = choice:match("^session:(.+)$")

		if not session_id then
			local dir = choice:match("^dir:(.+)$")
			local name = dir:match("([^/]+)$"):gsub("%.", "_")
			session_id = by_label[name]

			if not session_id then
				-- Same "hydrate" behaviour as tmux-sessionizer
				local hydrate
				if file_exists(dir .. "/.tmux-sessionizer") then
					hydrate = "source " .. dir .. "/.tmux-sessionizer\r"
				elseif file_exists(HOME .. "/.tmux-sessionizer") then
					hydrate = "source " .. HOME .. "/.tmux-sessionizer\r"
				end

				local created, err = rex.call("session.create", {
					label = name,
					initial_windows = {
						{
							layout = rex.layout.block({
								flavor = SHELL,
								options = { cwd = dir, initial_input = hydrate },
							}),
						},
					},
				})
				if err ~= nil then
					error(err, 0)
				end
				session_id = created.session_id
			end
		end

		rex.client.queue("session.select", { session_id = session_id })
	end,
})
prefix("f", "sessionizer")
