import { execFile } from 'node:child_process'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { promisify } from 'node:util'

const exec = promisify(execFile)
const orca = '/Applications/Orca.app/Contents/Resources/bin/orca'
const cli = join(homedir(), '.local/bin/overthink')

// Keep all model reads, access checks and writes in the installed Swift CLI.
function call(name, args) {
  return new Promise((resolve, reject) => {
    const child = execFile(cli, ['mcp'], {timeout: 10000, maxBuffer: 16 << 20}, (error, stdout) => {
      if (error) return reject(error)
      try {
        const {result} = JSON.parse(stdout)
        const text = result.content[0].text
        if (result.isError) throw new Error(text)
        resolve(JSON.parse(text))
      } catch (e) { reject(e) }
    })
    child.stdin.on('error', reject)
    child.stdin.end(JSON.stringify({jsonrpc:'2.0', id:1, method:'tools/call', params:{name, arguments:args}}) + '\n')
  })
}

async function active() {
  const {stdout} = await exec(orca, ['worktree','show','--environment','local','--worktree','active','--json'])
  const tree = JSON.parse(stdout).result.worktree
  if (tree.hostId !== 'local' || !tree.path) throw new Error('Select a local worktree')
  return {worktree:tree.path, workspace:tree.identity.key}
}

async function sessions() {
  const {worktree} = await active()
  const items = await call('list_sessions', {worktree})
  return Promise.all(items.filter(s => !s.archived).map(async s => {
    const args = {sessionId:s.id}
    const diagrams = await call('list_diagrams', args)
    const {reviews, messages} = await call('get_feedback', args)
    const pending = reviews.filter(r => r.proposal && !messages.some(m => m.review === r.id && m.decision)).length
    return {id:s.id, name:s.name, diagrams, pending}
  }))
}

async function show(id, suffix='') {
  await exec('/usr/bin/open', ['-b','local.overthink.editor', `overthink://session/${id}${suffix}`])
}

export default function activate(api) {
  const refresh = async () => {
    const items = await sessions()
    const count = items.reduce((n, item) => n + item.pending, 0)
    await api.host.call('statusBar.update', {id:'reviews', text:count ? `OverThink · ${count}` : 'OverThink'})
    return items
  }
  const create = async () => show((await call('create_session', await active())).id)
  const panel = async () => { await exec(orca, ['plugin','open','local.overthink','--panel','sessions','--json']) }
  api.commands.register('create', create)
  api.commands.register('switch', panel)
  for (const command of ['open','review']) {
    api.commands.register(command, async () => {
      const rows = (await sessions()).filter(s => command === 'open' || s.pending)
      if (rows.length !== 1) return panel()
      await show(rows[0].id, command === 'review' ? '?review' : '')
    })
  }
  api.events.on('workspace.removed', async e => {
    if (e.kind === 'worktree') await call('reconcile_worktree', {worktree:e.path})
  })
  api.events.on('workspace.changed', () => api.panels.post('refresh', {}))
  api.panels.handle('list', refresh)
  api.panels.handle('action', async ({action, id, diagram}) => {
    if (action === 'create') await create()
    else {
      const row = (await sessions()).find(s => s.id === id)
      if (!row) throw new Error('Workspace changed')
      if (action === 'archive') await call('archive_session', {sessionId:id})
      else if (diagram && row.diagrams.some(d => d.id === diagram)) await show(id, `?diagram=${diagram}`)
      else await show(id, action === 'review' ? '?review' : '')
    }
    return refresh()
  })
}
