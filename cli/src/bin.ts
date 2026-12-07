// The perch command, for people and coding agents.
//
// Every command is one request to the running Perch app over its socket
// (`{"command": "snap", "input": {...}}`): only the app holds the permission
// to move other apps' windows, and every check and every write happens in the
// same Swift code the menu bar and Settings window use. This file only
// describes the commands (for --help, --llms, skills and MCP) and passes
// inputs through. If Perch isn't running, the command starts it.
//
// No network: incur's update check is off (`update: false`).

import { spawnSync } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import { connect } from 'node:net'
import { homedir } from 'node:os'
import { isAbsolute, join, resolve } from 'node:path'
import { Cli, Errors, z } from 'incur'

/** Where the app listens: PERCH_SOCKET, else PERCH_HOME/perch.sock, else the
 *  standard Application Support folder. */
export function socketPath(env: NodeJS.ProcessEnv = process.env): string {
  if (env.PERCH_SOCKET) return env.PERCH_SOCKET
  if (env.PERCH_HOME) return join(env.PERCH_HOME.replace(/^~(?=$|\/)/, homedir()), 'perch.sock')
  return join(homedir(), 'Library', 'Application Support', 'Perch', 'perch.sock')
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
        reject(Object.assign(new Error(`Perch gave an answer that isn't JSON: ${buffer.slice(0, 200)}`), { code: 'BAD_ANSWER' }))
      }
    })
    socket.on('error', (e) => {
      clearTimeout(timer)
      reject(e)
    })
  })
}

const notRunning = new Set(['ENOENT', 'ECONNREFUSED'])

/** Starts Perch in the background, without taking focus. */
function launchApp(env: NodeJS.ProcessEnv): boolean {
  if (process.platform !== 'darwin' || env.PERCH_NO_LAUNCH) return false
  const args = ['-g', '-b', 'com.wkoutre.perch']
  if (env.PERCH_HOME) args.unshift('--env', `PERCH_HOME=${env.PERCH_HOME}`)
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
    if (!notRunning.has(code)) throw new Errors.IncurError({ code: 'APP_FAILED', message: `Perch didn't answer: ${String(e)}` })
    if (!launchApp(process.env)) {
      throw new Errors.IncurError({
        code: 'APP_NOT_RUNNING',
        message: `Perch isn't running (no socket at ${path}).`,
        hint: 'Open Perch.app, then try again.',
      })
    }
    env = await waitForApp(path, command, clean)
  }
  if (!env.ok) {
    throw new Errors.IncurError({
      code: env.error?.code ?? 'FAILED',
      message: env.error?.message ?? 'Perch refused.',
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
    message: 'Started Perch, but it didn\'t answer within 10 seconds.',
    hint: 'Open Perch.app and check its menu bar icon.',
  })
}

// Shared options.

const target = {
  window: z.number().int().optional().describe('Window id from `perch windows list` (default: the focused window)'),
  app: z.string().optional().describe('The first window of this app, by name ("Safari") or bundle id'),
}

const area = z.enum(['full', 'visible']).optional()
  .describe('full (default): measured from the display\'s top-left corner. visible: from below the menu bar and beside the Dock')

const anchor = z.enum(['top-left', 'top-right', 'bottom-left', 'bottom-right', 'center']).optional()
  .describe('Which corner x and y are measured from (default top-left). center: x and y offset the window\'s center')

const frame = {
  x: z.number().describe('Points from the left (or from the anchor corner)'),
  y: z.number().describe('Points from the top (or from the anchor corner)'),
  w: z.number().describe('Width in points'),
  h: z.number().describe('Height in points'),
  area,
  anchor,
}

const spotArg = z.object({ spot: z.string().describe('Spot id or name, from `perch spots list`') })

// Commands.

