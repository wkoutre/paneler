// The paneler command, for people and coding agents.
//
// Every command is one request to the running Paneler app over its socket
// (`{"command": "snap", "input": {...}}`): only the app holds the permission
// to move other apps' windows, and every check and every write happens in the
// same Swift code the menu bar and Settings window use. This file only
// describes the commands (for --help, --llms, skills and MCP) and passes
// inputs through. If Paneler isn't running, the command starts it.
//
// No network: incur's update check is off (`update: false`).

import { spawnSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { connect } from 'node:net'
import { homedir } from 'node:os'
import { isAbsolute, join, resolve } from 'node:path'
import { Cli, Errors, z } from 'incur'

/** Where the app listens: PANELER_SOCKET, else PANELER_HOME/paneler.sock, else the
 *  standard Application Support folder. */
export function socketPath(env: NodeJS.ProcessEnv = process.env): string {
  if (env.PANELER_SOCKET) return env.PANELER_SOCKET
  if (env.PANELER_HOME) return join(env.PANELER_HOME.replace(/^~(?=$|\/)/, homedir()), 'paneler.sock')
  return join(homedir(), 'Library', 'Application Support', 'Paneler', 'paneler.sock')
}

/** A path the user typed, made absolute against their shell's folder: the app
 *  runs elsewhere, so a relative path would mean something else there.
 *  ~ is left for the app to expand. */
export function absolute(p: string | undefined): string | undefined {
  if (p === undefined || p === '' || p.startsWith('~') || isAbsolute(p)) return p
  return resolve(process.cwd(), p)
}

type Envelope = { version: number; ok: boolean; data?: unknown; error?: { code: string; message: string; hint?: string } }

/** One request on the socket; rejects with the connection error code. */
export function ask(path: string, command: string, input: Record<string, unknown>, timeoutMs = 15000): Promise<Envelope> {
  return new Promise((resolve, reject) => {
    const socket = connect(path)
    let buffer = ''
    const timer = setTimeout(() => {
      socket.destroy()
      reject(Object.assign(new Error('timeout'), { code: 'ETIMEDOUT' }))
    }, timeoutMs)
    socket.setEncoding('utf8')
    socket.on('connect', () => socket.write(JSON.stringify({ command, input }) + '\n'))
    socket.on('data', (chunk) => {
      buffer += chunk
    })
    socket.on('end', () => {
      clearTimeout(timer)
      try {
        resolve(JSON.parse(buffer) as Envelope)
      } catch {
        reject(Object.assign(new Error(`Paneler gave an answer that isn't JSON: ${buffer.slice(0, 200)}`), { code: 'BAD_ANSWER' }))
      }
    })
    socket.on('error', (e) => {
      clearTimeout(timer)
      reject(e)
    })
  })
}

const notRunning = new Set(['ENOENT', 'ECONNREFUSED'])

/** Starts Paneler in the background, without taking focus. */
function launchApp(env: NodeJS.ProcessEnv): boolean {
  if (process.platform !== 'darwin' || env.PANELER_NO_LAUNCH) return false
  // PANELER_LAUNCHED_BY=cli: the first run waits for the person to open
  // Settings instead of covering their screen while an agent sets Paneler up.
  const args = ['-g', '--env', 'PANELER_LAUNCHED_BY=cli', '-b', 'com.wkoutre.perch']
  if (env.PANELER_HOME) args.unshift('--env', `PANELER_HOME=${env.PANELER_HOME}`)
  return spawnSync('open', args, { stdio: 'ignore' }).status === 0
}

/** Runs one command in the app and returns its data, or throws its error. */
export async function core(command: string, input: Record<string, unknown> = {}): Promise<unknown> {
  const clean = Object.fromEntries(Object.entries(input).filter(([, v]) => v !== undefined))
  const path = socketPath()
  let env: Envelope
  try {
    env = await ask(path, command, clean)
  } catch (e) {
    const code = (e as { code?: string }).code ?? ''
    if (!notRunning.has(code)) throw new Errors.IncurError({ code: 'APP_FAILED', message: `Paneler didn't answer: ${String(e)}` })
    if (!launchApp(process.env)) {
      throw new Errors.IncurError({
        code: 'APP_NOT_RUNNING',
        message: `Paneler isn't running (no socket at ${path}).`,
        hint: 'Open Paneler.app, then try again.',
      })
    }
    env = await waitForApp(path, command, clean)
  }
  if (!env.ok) {
    throw new Errors.IncurError({
      code: env.error?.code ?? 'FAILED',
      message: env.error?.message ?? 'Paneler refused.',
      hint: env.error?.hint,
    })
  }
  return env.data ?? { ok: true }
}

async function waitForApp(path: string, command: string, input: Record<string, unknown>): Promise<Envelope> {
  const deadline = Date.now() + 10000
  while (Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 200))
    if (!existsSync(path)) continue
    try {
      return await ask(path, command, input)
    } catch (e) {
      if (!notRunning.has((e as { code?: string }).code ?? '')) throw e
    }
  }
  throw new Errors.IncurError({
    code: 'APP_NOT_RUNNING',
    message: 'Started Paneler, but it didn\'t answer within 10 seconds.',
    hint: 'Open Paneler.app and check its menu bar icon.',
  })
}

// Shared options.

const target = {
  window: z.number().int().optional().describe('Window id from `paneler windows list` (default: the focused window)'),
  app: z.string().optional().describe('The first window of this app, by name ("Safari") or bundle id'),
}

const area = z.enum(['full', 'visible']).optional()
  .describe('full (default): measured from the display\'s top-left corner. visible: from below the menu bar and beside the Dock')

const anchor = z.enum(['top-left', 'top-right', 'bottom-left', 'bottom-right', 'center']).optional()
  .describe('Which corner x and y are measured from (default top-left). center: x and y offset the window\'s center')

