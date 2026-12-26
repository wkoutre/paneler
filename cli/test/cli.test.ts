// Runs the CLI as an agent would, against a stand-in for the app's socket:
// what matters here is that every command sends the right request and turns
// the app's answer (or its absence) into the right output and exit code. The
// app's own handling of each request is tested in Swift (Tests/PanelerCoreTests).
import { afterAll, beforeAll, describe, expect, test } from 'bun:test'
import { spawn, spawnSync } from 'node:child_process'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { createServer, type Server } from 'node:net'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const bin = join(import.meta.dir, '..', 'src', 'bin.ts')
const dir = mkdtempSync(join(tmpdir(), 'paneler-cli-'))
const socket = join(dir, 'paneler.sock')
let server: Server
let last: { command: string; input: Record<string, unknown> } | undefined

beforeAll(async () => {
  server = createServer((c) => {
    let buf = ''
    c.setEncoding('utf8')
    c.on('data', (d) => {
      buf += d
      if (!buf.includes('\n')) return
      last = JSON.parse(buf)
      const answer = last!.command === 'positions.show' && last!.input.position === 'nope'
        ? { version: 1, ok: false, error: { code: 'UNKNOWN_POSITION', message: 'No position nope.', hint: 'paneler positions list' } }
        : { version: 1, ok: true, data: { echo: last } }
      c.end(JSON.stringify(answer))
    })
  })
  await new Promise<void>((r) => server.listen(socket, r))
})

afterAll(() => {
  server.close()
  rmSync(dir, { recursive: true, force: true })
})

/** Runs paneler asynchronously, so the in-process server can answer. */
function run(args: string[], env: Record<string, string> = { PANELER_SOCKET: socket }) {
  return new Promise<{ code: number | null; json: any; stdout: string; stderr: string }>((resolve) => {
    const p = spawn('bun', [bin, ...args, '--json'], { env: { ...process.env, PANELER_NO_LAUNCH: '1', ...env } })
    let stdout = ''
    let stderr = ''
    p.stdout.on('data', (d) => (stdout += d))
    p.stderr.on('data', (d) => (stderr += d))
    p.on('close', (code) => {
      let json: any
      try { json = JSON.parse(stdout) } catch {}
      resolve({ code, json, stdout, stderr })
    })
  })
}