const displays = Cli.create('displays', {
  description: 'Displays: what is connected, and the short keys (like studio or laptop) your spots use for them',
})
  .command('list', {
    description: 'Connected displays (id, key, name, resolution in points and pixels, scale, frame, visible area, UUID, vendor, model, serial), then known ones that aren\'t connected',
    run: () => core('displays.list'),
  })
  .command('name', {
    description: 'Give a connected display a key (or rename its key everywhere). Perch stores how to recognize it: UUID, serial, vendor and model',
    args: z.object({ display: z.string().describe('Display id, its current key, main, or builtin') }),
    options: z.object({
      as: z.string().describe('The key: lowercase letters, digits and dashes, e.g. studio'),
      title: z.string().optional().describe('A friendly name shown in Perch, e.g. "Studio Display"'),
    }),
    run: (c) => core('displays.name', { display: c.args.display, as: c.options.as, title: c.options.title }),
  })
  .command('forget', {
    description: 'Forget a display. Refused while spots use it, unless --force, which also removes those frames',
    args: z.object({ display: z.string().describe('The display\'s key') }),
    options: z.object({ force: z.boolean().optional().describe('Also remove its frames from every spot') }),
    run: (c) => core('displays.forget', { display: c.args.display, force: c.options.force }),
  })

const windows = Cli.create('windows', { description: 'Windows Perch can move' })
  .command('list', {
    description: 'Open windows, front app first: id, app, bundle id, title, frame (global points, top-left origin), full screen, minimized',
    options: z.object({ app: z.string().optional().describe('Only this app, by name or bundle id') }),
    run: (c) => core('windows.list', c.options),
  })
  .command('focused', {
    description: 'The focused window (when run from a terminal, that is the terminal\'s window)',
    run: () => core('windows.focused'),
  })

const frames = Cli.create('frame', { description: 'A spot\'s frames: one place per display (and optionally per resolution)' })
  .command('set', {
    description: 'Set the spot\'s frame for a display. Replaces the frame for the same display and resolution, unless --append (cycle) or --index',
    args: spotArg,
    options: z.object({
      display: z.string().describe('Display key from `perch displays list`'),
      size: z.string().optional().describe('Only at this resolution in points, e.g. 2560x1440 (default: any resolution)'),
      ...frame,
      append: z.boolean().optional().describe('Add another frame for the same display; pressing the shortcut again cycles through them'),
      index: z.number().int().optional().describe('Replace the frame at this index (from `perch spots show`)'),
    }),
    run: (c) => core('spots.frame.set', { spot: c.args.spot, ...c.options }),
  })
  .command('remove', {
    description: 'Remove the spot\'s frames for a display (and resolution), or one frame by --index',
    args: spotArg,
    options: z.object({
      display: z.string().optional().describe('Display key'),
      size: z.string().optional().describe('The resolution the frame is for, e.g. 2560x1440'),
      index: z.number().int().optional().describe('Remove only the frame at this index'),
    }),
    run: (c) => core('spots.frame.remove', { spot: c.args.spot, ...c.options }),
  })

const shortcut = Cli.create('shortcut', { description: 'A spot\'s global keyboard shortcut' })
  .command('set', {
    description: 'Set the shortcut, e.g. ctrl+opt+cmd+1 or cmd+shift+left. Modifiers: ctrl, opt, shift, cmd. Keys: a-z, 0-9, f1-f20, arrows, space, return, tab, punctuation names',
    args: z.object({
      spot: z.string().describe('Spot id or name'),
      shortcut: z.string().describe('e.g. ctrl+opt+cmd+1'),
    }),
    run: (c) => core('spots.shortcut.set', c.args),
  })
  .command('clear', { description: 'Remove the shortcut', args: spotArg, run: (c) => core('spots.shortcut.clear', c.args) })