const frame = {
  x: z.number().describe('From the left (or from the anchor corner), in points or percent'),
  y: z.number().describe('From the top (or from the anchor corner), in points or percent'),
  w: z.number().describe('Width, in points or percent'),
  h: z.number().describe('Height, in points or percent'),
  area,
  anchor,
  unit: z.enum(['points', 'percent']).optional()
    .describe('points (default), or percent of the area\'s width (x, w) and height (y, h), which fits any resolution'),
}

const positionArg = z.object({ position: z.string().describe('Position id or name, from `paneler positions list`') })

// Commands.

const displays = Cli.create('displays', {
  description: 'Displays: what is connected, and the short keys (like studio or laptop) your positions use for them',
})
  .command('list', {
    description: 'Connected displays (id, key, name, resolution in points and pixels, scale, frame, visible area, UUID, vendor, model, serial), then known ones that aren\'t connected',
    run: () => core('displays.list'),
  })
  .command('name', {
    description: 'Give a connected display a key (or rename its key everywhere). Paneler stores how to recognize it: UUID, serial, vendor and model',
    args: z.object({ display: z.string().describe('Display id, its current key, main, or builtin') }),
    options: z.object({
      as: z.string().describe('The key: lowercase letters, digits and dashes, e.g. studio'),
      title: z.string().optional().describe('A friendly name shown in Paneler, e.g. "Studio Display"'),
    }),
    run: (c) => core('displays.name', { display: c.args.display, as: c.options.as, title: c.options.title }),
  })
  .command('forget', {
    description: 'Forget a display. Refused while positions use it, unless --force, which also removes those frames',
    args: z.object({ display: z.string().describe('The display\'s key') }),
    options: z.object({ force: z.boolean().optional().describe('Also remove its frames from every position') }),
    run: (c) => core('displays.forget', { display: c.args.display, force: c.options.force }),
  })

const windows = Cli.create('windows', { description: 'Windows Paneler can move' })
  .command('list', {
    description: 'Open windows, front app first: id, app, bundle id, title, frame (global points, top-left origin), full screen, minimized',
    options: z.object({ app: z.string().optional().describe('Only this app, by name or bundle id') }),
    run: (c) => core('windows.list', c.options),
  })
  .command('focused', {
    description: 'The focused window (when run from a terminal, that is the terminal\'s window)',
    run: () => core('windows.focused'),
  })
  .command('restore', {
    description:
      'Give a window Paneler snapped (a position, a screen edge, a drop zone, `paneler move`) the frame it had before. ' +
      'Snapping it again first keeps the frame from before the first snap. Fails with NOT_SNAPPED when Paneler didn\'t snap it or it was resized since. ' +
      'Dragging a snapped window away does this by itself (`paneler zones set --restore`)',
    options: z.object({
      ...target,
      'grab-x': z.number().optional().describe('With --grab-y: only the size comes back, and this point of the window (points from its left edge) stays where it is, as when you drag it'),
      'grab-y': z.number().optional().describe('With --grab-x: points from the window\'s top edge'),
      held: z.boolean().optional().describe('With --grab-x and --grab-y: the pointer is holding the window now, so that point goes under the pointer'),
      'dry-run': z.boolean().optional(),
    }),
    run: (c) => {
      const { 'grab-x': grabX, 'grab-y': grabY, 'dry-run': dryRun, ...rest } = c.options
      return core('windows.restore', { ...rest, grabX, grabY, dryRun })
    },
  })

const frames = Cli.create('frame', { description: 'A position\'s frames: one place per display (and optionally per resolution)' })
  .command('set', {
    description: 'Set the position\'s frame for a display. Replaces the frame for the same display and resolution, unless --append (another place, for pressing the shortcut again) or --index',
    args: positionArg,
    options: z.object({
      display: z.string().describe('Display key from `paneler displays list`, or "*" for every display without a frame of its own'),
      size: z.string().optional().describe('Only at this resolution in points, e.g. 2560x1440 (default: any resolution)'),
      ...frame,
      append: z.boolean().optional().describe('Add another place on the same display; pressing the shortcut again moves the window to the next one'),
      index: z.number().int().optional().describe('Replace the frame at this index (from `paneler positions show`)'),
    }),
    run: (c) => core('positions.frame.set', { position: c.args.position, ...c.options }),
  })
  .command('remove', {
    description: 'Remove the position\'s frames for a display (and resolution), or one frame by --index',
    args: positionArg,
    options: z.object({
      display: z.string().optional().describe('Display key'),
      size: z.string().optional().describe('The resolution the frame is for, e.g. 2560x1440'),
      index: z.number().int().optional().describe('Remove only the frame at this index'),
    }),
    run: (c) => core('positions.frame.remove', { position: c.args.position, ...c.options }),
  })

const shortcut = Cli.create('shortcut', { description: 'A position\'s global keyboard shortcut' })
  .command('set', {
    description: 'Set the shortcut, e.g. ctrl+opt+cmd+1 or cmd+shift+left. Modifiers: ctrl, opt, shift, cmd. Keys: a-z, 0-9, f1-f20, arrows, space, return, tab, punctuation names',
    args: z.object({
      position: z.string().describe('Position id or name'),
      shortcut: z.string().describe('e.g. ctrl+opt+cmd+1'),
    }),
    run: (c) => core('positions.shortcut.set', c.args),
  })
  .command('clear', { description: 'Remove the shortcut', args: positionArg, run: (c) => core('positions.shortcut.clear', c.args) })

const presets = Cli.create('presets', {
  description: 'Ready-made positions with shortcuts: halves, thirds, quarters, maximize and center, for every display',
})
  .command('list', { description: 'The ready-made sets, their positions and shortcuts, and how many are already added', run: () => core('positions.presets.list') })
  .command('add', {
    description: 'Add ready-made sets (e.g. halves,thirds). Positions you already have are left alone; a shortcut that is already in use is left off, with a note',
    args: z.object({ sets: z.string().describe('Set ids, comma separated, from `paneler positions presets list`: halves, maximize, thirds, quarters') }),
    run: (c) => core('positions.presets.add', { sets: c.args.sets }),
  })

