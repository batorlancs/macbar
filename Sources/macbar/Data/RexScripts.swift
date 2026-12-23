// Lua scripts run inside Rex with `rex do`. They are written to the cache
// directory at startup so the binary has no resource bundle to carry around.
import Foundation

enum RexScripts {
    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/macbar", isDirectory: true)
    static var agentsPath: String { directory.appendingPathComponent("rex_agents.lua").path }
    static var eventsPath: String { directory.appendingPathComponent("rex_events.lua").path }

    static func install() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? agents.write(toFile: agentsPath, atomically: true, encoding: .utf8)
        let binary = Bundle.main.executablePath ?? CommandLine.arguments[0]
        try? events.replacingOccurrences(of: "@MACBAR@", with: binary)
            .write(toFile: eventsPath, atomically: true, encoding: .utf8)
    }

    /// Tells the running bar about Rex changes. A burst of events (a pane
    /// closing fires several) becomes one trigger, 0.2s after the first.
    static let events = #"""
local pending

local function trigger()
  if pending then return end
  pending = rex.after(0.2, function()
    pending = nil
    rex.exec { [[@MACBAR@]], 'trigger', 'rex' }
  end)
end

for _, event in ipairs {
  'terminal.program_status_changed',
  'terminal.program_status_removed',
  'terminal.process_changed',
  'block_closed',
  'window_closed',
  -- Focus moved to another block or window: the bar clears "done" then.
  'session_view_changed',
  'session_created',
  'session_destroyed',
} do
  rex.on(event, trigger)
end

trigger()
"""#

    static let agents = #"""
-- Agents across every Rex session, for the Rex widget (run with `rex do`).
--
-- An agent is a terminal whose program reported a status with OSC 7501
-- (Claude Code and opencode do). An idle, done or error record left behind by
-- a program that has exited is dropped: only a record whose owner is still the
-- terminal's foreground process counts. working and blocked end with the
-- process anyway.
--
-- Each agent is grouped by the git repository its directory is in; a linked
-- worktree is a checkout of its repository, named by its directory. Outside
-- git the session's label is the group.

local terminal = 'com.superlogical.terminal'
local rank = { blocked = 0, error = 0, working = 1, done = 2, idle = 3 }

local function basename(path)
  return path:match('([^/]+)/*$')
end

local function dirname(path)
  return path:match('^(.*)/[^/]+/*$')
end

local repos = {}

local function checkout_of(dir)
  if repos[dir] ~= nil then return repos[dir] end

  local info = false
  local r = rex.exec { 'git', '-C', dir, 'rev-parse', '--path-format=absolute', '--git-common-dir', '--show-toplevel' }
  if r and r.ok then
    local common, top = r.stdout:match('^([^\n]+)\n([^\n]+)')
    if common and top then
      local root = basename(common) == '.git' and dirname(common) or common:gsub('%.git/*$', '')
      info = { repo = basename(root), checkout = basename(top), main = top == root }
    end
  end
  repos[dir] = info
  return info
end

local function directory(block_id, process)
  local cwd = process and process.foreground and process.foreground.cwd
  if cwd then return cwd end
  local pwd = rex.block.call(terminal, 'pwd', { block_id = block_id })
  return pwd and pwd.pwd and pwd.pwd:match('^file://[^/]*(/.*)$')
end

local agents = {}
-- The view revision of every session: it goes up when focus moves in it.
local revisions = {}
local sessions = rex.call('session.list')

for _, session in ipairs(sessions and sessions.sessions or {}) do
  -- A script may only call into sessions it is attached to.
  rex.session.attach { session_id = session.session_id }
  local view = rex.session.view { session_id = session.session_id }
  if view and view.revision then revisions[session.session_id] = view.revision end
  for _, window in ipairs(view and view.windows or {}) do
    local active = window.window_id == view.active_window_id
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.creator_name == terminal then
          local id = block.block_id
          local status = rex.block.call(terminal, 'program_status', { session_id = session.session_id, block_id = id })
          local records = status and status.records or {}
          local process, state
          if next(records) ~= nil then
            process = rex.block.call(terminal, 'process', { session_id = session.session_id, block_id = id })
            local foreground = process and process.foreground and process.foreground.pid
            for _, record in pairs(records) do
              local live = record.state == 'working' or record.state == 'blocked'
                or (record.owner and record.owner.pid == foreground)
              if live and rank[record.state] and (state == nil or rank[record.state] < rank[state]) then
                state = record.state
              end
            end
          end
          if state then
            local dir = directory(id, process)
            local info = dir and checkout_of(dir)
            agents[#agents + 1] = {
              session_id = session.session_id,
              session = view.label or session.label,
              window_id = window.window_id,
              block_id = id,
              state = state,
              focused = active and window.focused_block_id == id,
              group = info and info.repo or view.label or session.label,
              checkout = (info and not info.main) and info.checkout or 'main',
            }
          end
        end
      end
    end
  end
end

if not rex.args.focus then
  return { agents = agents, revisions = revisions }
end

-- group=NAME (and checkout=NAME) narrow the choice to one repository (and
-- one of its checkouts).
if rex.args.group then
  local kept = {}
  for _, agent in ipairs(agents) do
    if agent.group == rex.args.group and (not rex.args.checkout or agent.checkout == rex.args.checkout) then
      kept[#kept + 1] = agent
    end
  end
  agents = kept
end

-- focus=true: jump to the agent that most needs attention, blocked first,
-- then done, working and idle (the focused one breaks ties), and have every
-- Rex app show its session.
local attention = { blocked = 0, error = 0, done = 1, working = 2, idle = 3 }
table.sort(agents, function(a, b)
  if attention[a.state] ~= attention[b.state] then
    return attention[a.state] < attention[b.state]
  end
  return a.focused and not b.focused
end)

local target = agents[1]
if not target then return end

rex.session.focus_block { session_id = target.session_id, block_id = target.block_id }
local clients = rex.call('client.list')
for _, client in ipairs(clients and clients.clients or {}) do
  if client.info and client.info.kind == 'app' then
    rex.call('client.perform', {
      client_id = client.client_id,
      action = 'session.select',
      args = { session_id = target.session_id, window_id = target.window_id },
      timeout_ms = 2000,
    })
  end
end
return target
"""#
}
