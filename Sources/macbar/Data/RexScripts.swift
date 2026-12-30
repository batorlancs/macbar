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
  'session_label_changed',
  -- Dragged to another place in Rex's sidebar.
  'session_moved',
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
-- Each agent goes by the label of the session it is in, whatever directory or
-- branch it works on, so the bar shows the names Rex shows. The Rex config
-- labels a project's sessions <repo> and <repo>/<worktree>.
--
-- They come in the order of Rex's sidebar: a repository stands where the first
-- of its sessions does, with an agent or without, its main checkout first.

local terminal = 'com.superlogical.terminal'
local rank = { blocked = 0, error = 0, working = 1, done = 2, idle = 3 }

-- <repo>/<worktree> is a checkout of <repo>, any other label a group of its own.
local function split(label)
  local group, checkout = label:match('^([^/]+)/(.+)$')
  return group or label, checkout or 'main'
end

local agents = {}
-- The view revision of every session: it goes up when focus moves in it.
local revisions = {}
-- Where every repository stands: the place of its first session.
local places = {}
local sessions = rex.call('session.list')

for place, session in ipairs(sessions and sessions.sessions or {}) do
  -- A script may only call into sessions it is attached to.
  rex.session.attach { session_id = session.session_id }
  local view = rex.session.view { session_id = session.session_id }
  if view and view.revision then revisions[session.session_id] = view.revision end
  local label = view and view.label or session.label or ''
  local group, checkout = split(label)
  places[group] = places[group] or place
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
            -- What it is working on: the title its program set.
            local ok, title = pcall(rex.block.call, terminal, 'title', { session_id = session.session_id, block_id = id })
            agents[#agents + 1] = {
              session_id = session.session_id,
              session = label,
              window_id = window.window_id,
              block_id = id,
              state = state,
              title = ok and title and title.title or '',
              focused = active and window.focused_block_id == id,
              group = group,
              checkout = checkout,
              -- Its place within the repository, then among all agents.
              place = checkout == 'main' and 0 or place,
              index = #agents + 1,
            }
          end
        end
      end
    end
  end
end

table.sort(agents, function(a, b)
  if a.group ~= b.group then return places[a.group] < places[b.group] end
  if a.place ~= b.place then return a.place < b.place end
  return a.index < b.index
end)

if not rex.args.focus then
  return { agents = agents, revisions = revisions }
end

-- block=ID is one agent.
if rex.args.block then
  local kept = {}
  for _, agent in ipairs(agents) do
    if agent.block_id == rex.args.block then kept[1] = agent end
  end
  agents = kept
end

-- group=NAME (and checkout=NAME) narrow the choice to one project (and one
-- of its checkouts).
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