const positions = Cli.create('positions', {
  description: 'Positions: named places for a window, with one exact frame per display, and a shortcut',
})
  .command('list', { description: 'Every position with its shortcut and frames', run: () => core('positions.list') })
  .command('show', { description: 'One position', args: positionArg, run: (c) => core('positions.show', c.args) })
  .command('add', {
    description: 'Add a position',
    options: z.object({
      name: z.string().describe('e.g. Code'),
      id: z.string().optional().describe('Id for commands (default: made from the name)'),
      shortcut: z.string().optional().describe('e.g. ctrl+opt+cmd+1'),
      display: z.string().optional().describe('Always snap onto this display key, wherever the window is'),
      fallback: z.enum(['none', 'scale']).optional().describe('On a display with no frame: none (say so) or scale another display\'s frame'),
    }),
    run: (c) => core('positions.add', c.options),
  })
  .command('capture', {
    description: 'Save where a window is now as the position\'s frame for its display. Creates the position, and names the display, if needed',
    args: positionArg,
    options: z.object({
      ...target,
      name: z.string().optional().describe('Name for a new position (default: the position argument)'),
      new: z.boolean().optional().describe('Only create a new position; refuse (POSITION_EXISTS) if one with this id or name exists'),
      'this-resolution': z.boolean().optional().describe('Only use this frame at the display\'s current resolution'),
      area,
      append: z.boolean().optional().describe('Add another place on this display (pressing the shortcut again moves to it), instead of replacing'),
    }),
    run: (c) => core('positions.capture', {
      position: c.args.position,
      window: c.options.window,
      app: c.options.app,
      name: c.options.name,
      new: c.options.new,
      thisResolution: c.options['this-resolution'],
      area: c.options.area,
      append: c.options.append,
    }),
  })
  .command('set', {
    description: 'Pin a position to a display (--display none unpins) or set its fallback',
    args: positionArg,
    options: z.object({
      display: z.string().optional().describe('Display key, or none'),
      fallback: z.enum(['none', 'scale']).optional(),
    }),
    run: (c) => core('positions.set', { position: c.args.position, ...c.options }),
  })
  .command('rename', {
    description: 'Rename a position (its id stays)',
    args: positionArg,
    options: z.object({ name: z.string() }),
    run: (c) => core('positions.rename', { position: c.args.position, name: c.options.name }),
  })
  .command('remove', { description: 'Remove a position', args: positionArg, run: (c) => core('positions.remove', c.args) })
  .command(frames)
  .command(presets)
  .command(shortcut)

const layoutArg = z.object({ layout: z.string().describe('Layout id or name') })

const layoutShortcut = Cli.create('shortcut', { description: 'A layout\'s global keyboard shortcut, which puts every window of the layout back' })
  .command('set', {
    description: 'Set the shortcut, e.g. ctrl+opt+cmd+l. Positions and layouts can\'t share one',
    args: z.object({ layout: z.string().describe('Layout id or name'), shortcut: z.string().describe('e.g. ctrl+opt+cmd+l') }),
    run: (c) => core('layouts.shortcut.set', c.args),
  })
  .command('clear', { description: 'Remove the shortcut', args: layoutArg, run: (c) => core('layouts.shortcut.clear', c.args) })

const layouts = Cli.create('layouts', {
  description:
    'Layouts: where each of your apps goes for one set of displays (browser on the left of the studio, Messages on the right of the laptop). ' +
    'Save one from the windows as they are now, then put every window back with its shortcut, with `paneler layouts apply`, ' +
    'or by itself when those displays connect (auto). Windows match by app, then title. Windows on other Desktops (Spaces) ' +
    'can\'t be reached until you switch to that Desktop; apply reports them with the Desktop they were on',
})
  .command('list', { description: 'Every layout: its shortcut, displays, auto, and apps', run: () => core('layouts.list') })
  .command('show', { description: 'One layout with every window\'s app, title, display and frame', args: layoutArg, run: (c) => core('layouts.show', c.args) })
  .command('save', {
    description:
      'Save where every window is now (minimized, full-screen and Paneler\'s own windows are left out) as a layout. ' +
      'Saving to an existing layout replaces its windows and answers what changed (added, removed, moved, unchanged). ' +
      'Use --new to only make a new layout, --update to only replace an existing one, and --dry-run to see what would change first. Names displays that have no key yet',
    args: layoutArg,
    options: z.object({
      new: z.boolean().optional().describe('Only make a new layout: fails with LAYOUT_EXISTS if the name is taken'),
      update: z.boolean().optional().describe('Only replace an existing layout\'s windows: fails with UNKNOWN_LAYOUT if there\'s none'),
      'dry-run': z.boolean().optional().describe('Say what saving would change, without saving'),
      name: z.string().optional().describe('Name for a new layout (default: the layout argument)'),
      apps: z.string().optional().describe('Only these apps, by name or bundle id, comma separated'),
      shortcut: z.string().optional().describe('e.g. ctrl+opt+cmd+l'),
      auto: z.boolean().optional().describe('Put the windows back by themselves when exactly these displays are connected'),
    }),
    run: (c) => {
      const { 'dry-run': dryRun, ...rest } = c.options
      return core('layouts.save', { layout: c.args.layout, ...rest, dryRun })
    },
  })
  .command('apply', {
    description: 'Put every window of the layout back. Returns what moved, and what it couldn\'t place and why (app not open, display not connected, on another Desktop)',
    args: layoutArg,
    options: z.object({ 'dry-run': z.boolean().optional().describe('Say where each window would go, without moving it') }),
    run: (c) => core('layouts.apply', { layout: c.args.layout, dryRun: c.options['dry-run'] }),
  })
  .command('auto', {
    description: 'Turn on or off putting the windows back by themselves when the layout\'s displays connect',
    args: z.object({ layout: z.string().describe('Layout id or name'), state: z.enum(['on', 'off']) }),
    run: (c) => core('layouts.auto', { layout: c.args.layout, on: c.args.state === 'on' }),
  })
  .command('forget', {
    description: 'Take one app\'s windows out of a layout',
    args: z.object({ layout: z.string().describe('Layout id or name'), app: z.string().describe('App name or bundle id') }),
    run: (c) => core('layouts.forget', c.args),
  })
  .command('rename', {
    description: 'Rename a layout (its id stays)',
    args: layoutArg,
    options: z.object({ name: z.string() }),
    run: (c) => core('layouts.rename', { layout: c.args.layout, name: c.options.name }),
  })
  .command('remove', { description: 'Remove a layout', args: layoutArg, run: (c) => core('layouts.remove', c.args) })
  .command(layoutShortcut)