describe('paneler CLI', () => {
  // One test per command: each spawns the CLI, and bun gives a test 5 s, so
  // one test running every case outgrew it on macOS's slower spawns.
  const cases: [string[], string, Record<string, unknown>][] = [
    [['status'], 'status', {}],
    [['support'], 'support', {}],
    [['doctor'], 'doctor', { path: process.env.PATH }],
    [['positions', 'presets', 'add', 'halves,thirds'], 'positions.presets.add', { sets: 'halves,thirds' }],
    [['layouts', 'save', 'Desk', '--shortcut', 'ctrl+opt+cmd+l', '--auto'], 'layouts.save', { layout: 'Desk', shortcut: 'ctrl+opt+cmd+l', auto: true }],
    [['layouts', 'save', 'desk', '--update', '--dry-run'], 'layouts.save', { layout: 'desk', update: true, dryRun: true }],
    [['layouts', 'save', 'Studio', '--new'], 'layouts.save', { layout: 'Studio', new: true }],
    [['shortcuts', 'set', 'save-layout', 'ctrl+opt+cmd+s'], 'shortcuts.set', { action: 'save-layout', shortcut: 'ctrl+opt+cmd+s' }],
    [['layouts', 'apply', 'desk', '--dry-run'], 'layouts.apply', { layout: 'desk', dryRun: true }],
    [['layouts', 'auto', 'desk', 'off'], 'layouts.auto', { layout: 'desk', on: false }],
    [['layouts', 'forget', 'desk', 'Code'], 'layouts.forget', { layout: 'desk', app: 'Code' }],
    [['layouts', 'shortcut', 'set', 'desk', 'ctrl+opt+cmd+l'], 'layouts.shortcut.set', { layout: 'desk', shortcut: 'ctrl+opt+cmd+l' }],
    [['positions', 'frame', 'set', 'left', '--display', '*', '--x', '0', '--y', '0', '--w', '50', '--h', '100', '--unit', 'percent'],
      'positions.frame.set', { position: 'left', display: '*', x: 0, y: 0, w: 50, h: 100, unit: 'percent' }],
    [['snap', 'code', '--dry-run', '--app', 'Safari'], 'snap', { position: 'code', app: 'Safari', dryRun: true }],
    [['move', '--x', '10', '--y', '20', '--w', '800', '--h', '600', '--anchor', 'center'], 'move', { x: 10, y: 20, w: 800, h: 600, anchor: 'center' }],
    [['positions', 'add', '--name', 'Code', '--shortcut', 'ctrl+opt+cmd+1'], 'positions.add', { name: 'Code', shortcut: 'ctrl+opt+cmd+1' }],
    [['positions', 'capture', 'chat', '--this-resolution'], 'positions.capture', { position: 'chat', thisResolution: true }],
    [['positions', 'frame', 'set', 'code', '--display', 'studio', '--x', '0', '--y', '0', '--w', '1280', '--h', '1440', '--append'],
      'positions.frame.set', { position: 'code', display: 'studio', x: 0, y: 0, w: 1280, h: 1440, append: true }],
    [['positions', 'shortcut', 'set', 'code', 'cmd+shift+left'], 'positions.shortcut.set', { position: 'code', shortcut: 'cmd+shift+left' }],
    [['displays', 'name', '2', '--as', 'studio'], 'displays.name', { display: '2', as: 'studio' }],
    [['windows', 'list', '--app', 'Safari'], 'windows.list', { app: 'Safari' }],
    [['config', 'check'], 'config.check', {}],
    [['sync', 'folder', '~/Dropbox/Paneler'], 'sync.folder.set', { path: '~/Dropbox/Paneler' }],
    [['shortcuts', 'check'], 'shortcuts.check', {}],
    [['shortcuts', 'list'], 'shortcuts.list', {}],
    [['shortcuts', 'set', 'next-display', 'ctrl+opt+cmd+right'], 'shortcuts.set', { action: 'next-display', shortcut: 'ctrl+opt+cmd+right' }],
    [['shortcuts', 'clear', 'previous-display'], 'shortcuts.clear', { action: 'previous-display' }],
    [['move', '--display', 'next'], 'move', { display: 'next' }],
    [['move', '--display', 'previous', '--app', 'Safari', '--dry-run'], 'move', { display: 'previous', app: 'Safari', dryRun: true }],
    [['config', 'check', '--file', 'sub/paneler.json'], 'config.check', { file: join(process.cwd(), 'sub/paneler.json') }],
    [['sync', 'folder', 'Dropbox/Paneler'], 'sync.folder.set', { path: join(process.cwd(), 'Dropbox/Paneler') }],
    [['login', 'set', 'off'], 'login.set', { on: false }],
    [['updates', 'status'], 'updates.status', {}],
    [['updates', 'set', '--install', 'off'], 'updates.set', { install: false }],
    [['updates', 'set', '--checks', 'on', '--install', 'on'], 'updates.set', { checks: true, install: true }],
    [['updates', 'check'], 'updates.check', {}],
    [['updates', 'install'], 'updates.install', {}],
    [['command', 'install'], 'command.install', { path: process.env.PATH }],
    [['positions', 'capture', 'code', '--new'], 'positions.capture', { position: 'code', new: true }],
    [['zones', 'status'], 'zones.status', {}],
    [['zones', 'set', '--enabled', 'off', '--reveal', 'option'], 'zones.set', { enabled: false, reveal: 'option' }],
    [['zones', 'edge', 'set', 'bottom', 'bottom-half'], 'zones.edge.set', { edge: 'bottom', position: 'bottom-half' }],
    [['zones', 'add', 'chat'], 'zones.add', { position: 'chat' }],
    [['zones', 'remove', 'chat'], 'zones.remove', { position: 'chat' }],
    [['zones', 'hit', '--x', '5', '--y', '400', '--revealed'], 'zones.hit', { x: 5, y: 400, revealed: true }],
    [['zones', 'drop', '--x', '5', '--y', '400', '--window', '42', '--dry-run'], 'zones.drop', { x: 5, y: 400, window: 42, dryRun: true }],
    [['folders', 'status'], 'folders.status', {}],
    [['folders', 'set', '--enabled', 'on', '--finder-click', 'off'], 'folders.set', { enabled: true, finderClick: false }],
    [['folders', 'add', '~/Downloads'], 'folders.add', { path: '~/Downloads' }],
    [['folders', 'add', 'sub/folder'], 'folders.add', { path: join(process.cwd(), 'sub/folder') }],
    [['folders', 'remove', '~/Downloads'], 'folders.remove', { path: '~/Downloads' }],
    [['folders', 'forget'], 'folders.forget', {}],
    [['folders', 'jump'], 'folders.jump', {}],
    [['folders', 'jump', '/tmp', '--app', 'TextEdit', '--dry-run'], 'folders.jump', { path: '/tmp', app: 'TextEdit', dryRun: true }],
    [['folders', 'jump', '--finder-window', '42'], 'folders.jump', { finderWindow: 42 }],
    [['animation', 'status'], 'animation.status', {}],
    [['animation', 'set', '--enabled', 'on'], 'animation.set', { enabled: true }],
    [['animation', 'set', '--duration', '300', '--easing', 'snappy'], 'animation.set', { duration: 300, easing: 'snappy' }],
    [['animation', 'set', '--enabled', 'off'], 'animation.set', { enabled: false }],
    [['text-size', 'get'], 'text-size.get', {}],
    [['text-size', 'set', '--size', 'large'], 'text-size.set', { size: 'large' }],
    [['shortcuts', 'set', 'show-hints', 'ctrl+opt+space'], 'shortcuts.set', { action: 'show-hints', shortcut: 'ctrl+opt+space' }],
    [['ui', 'list', '--app', 'Mail', '--kind', 'button', '--query', 'send'], 'ui.list', { app: 'Mail', kind: 'button', query: 'send' }],
    [['ui', 'list', '--window', '42', '--all-windows'], 'ui.list', { window: 42, allWindows: true }],
    [['ui', 'press', 'Send', '--app', 'Mail', '--index', '2'], 'ui.press', { control: 'Send', app: 'Mail', index: 2 }],
    [['ui', 'press', '4521/0.3', '--click'], 'ui.press', { control: '4521/0.3', click: true }],
    [['ui', 'type', 'hello', '--into', 'Subject', '--enter', '--app', 'Mail'], 'ui.type', { text: 'hello', into: 'Subject', enter: true, app: 'Mail' }],
    [['ui', 'hints', '--app', 'Finder'], 'ui.hints', { app: 'Finder' }],
    [['tour', 'status'], 'tour.status', {}],
    [['tour', 'show'], 'tour.show', {}],
    [['tour', 'show', '--topic', 'drop-zones'], 'tour.show', { topic: 'drop-zones' }],
    [['tour', 'new'], 'tour.show', { only: 'new' }],
    [['tour', 'done'], 'tour.done', {}],
    [['tour', 'done', '--step', 'auto-update'], 'tour.done', { step: 'auto-update' }],
    [['tour', 'reset', '--topic', 'layouts'], 'tour.reset', { topic: 'layouts' }],
    [['changelog', 'list'], 'changelog.list', {}],
    [['agent-skill', 'status'], 'agent-skill.status', {}],
    [['agent-skill', 'install'], 'agent-skill.install', {}],
    [['agent-skill', 'install', '--agents', 'claude-code,codex'], 'agent-skill.install', { agents: 'claude-code,codex' }],
    [['agent-skill', 'remove', '--agents', 'cursor'], 'agent-skill.remove', { agents: 'cursor' }],
    [['changelog', 'list', '--since', '0.1.20', '--limit', '2'], 'changelog.list', { since: '0.1.20', limit: 2 }],
  ]
  for (const [args, command, input] of cases) {
    test(`sends ${args.join(' ')} to the app as ${command}`, async () => {
      const r = await run(args)
      expect(r.code, `${args.join(' ')}: ${r.stderr}${r.stdout}`).toBe(0)
      expect(last).toEqual({ command, input })
    })
  }

  for (const args of [['animation', 'set', '--duration', '20'], ['animation', 'set', '--duration', '150.5'], ['animation', 'set', '--easing', 'bounce'],
                      ['changelog', 'list', '--since', 'soon'], ['changelog', 'list', '--limit', '0']]) {
    test(`refuses ${args.join(' ')} before asking the app`, async () => {
      last = undefined
      const r = await run(args)
      expect(r.code).not.toBe(0)
      expect(last).toBeUndefined()
    })
  }

  test('import btt sends the file it read, and refuses a missing one', async () => {
    const preset = join(dir, 'mine.bttpreset')
    writeFileSync(preset, '{"BTTPresetContent":[]}')
    let r = await run(['import', 'btt', preset, '--dry-run'])
    expect(r.code, r.stderr).toBe(0)
    expect(last).toEqual({ command: 'import.btt', input: { json: '{"BTTPresetContent":[]}', dryRun: true } })
    r = await run(['import', 'btt', join(dir, 'nope.json')])
    expect(r.code).not.toBe(0)
    expect(r.stdout + r.stderr).toContain('BAD_INPUT')
  })

  test('import btt without a file asks BetterTouchTool, and explains when it can\'t', async () => {
    const { bttTriggers } = await import('../src/bin')
    const fake = (ok: boolean) => ((cmd: string, args: string[]) => {
      expect(cmd).toBe('osascript')
      expect(args.join(' ')).toContain('get_triggers')
      return ok ? { status: 0, stdout: '[]', stderr: '' } : { status: 1, stdout: '', stderr: 'Application isn’t running.' }
    }) as any
    expect(bttTriggers(undefined, fake(true))).toBe('[]')
    expect(() => bttTriggers(undefined, fake(false))).toThrow(/BetterTouchTool/)
  })

  test('import btt reads a preset file, and refuses a zipped one with a hint', async () => {
    const { bttTriggers } = await import('../src/bin')
    const preset = join(dir, 'p.bttpreset')
    writeFileSync(preset, '{"BTTPresetContent":[]}')
    expect(bttTriggers(preset)).toBe('{"BTTPresetContent":[]}')
    const zipped = join(dir, 'p.zip')
    writeFileSync(zipped, Buffer.from([0x50, 0x4b, 0x03, 0x04, 0, 0]))
    expect(() => bttTriggers(zipped)).toThrow(/zip archive/)
    expect(() => bttTriggers(join(dir, 'missing.json'))).toThrow(/Couldn't read/)
  })

  test('import btt gives up instead of hanging on a permission prompt nobody answers', async () => {
    const { bttTriggers, BTT_TIMEOUT_MS } = await import('../src/bin')
    let options: any
    const waiting = ((_cmd: string, _args: string[], o: any) => {
      options = o
      const error = Object.assign(new Error('spawnSync osascript ETIMEDOUT'), { code: 'ETIMEDOUT' })
      return { status: null, signal: 'SIGKILL', stdout: '', stderr: '', error }
    }) as any
    expect(() => bttTriggers(undefined, waiting)).toThrow(/didn't answer within 60 seconds/)
    expect(options.timeout).toBe(BTT_TIMEOUT_MS)
    expect(options.killSignal).toBe('SIGKILL')
  })

  test('an error from the app keeps its code and hint, and exits non-zero', async () => {
    const r = await run(['positions', 'show', 'nope'])
    expect(r.code).not.toBe(0)
    expect(r.stdout + r.stderr).toContain('UNKNOWN_POSITION')
    expect(r.stdout + r.stderr).toContain('paneler positions list')
  })

  test('says so when the app is not running', async () => {
    const r = await run(['status'], { PANELER_SOCKET: join(dir, 'missing.sock') })
    expect(r.code).not.toBe(0)
    expect(r.stdout + r.stderr).toContain('APP_NOT_RUNNING')
  })

  test('lists every command for agents, with no update command', () => {
    const r = spawnSync('bun', [bin, '--llms'], { encoding: 'utf8' })
    for (const c of ['status', 'doctor', 'snap', 'move', 'preview', 'positions capture', 'positions frame set', 'positions frame remove', 'positions shortcut set',
      'positions shortcut clear', 'login set', 'command install', 'displays name', 'displays forget', 'windows focused', 'shortcuts check', 'shortcuts list', 'shortcuts set', 'shortcuts clear', 'config show', 'sync folder', 'sync reset', 'import btt', 'positions presets add', 'positions presets list', 'layouts save', 'layouts apply', 'layouts auto', 'layouts shortcut set', 'updates status', 'updates set', 'updates check', 'updates install', 'zones status', 'zones set', 'zones edge set', 'zones add', 'zones remove', 'zones hit', 'zones drop', 'folders status', 'folders set', 'folders add', 'folders remove', 'folders forget', 'folders jump', 'animation status', 'animation set', 'text-size get', 'text-size set', 'changelog list', 'agent-skill status', 'agent-skill install', 'agent-skill remove']) {
      expect(r.stdout).toContain(`paneler ${c}`)
    }
    expect(spawnSync('bun', [bin, '--help'], { encoding: 'utf8' }).stdout).not.toContain('--update')
  })
})