const spots = Cli.create('spots', {
  description: 'Spots: named places for a window, with one exact frame per display, and a shortcut',
})
  .command('list', { description: 'Every spot with its shortcut and frames', run: () => core('spots.list') })
  .command('show', { description: 'One spot', args: spotArg, run: (c) => core('spots.show', c.args) })
  .command('add', {
    description: 'Add a spot',
    options: z.object({
      name: z.string().describe('e.g. Code'),
      id: z.string().optional().describe('Id for commands (default: made from the name)'),
      shortcut: z.string().optional().describe('e.g. ctrl+opt+cmd+1'),
      display: z.string().optional().describe('Always snap onto this display key, wherever the window is'),
      fallback: z.enum(['none', 'scale']).optional().describe('On a display with no frame: none (say so) or scale another display\'s frame'),
    }),
    run: (c) => core('spots.add', c.options),
  })
  .command('capture', {
    description: 'Save where a window is now as the spot\'s frame for its display. Creates the spot, and names the display, if needed',
    args: spotArg,
    options: z.object({
      ...target,
      name: z.string().optional().describe('Name for a new spot (default: the spot argument)'),
      new: z.boolean().optional().describe('Only create a new spot; refuse (SPOT_EXISTS) if one with this id or name exists'),
      'this-resolution': z.boolean().optional().describe('Only use this frame at the display\'s current resolution'),
      area,
      append: z.boolean().optional().describe('Add another frame for this display to cycle through, instead of replacing'),
    }),
    run: (c) => core('spots.capture', {
      spot: c.args.spot,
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
    description: 'Pin a spot to a display (--display none unpins) or set its fallback',
    args: spotArg,
    options: z.object({
      display: z.string().optional().describe('Display key, or none'),
      fallback: z.enum(['none', 'scale']).optional(),
    }),
    run: (c) => core('spots.set', { spot: c.args.spot, ...c.options }),
  })
  .command('rename', {
    description: 'Rename a spot (its id stays)',
    args: spotArg,
    options: z.object({ name: z.string() }),
    run: (c) => core('spots.rename', { spot: c.args.spot, name: c.options.name }),
  })
  .command('remove', { description: 'Remove a spot', args: spotArg, run: (c) => core('spots.remove', c.args) })
  .command(frames)
  .command(shortcut)

const shortcuts = Cli.create('shortcuts', { description: 'Every spot\'s shortcut' })
  .command('check', {
    description: 'Problems with shortcuts: invalid, used twice, a macOS shortcut, or held by another app',
    run: () => core('shortcuts.check'),
  })

const config = Cli.create('config', { description: 'perch.json, the one file that holds your displays and spots' })
  .command('path', { description: 'Where perch.json and this Mac\'s own files are', run: () => core('config.path') })
  .command('check', {
    description: 'Check perch.json (or another file) for problems, without changing anything',
    options: z.object({ file: z.string().optional().describe('Another file to check') }),
    run: (c) => core('config.check', { file: absolute(c.options.file) }),
  })
  .command('show', { description: 'The whole of perch.json', run: () => core('config.show') })

const sync = Cli.create('sync', {
  description: 'Share spots between Macs: put perch.json in a folder your sync service keeps (iCloud Drive, Dropbox, Google Drive, Box)',
})
  .command('status', { description: 'The settings folder, and any conflicting copies a sync service left', run: () => core('sync.status') })
  .command('folder', {
    description: 'Use this folder for perch.json. If it already has one (from another Mac), this Mac uses it; else this Mac\'s file is copied there',
    args: z.object({ path: z.string().describe('A folder, e.g. "~/Library/Mobile Documents/com~apple~CloudDocs/Perch"') }),
    run: (c) => core('sync.folder.set', { path: absolute(c.args.path) }),
  })
  .command('reset', { description: 'Keep perch.json on this Mac only again', run: () => core('sync.folder.reset') })

const login = Cli.create('login', { description: 'Whether Perch opens when you log in' })
  .command('status', { description: 'Whether Perch opens at login', run: () => core('login.status') })
  .command('set', {
    description: 'Turn Open at Login on or off (macOS lists it under System Settings › General › Login Items)',
    args: z.object({ state: z.enum(['on', 'off']) }),
    run: (c) => core('login.set', { on: c.args.state === 'on' }),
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
      'Turn BetterTouchTool window actions into spots, with their keyboard shortcuts: exact positions, halves, thirds, quarters, ' +
      'custom anchors and grid cycles. Reads BetterTouchTool directly, or a preset file it exported. Lists what it skipped and why. ' +
      'Existing spots with the same name are left alone unless --replace',
    args: z.object({ file: z.string().optional().describe('An exported .bttpreset or JSON file (default: ask BetterTouchTool)') }),
    options: z.object({
      'dry-run': z.boolean().optional().describe('Show what would be imported, without changing anything'),
      replace: z.boolean().optional().describe('Overwrite spots that have the same id'),
    }),
    run: (c) => core('import.btt', {
      json: bttTriggers(c.args.file),
      dryRun: c.options['dry-run'],
      replace: c.options.replace,
    }),
  })

const command = Cli.create('command', { description: 'The perch command itself' })
  .command('install', {
    description: 'Link this command into ~/.local/bin, so `perch` works in any terminal. Another program called perch there is left alone. onPath says whether ~/.local/bin is on your PATH',
    run: () => core('command.install', { path: process.env.PATH }),
  })

export const cli = Cli.create('perch', {
  description:
    'Snap windows to exact frames you define, per display and resolution, with your own shortcuts. ' +
    'Everything the Perch window can do: displays, spots, frames, shortcuts, snapping and moving windows, and syncing perch.json between Macs. ' +
    'Coordinates are points; a frame is measured from its display\'s top-left corner.',
  // Set at build time from Info.plist (the Makefile's cli target).
  version: process.env.PERCH_VERSION ?? 'dev',
  update: false,
})
  .command('status', {
    description: 'Permission, settings folder, spots, displays, problems in perch.json, shortcut problems, sync conflicts',
    run: () => core('status'),
  })
  .command('doctor', {
    description:
      'Check everything that can stop a shortcut from working: Accessibility, perch.json, shortcuts other apps hold, unnamed displays, ' +
      'spots with no frame on a connected display, sync conflicts, Open at Login and the perch command. Each check has a status ' +
      '(ok, warn, fail), what is wrong, and the command that fixes it. ok is false when anything fails',
    run: () => core('doctor', { path: process.env.PATH }),
  })
  .command('snap', {
    description: 'Snap a window into a spot: the frame for the display it is on (or --display). Pressing again on a spot with several frames cycles. Returns the requested and actual frame',
    args: spotArg,
    options: z.object({
      ...target,
      display: z.string().optional().describe('Snap onto this display (key, id, main or builtin) instead of the window\'s own'),
      'dry-run': z.boolean().optional().describe('Say where it would go, without moving it'),
    }),
    run: (c) => core('snap', {
      spot: c.args.spot,
      window: c.options.window,
      app: c.options.app,
      display: c.options.display,
      dryRun: c.options['dry-run'],
    }),
  })
  .command('move', {
    description: 'Move and resize a window to an exact frame, once, without a spot',
    options: z.object({
      ...frame,
      ...target,
      display: z.string().optional().describe('Measure from this display (key, id, main or builtin); default: the window\'s'),
      'dry-run': z.boolean().optional(),
    }),
    run: (c) => {
      const { 'dry-run': dryRun, ...rest } = c.options
      return core('move', { ...rest, dryRun })
    },
  })
  .command('preview', {
    description: 'Outline where a spot would put a window, for a moment, without moving anything',
    args: spotArg,
    options: z.object({
      display: z.string().optional().describe('Display key (default: the focused window\'s display)'),
      ...target,
    }),
    run: (c) => core('preview', { spot: c.args.spot, ...c.options }),
  })
  .command(spots)
  .command(displays)
  .command(windows)
  .command(shortcuts)
  .command(config)
  .command(sync)
  .command(login)
  .command(imports)
  .command(command)

if (import.meta.main) cli.serve()