const action = z.enum(['next-display', 'previous-display', 'save-layout', 'show-hints', 'choose-folder'])
  .describe(
    'next-display or previous-display: move the front window to the next or previous display (left to right, wrapping), keeping its place and share of the screen. ' +
      'save-layout: open the Save Layout window, which updates a layout with the windows as they are now or saves them as a new one (`paneler layouts save` does the same from here). ' +
      'show-hints: label every control in the window in front; typing a label presses it (`paneler ui hints` does the same from here). ' +
      'choose-folder: over an Open or Save window, a menu of your folders to send it to (needs `paneler folders set --enabled on`)',
  )

const shortcuts = Cli.create('shortcuts', {
  description: 'Every shortcut, and the shortcuts for Paneler\'s own actions (next-display, previous-display, save-layout, show-hints, choose-folder). Positions and layouts set theirs with their own `shortcut set`',
})
  .command('check', {
    description: 'Problems with shortcuts: invalid, used twice, a macOS shortcut, or held by another app. Covers positions, layouts and actions',
    run: () => core('shortcuts.check'),
  })
  .command('list', { description: 'Paneler\'s own actions and their shortcuts', run: () => core('shortcuts.list') })
  .command('set', {
    description: 'Give an action a shortcut, e.g. `paneler shortcuts set next-display ctrl+opt+cmd+right`. No two actions, positions or layouts share one',
    args: z.object({ action, shortcut: z.string().describe('e.g. ctrl+opt+cmd+right') }),
    run: (c) => core('shortcuts.set', c.args),
  })
  .command('clear', { description: 'Remove an action\'s shortcut', args: z.object({ action }), run: (c) => core('shortcuts.clear', c.args) })

const kind = z.enum([
  'button', 'link', 'text-field', 'search-field', 'text-area', 'combo-box', 'tab', 'checkbox', 'radio',
  'popup', 'menu-button', 'slider', 'disclosure', 'menu-item', 'row', 'cell', 'color-well', 'dock-item', 'image', 'text',
]).describe('Only controls of this kind')

const uiScope = {
  app: z.string().optional().describe('The app, by name ("Mail") or bundle id. Default: the app in front, which from a terminal is the terminal'),
  window: z.number().int().optional().describe('One window by id from `paneler windows list` (default: the app\'s focused window)'),
  'all-windows': z.boolean().optional().describe('Every open window of the app, not only its focused one'),
}

/** The scope options in the app's words. */
function scope(o: { app?: string; window?: number; 'all-windows'?: boolean }) {
  return { app: o.app, window: o.window, allWindows: o['all-windows'] }
}

const pick = {
  kind: kind.optional(),
  index: z.number().int().optional().describe('When several controls match, the nth (from 1) in reading order: top to bottom, left to right'),
}

const ui = Cli.create('ui', {
  description:
    'Other apps\' buttons, links, fields and tabs, read through Accessibility: the controls keyboard hints label. ' +
    'List them as text (no screenshot), press one by its label or id, or type into a field. ' +
    'Chrome, Brave, Arc, Dia, Edge and Electron apps show their web content only while Paneler reads them; Paneler turns that on for the moment it reads and off again. ' +
    'press works with the app in the background; --click and type bring the app to the front first, because clicks and keystrokes go to the app in front',
})
  .command('list', {
    description:
      'The controls in a window, in reading order: id, kind (button, link, text-field…), label, value (fields, checkboxes), frame (global points), enabled, focused. ' +
      'An id stays the same while the window\'s layout does; truncated is true when the window had more than Paneler reads at once',
    options: z.object({
      ...uiScope,
      kind: kind.optional(),
      query: z.string().optional().describe('Only controls whose label or value contains this'),
    }),
    run: (c) => core('ui.list', { ...scope(c.options), kind: c.options.kind, query: c.options.query }),
  })
  .command('press', {
    description:
      'Press a control: by its id from `ui list`, or by its label (exact first, then the start of a label, then any part of it). ' +
      'A text field gets the cursor instead. Several matches are an AMBIGUOUS_CONTROL error listing them; pass the id, --index or --kind',
    args: z.object({ control: z.string().describe('The control\'s id or label, e.g. "Send"') }),
    options: z.object({
      ...uiScope,
      ...pick,
      click: z.boolean().optional().describe('A real mouse click at its center instead of Accessibility\'s press (brings the app to the front)'),
    }),
    run: (c) => core('ui.press', { control: c.args.control, ...scope(c.options), kind: c.options.kind, index: c.options.index, click: c.options.click }),
  })
  .command('type', {
    description:
      'Type text as keystrokes into the app\'s focused field, or into --into first. The app comes to the front first. ' +
      'A newline in the text presses Return and a tab presses Tab',
    args: z.object({ text: z.string().describe('What to type') }),
    options: z.object({
      ...uiScope,
      ...pick,
      into: z.string().optional().describe('The field to type into, by id or label, as `ui press` takes it'),
      enter: z.boolean().optional().describe('Press Return after the text'),
    }),
    run: (c) => core('ui.type', {
      text: c.args.text, into: c.options.into, enter: c.options.enter, ...scope(c.options), kind: c.options.kind, index: c.options.index,
    }),
  })
  .command('hints', {
    description: 'Show keyboard hints on screen, as their shortcut does (`paneler shortcuts set show-hints <keys>`): a label on every control; typing one presses it',
    options: z.object(uiScope),
    run: (c) => core('ui.hints', scope(c.options)),
  })

const onOff = z.enum(['on', 'off'])

const edge = z.enum(['top-left', 'top', 'top-right', 'left', 'right', 'bottom-left', 'bottom', 'bottom-right'])
  .describe('A screen edge or corner')
const point = {
  x: z.number().describe('Pointer x in global points: 0 is the main display\'s left edge'),
  y: z.number().describe('Pointer y in global points: 0 is the main display\'s top edge, growing down'),
  revealed: z.boolean().optional().describe('As if your drop zones showed (the reveal key held); default: only when reveal is always'),
}

const zonesEdge = Cli.create('edge', { description: 'What a window dropped at a screen edge or corner snaps to' })
  .command('set', {
    description:
      'Set what an edge snaps to: a position (yours or ready-made, like left-half), off, or default. ' +
      'Defaults: left-half, right-half, maximize at the top, quarters in the corners, nothing at the bottom',
    args: z.object({ edge, position: z.string().describe('Position id or name, off, or default') }),
    run: (c) => core('zones.edge.set', c.args),
  })

const zones = Cli.create('zones', {
  description:
    'Drag to snap: drag a window by its title bar and let go at a screen edge, or over a drop zone, and it snaps there. ' +
    'A drop zone is a position you mark with `paneler zones add`; zones show while you drag with the reveal key held (Shift by default). ' +
    'An edge another display touches never snaps. While macOS\'s own tiling is on (System Settings › Desktop & Dock), Paneler leaves the edges it tiles to macOS',
})
  .command('status', {
    description: 'Whether drag to snap is on, the reveal key, whether dragging a snapped window away restores its size, what each edge snaps to, your drop zones on each display, and macOS\'s own tiling',
    run: () => core('zones.status'),
  })
  .command('set', {
    description: 'Turn drag to snap on or off, pick the key that shows your drop zones while you drag (or always), or whether dragging a snapped window away gives it back its old size',
    options: z.object({
      enabled: onOff.optional().describe('Snap windows dropped on an edge or a zone'),
      reveal: z.enum(['shift', 'option', 'control', 'command', 'always']).optional()
        .describe('Hold this key while dragging to see your drop zones; always shows them on every drag'),
      restore: onOff.optional().describe('Dragging a window Paneler snapped gives it back the size it had before (default on; works with drag to snap off too)'),
    }),
    run: (c) => core('zones.set', {
      enabled: c.options.enabled === undefined ? undefined : c.options.enabled === 'on',
      reveal: c.options.reveal,
      restore: c.options.restore === undefined ? undefined : c.options.restore === 'on',
    }),
  })
  .command(zonesEdge)
  .command('add', { description: 'Make a position a drop zone', args: positionArg, run: (c) => core('zones.add', c.args) })
  .command('remove', { description: 'Stop showing a position as a drop zone', args: positionArg, run: (c) => core('zones.remove', c.args) })
  .command('hit', {
    description: 'What a window let go of at this point would snap to, without moving anything; says why when nothing',
    options: z.object(point),
    run: (c) => core('zones.hit', c.options),
  })
  .command('drop', {
    description: 'Do what letting go of a dragged window at this point does: snap it to the edge or drop zone there. Never moves Paneler\'s own windows',
    options: z.object({ ...point, ...target, 'dry-run': z.boolean().optional() }),
    run: (c) => {
      const { 'dry-run': dryRun, ...rest } = c.options
      return core('zones.drop', { ...rest, dryRun })
    },
  })

const folderArg = z.object({ path: z.string().describe('The folder, e.g. ~/Downloads') })

const folders = Cli.create('folders', {
  description:
    'Folder jumping: send the Open or Save window an app shows to a folder open in Finder, a favorite or a recent one. Off by default. ' +
    'While it is on, clicking a Finder window sends the Open or Save window in front to that folder. ' +
    'It works in apps that use macOS\'s own Open and Save windows; apps that draw their own (GIMP, many Java apps) are left alone. It never presses Open, Save or Cancel',
})
  .command('status', {
    description: 'Whether it is on, your favorites, recent folders, the folders open in Finder, and the Open or Save window showing now',
    options: z.object({ app: z.string().optional().describe('Look only at this app, by name or bundle id') }),
    run: (c) => core('folders.status', c.options),
  })
  .command('set', {
    description: 'Turn folder jumping on or off, or whether clicking a Finder window jumps',
    options: z.object({
      enabled: onOff.optional().describe('Folder jumping (default off)'),
      'finder-click': onOff.optional().describe('Clicking a Finder window sends the Open or Save window in front to its folder (default on)'),
    }),
    run: (c) => core('folders.set', {
      enabled: c.options.enabled === undefined ? undefined : c.options.enabled === 'on',
      finderClick: c.options['finder-click'] === undefined ? undefined : c.options['finder-click'] === 'on',
    }),
  })
  .command('add', { description: 'Add a favorite folder', args: folderArg, run: (c) => core('folders.add', { path: absolute(c.args.path) }) })
  .command('remove', { description: 'Remove a favorite folder (the folder itself is untouched)', args: folderArg, run: (c) => core('folders.remove', { path: absolute(c.args.path) }) })
  .command('forget', { description: 'Clear the recent folders', run: () => core('folders.forget') })
  .command('jump', {
    description:
      'Send the Open or Save window showing now to a folder. Without a path: the folder of the front Finder window. ' +
      'Brings the window\'s app to the front, and works with folder jumping off too',
    args: z.object({ path: z.string().optional().describe('The folder, e.g. ~/Downloads') }),
    options: z.object({
      app: z.string().optional().describe('The app showing the window, by name or bundle id (default: the app in front, else the only one showing)'),
      'finder-window': z.number().int().optional().describe('Take the folder from this Finder window (ids from `paneler folders status`)'),
      'dry-run': z.boolean().optional().describe('Say which window and folder, without changing anything'),
    }),
    run: (c) => core('folders.jump', {
      path: c.args.path === undefined ? undefined : absolute(c.args.path),
      app: c.options.app,
      finderWindow: c.options['finder-window'],
      dryRun: c.options['dry-run'],
    }),
  })

const animation = Cli.create('animation', {
  description:
    'Snap animation: a window you snap (a position\'s shortcut, `paneler snap` and `move`, a drop at an edge or on a zone) glides to its place instead of jumping. ' +
    'Off by default. Moves to another display and putting a layout back stay instant, and so does everything while macOS\'s Reduce Motion is on',
})
  .command('status', {
    description: 'Whether snapped windows animate, the duration in milliseconds, the easing, the easings to pick from, and whether Reduce Motion stops it',
    run: () => core('animation.status'),
  })
  .command('set', {
    description: 'Turn snap animation on or off, or change how long it takes and how it eases',
    options: z.object({
      enabled: onOff.optional().describe('Animate windows as they snap (default off)'),
      duration: z.number().int().min(50).max(1000).optional().describe('How long the glide takes, in milliseconds: 50 to 1000 (default 200)'),
      easing: z.enum(['ease-out', 'ease-in-out', 'snappy', 'linear']).optional()
        .describe('ease-out starts quickly and settles gently (default); ease-in-out starts and ends gently; snappy leaps most of the way, then eases in; linear keeps one speed'),
    }),
    run: (c) => core('animation.set', {
      enabled: c.options.enabled === undefined ? undefined : c.options.enabled === 'on',
      duration: c.options.duration,
      easing: c.options.easing,
    }),
  })

const textSize = Cli.create('text-size', {
  description: "How large Paneler's own words are: Settings, the tour, its panels, messages and keyboard hints. Buttons, rows and icons follow (this Mac only)",
})
  .command('get', { description: 'The text size, its points, and the sizes to pick from', run: () => core('text-size.get') })
  .command('set', {
    description: 'Choose the text size. Everything Paneler shows changes at once',
    options: z.object({
      size: z.enum(['small', 'default', 'large', 'larger', 'largest'])
        .describe('Body text is 12 pt at small, 13 at default (the macOS standard), 14 at large, 16 at larger and 18 at largest'),
    }),
    run: (c) => core('text-size.set', { size: c.options.size }),
  })

const config = Cli.create('config', { description: 'paneler.json, the one file that holds your displays and positions' })
  .command('path', { description: 'Where paneler.json and this Mac\'s own files are', run: () => core('config.path') })
  .command('check', {
    description: 'Check paneler.json (or another file) for problems, without changing anything',
    options: z.object({ file: z.string().optional().describe('Another file to check') }),
    run: (c) => core('config.check', { file: absolute(c.options.file) }),
  })
  .command('show', { description: 'The whole of paneler.json', run: () => core('config.show') })

const sync = Cli.create('sync', {
  description: 'Share positions between Macs: put paneler.json in a folder your sync service keeps (iCloud Drive, Dropbox, Google Drive, Box)',
})
  .command('status', { description: 'The settings folder, whether it is there, and any conflicting copies a sync service left', run: () => core('sync.status') })
  .command('folder', {
    description: 'Use this folder for paneler.json. If it already has one (from another Mac), this Mac uses it; else this Mac\'s file is copied there',
    args: z.object({ path: z.string().describe('A folder, e.g. "~/Library/Mobile Documents/com~apple~CloudDocs/Paneler"') }),
    run: (c) => core('sync.folder.set', { path: absolute(c.args.path) }),
  })
  .command('reset', { description: 'Keep paneler.json on this Mac only again, with the settings it uses now. The synced file stays for your other Macs', run: () => core('sync.folder.reset') })

const login = Cli.create('login', {
  description:
    'Whether Paneler opens when you log in. While it does, macOS also opens it again by itself if it ever quits unexpectedly (a crash); ' +
    'quitting it from its menu, or a plain kill, leaves it quit',
})
  .command('status', {
    description: 'Whether Paneler opens at login and reopens if it quits unexpectedly, and whether the running copy is the one macOS reopens',
    run: () => core('login.status'),
  })
  .command('set', {
    description: 'Turn Open at Login (and reopening after a crash) on or off. macOS lists it under System Settings › General › Login Items. A test run (PANELER_HOME) never changes it',
    args: z.object({ state: z.enum(['on', 'off']) }),
    run: (c) => core('login.set', { on: c.args.state === 'on' }),
  })

const updates = Cli.create('updates', { description: 'How Paneler updates itself (this Mac only)' })
  .command('status', {
    description: 'The version, whether Paneler checks for updates every hour, whether it installs them by itself, and any update waiting to install',
    run: () => core('updates.status'),
  })
  .command('set', {
    description: 'Turn the hourly check, or installing updates by itself, on or off. Installs happen once the Mac has been idle two minutes, or when Paneler quits',
    options: z.object({
      checks: onOff.optional().describe('Look for a new version every hour'),
      install: onOff.optional().describe('Download updates in the background and restart into them while the Mac is idle, instead of asking first'),
    }),
    run: (c) => core('updates.set', {
      checks: c.options.checks === undefined ? undefined : c.options.checks === 'on',
      install: c.options.install === undefined ? undefined : c.options.install === 'on',
    }),
  })
  .command('check', { description: 'Look for a new version now (Paneler shows what it finds)', run: () => core('updates.check') })
  .command('install', {
    description: 'Install the downloaded update now and restart Paneler (shortcuts come back as it starts)',
    run: () => core('updates.install'),
  })

/** BetterTouchTool's triggers: from a file, else straight from BetterTouchTool
 *  (`get_triggers` over AppleScript; macOS asks once to let this terminal
 *  control BetterTouchTool). */
/** How long to wait for BetterTouchTool, including macOS's permission prompt. */
export const BTT_TIMEOUT_MS = 60_000

export function bttTriggers(file: string | undefined, run = spawnSync): string {
  if (file) {
    const path = file.replace(/^~(?=$|\/)/, homedir())
    try {
      const bytes = readFileSync(path)
      if (bytes.subarray(0, 2).toString('latin1') === 'PK') {
        throw new Errors.IncurError({
          code: 'BAD_INPUT',
          message: `${file} is a zip archive.`,
          hint: 'Unzip it (double-click it in Finder) and pass the .bttpreset or .json file inside.',
        })
      }
      return bytes.toString('utf8')
    } catch (e) {
      if (e instanceof Errors.IncurError) throw e
      throw new Errors.IncurError({ code: 'BAD_INPUT', message: `Couldn't read ${file}: ${(e as Error).message}` })
    }
  }
  // macOS asks once whether this terminal may control BetterTouchTool, and
  // osascript waits on that prompt. Give a person time to answer it, but
  // never hang an agent that can't.
  const r = run('osascript', ['-e', 'tell application "BetterTouchTool" to get_triggers'], {
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
    timeout: BTT_TIMEOUT_MS,
    killSignal: 'SIGKILL',
  })
  const allow =
    'Allow it in System Settings › Privacy & Security › Automation (BetterTouchTool under your terminal), ' +
    'or export a preset (BetterTouchTool › Presets › Export) and pass its file.'
  if (r.error && (r.error as NodeJS.ErrnoException).code === 'ETIMEDOUT') {
    throw new Errors.IncurError({
      code: 'BTT_UNAVAILABLE',
      message: `BetterTouchTool didn't answer within ${BTT_TIMEOUT_MS / 1000} seconds. macOS may be asking whether this terminal can control it.`,
      hint: allow,
    })
  }
  if (r.status !== 0 || !String(r.stdout ?? '').trim()) {
    throw new Errors.IncurError({
      code: 'BTT_UNAVAILABLE',
      message: `Couldn't read BetterTouchTool's triggers: ${String(r.stderr ?? '').trim() || 'it gave nothing back'}.`,
      hint: `Open BetterTouchTool. ${allow}`,
    })
  }
  return String(r.stdout)
}

const imports = Cli.create('import', { description: 'Bring window positions over from another app' })
  .command('btt', {
    description:
      'Turn BetterTouchTool window actions into positions, with their keyboard shortcuts: exact positions, halves, thirds, quarters, ' +
      'custom anchors and grid cycles. "Move Window to Next Monitor" becomes the next-display shortcut (in `shortcuts` of the answer). Reads BetterTouchTool directly, or a preset file it exported. Lists what it skipped and why. ' +
      'Existing positions with the same name are left alone unless --replace',
    args: z.object({ file: z.string().optional().describe('An exported .bttpreset or JSON file (default: ask BetterTouchTool)') }),
    options: z.object({
      'dry-run': z.boolean().optional().describe('Show what would be imported, without changing anything'),
      replace: z.boolean().optional().describe('Overwrite positions that have the same id'),
    }),
    run: (c) => core('import.btt', {
      json: bttTriggers(c.args.file),
      dryRun: c.options['dry-run'],
      replace: c.options.replace,
    }),
  })

const command = Cli.create('command', { description: 'The paneler command itself' })
  .command('install', {
    description: 'Link this command into ~/.local/bin, so `paneler` works in any terminal. Another program called paneler there is left alone. onPath says whether ~/.local/bin is on your PATH',
    run: () => core('command.install', { path: process.env.PATH }),
  })

// The Paneler skill (skills/paneler/SKILL.md, bundled in the app) in the
// folders coding agents read skills from, as Settings › Agents › Install Skill
// does. Only files in your home folder; nothing is downloaded.
const agentIds = z.string().describe('Agents, comma-separated: claude-code, codex, cursor, gemini-cli, github-copilot, opencode, windsurf, amp, goose, cline')
const agentSkill = Cli.create('agent-skill', {
  description: 'The Paneler skill for your coding agents (Claude Code, Codex, Cursor and others): see where it is, install it, remove it. It teaches an agent the paneler command, and has it install Paneler first on a Mac without it',
})
  .command('status', {
    description: 'The coding agents found in your home folder (and any other that has the skill), where each reads skills, and whether the skill is installed, outdated, missing or another skill. known lists every agent id Paneler can install for',
    run: () => core('agent-skill.status'),
  })
  .command('install', {
    description: "Install this copy's skill for the coding agents found in your home folder, or the ones named. Replaces an older Paneler skill, never another skill",
    options: z.object({ agents: agentIds.optional() }),
    run: (c) => core('agent-skill.install', { agents: c.options.agents }),
  })
  .command('remove', {
    description: 'Remove the Paneler skill from every agent that has it, or from the ones named',
    options: z.object({ agents: agentIds.optional() }),
    run: (c) => core('agent-skill.remove', { agents: c.options.agents }),
  })

const tourStep = {
  step: z.string().optional().describe('One step, by id from `paneler tour status`'),
  topic: z.string().optional().describe('Every step of one topic, by id from `paneler tour status`'),
}

const tour = Cli.create('tour', {
  description:
    'Paneler\'s tour: the first-run steps and What\'s New after an update, one list of steps, each with the control it shows and the paneler command that does the same. ' +
    'It opens by itself only once, on the first run. Use `paneler tour status` as a checklist when setting Paneler up for someone',
})
  .command('status', {
    description: 'Every topic and step: what this Mac has seen, what is new since, whether it applies here, and the command that does what the step\'s control does',
    run: () => core('tour.status'),
  })
  .command('show', {
    description: 'Open the tour window: the whole tour, or one topic',
    options: z.object({ topic: tourStep.topic }),
    run: (c) => core('tour.show', { topic: c.options.topic }),
  })
  .command('new', {
    description: 'Open the tour window on What\'s New: only the steps added or changed since this Mac last saw the tour',
    run: () => core('tour.show', { only: 'new' }),
  })
  .command('done', {
    description: 'Mark the whole tour seen without showing it (or one --step or --topic). What\'s New then holds only what comes later',
    options: z.object(tourStep),
    run: (c) => core('tour.done', c.options),
  })
  .command('reset', {
    description: 'Forget what was seen, so the first run shows again the next time Paneler starts (or one --step or --topic shows under What\'s New)',
    options: z.object(tourStep),
    run: (c) => core('tour.reset', c.options),
  })

// The changelog this copy of Paneler was built with (the Changelog page shows
// the same). Read-only: it comes from git history at build time.
const changelog = Cli.create('changelog', {
  description: 'What changed in each release of Paneler, newest first, as built into this copy',
})
  .command('list', {
    description: 'Releases with their date and changes, each linked to its pull request, newest first',
    options: z.object({
      since: z.string().regex(/^\d+\.\d+\.\d+$/, 'a version such as 0.1.20').optional().describe('Only releases newer than this version, e.g. 0.1.20'),
      limit: z.number().int().positive().optional().describe('At most this many releases'),
    }),
    run: (c) => core('changelog.list', c.options),
  })

export const cli = Cli.create('paneler', {
  description:
    'Snap windows to exact places you define, per display and resolution, with your own shortcuts. ' +
    'Words: a position is a named place for a window with a keyboard shortcut (like "Left half" or "Code"); ' +
    'it holds a frame (x, y, w, h) for each display, and can hold several frames on one display, which pressing the shortcut again steps through. ' +
    'A display key is the name you give a display (like "studio"). ' +
    'A layout remembers where each app\'s windows go for a set of displays, and puts them all back with one shortcut. ' +
    'Actions are Paneler\'s own shortcuts: next-display and previous-display move the front window to another display, save-layout opens the Save Layout window, show-hints labels every control in the window in front, and choose-folder lists your folders over an Open or Save window (`paneler shortcuts set`). ' +
    'Other apps\' controls: `paneler ui list --app Mail` lists every button, link and field as text, `paneler ui press "Send" --app Mail` presses one, and `paneler ui type` types into a field (`paneler ui`). ' +
    'Drag to snap: a window let go of at a screen edge, or over a drop zone (a position marked with `paneler zones add`), snaps there (`paneler zones`); drag a snapped window away and it gets back the size it had before (`paneler windows restore` does the same). ' +
    'Snapped windows can glide to their place instead of jumping (`paneler animation set --enabled on`). ' +
    'Open and Save windows can jump to a folder open in Finder, a favorite or a recent one (`paneler folders`, off by default). ' +
    'To set Paneler up for someone: run `paneler doctor`, then `paneler displays list`, then add positions with `paneler positions add` and `paneler positions frame set`, ' +
    'or capture where a window is now with `paneler positions capture`. ' +
    'Everything the Paneler window can do: displays, positions, frames, shortcuts, snapping and moving windows, and syncing paneler.json between Macs. ' +
    'For coding agents: `paneler agent-skill install` installs the Paneler skill for Claude Code, Codex, Cursor and others. ' +
    'The tour (`paneler tour status`) lists every feature with the command that does what its control does, and `paneler changelog list` what changed in each release. ' +
    'Coordinates are points; a frame is measured from its display\'s top-left corner.',
  // Set at build time from Info.plist (the Makefile's cli target).
  version: process.env.PANELER_VERSION ?? 'dev',
  update: false,
})
  .command('status', {
    description: 'Permission, settings folder, positions, displays, problems in paneler.json, shortcut problems, sync conflicts',
    run: () => core('status'),
  })
  .command('doctor', {
    description:
      'Check everything that can stop a shortcut from working: Accessibility, paneler.json, shortcuts other apps hold, unnamed displays, ' +
      'positions with no frame on a connected display, sync conflicts, Open at Login and the paneler command. Each check has a status ' +
      '(ok, warn, fail), what is wrong, and the command that fixes it. ok is false when anything fails',
    run: () => core('doctor', { path: process.env.PATH }),
  })
  .command('snap', {
    description: 'Snap a window into a position: the frame for the display it is on (or --display). On a position with several places on one display, pressing again moves to the next. Returns the requested and actual frame',
    args: positionArg,
    options: z.object({
      ...target,
      display: z.string().optional().describe('Snap onto this display (key, id, main or builtin) instead of the window\'s own'),
      'dry-run': z.boolean().optional().describe('Say where it would go, without moving it'),
    }),
    run: (c) => core('snap', {
      position: c.args.position,
      window: c.options.window,
      app: c.options.app,
      display: c.options.display,
      dryRun: c.options['dry-run'],
    }),
  })
  .command('move', {
    description:
      'Move a window once, without a position. With --x --y --w --h: that exact frame. With only --display: onto that display, ' +
      'keeping its place and share of the screen (a left half stays a left half). `paneler move --display next` (or previous) ' +
      'moves it to the next display left to right, wrapping around; give that a shortcut with `paneler shortcuts set next-display <keys>`',
    options: z.object({
      x: frame.x.optional(),
      y: frame.y.optional(),
      w: frame.w.optional(),
      h: frame.h.optional(),
      area: frame.area,
      anchor: frame.anchor,
      unit: frame.unit,
      ...target,
      display: z.string().optional()
        .describe('next, previous, or a display (key, id, main or builtin). With a frame: measure from it; default: the window\'s display'),
      'dry-run': z.boolean().optional(),
    }),
    run: (c) => {
      const { 'dry-run': dryRun, ...rest } = c.options
      return core('move', { ...rest, dryRun })
    },
  })
  .command('support', {
    description: 'Paneler is free and open source. The link where you can pay what it is worth to you, if you want to',
    run: () => core('support'),
  })
  .command('preview', {
    description: 'Outline where a position would put a window, for a moment, without moving anything',
    args: positionArg,
    options: z.object({
      display: z.string().optional().describe('Display key (default: the focused window\'s display)'),
      ...target,
    }),
    run: (c) => core('preview', { position: c.args.position, ...c.options }),
  })
  .command(positions)
  .command(layouts)
  .command(displays)
  .command(windows)
  .command(shortcuts)
  .command(zones)
  .command(animation)
  .command(textSize)
  .command(folders)
  .command(config)
  .command(sync)
  .command(login)
  .command(updates)
  .command(imports)
  .command(command)
  .command(agentSkill)
  .command(tour)
  .command(changelog)
  .command(ui)

if (import.meta.main) cli.serve()
