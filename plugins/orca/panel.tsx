import { atom, Button, Heading, plugin, read, Row, set, Stack, Text, type PanelContext } from 'orca'

type Session = {id:string, name:string, pending:number, diagrams:{id:string, name:string}[]}
const rows = atom<Session[]>([])
const error = atom('')
async function load(action?:string, id?:string, diagram?:string) {
  try {
    const items = action ? await plugin.request('action', {action, id:id ?? '', diagram:diagram ?? ''}) : await plugin.request('list')
    set(rows, items as Session[])
    set(error, '')
  } catch {
    set(rows, [])
    set(error, 'Проверьте локальный worktree и установку OverThink.')
  }
}
export function setup(ctx:PanelContext) {
  ctx.subscriptions.push(plugin.on('refresh', () => void load()))
  void load()
}
export default function Panel() {
  return <Stack gap="md">
    <Row><Button onPress={() => load('create')}>Новая сессия</Button><Button variant="ghost" onPress={() => load()}>Обновить</Button></Row>
    {read(error) ? <Text>{read(error)}</Text> : null}
    {read(rows).map(s => <Stack key={s.id} gap="xs">
      <Heading>{s.name}</Heading>
      <Row><Button onPress={() => load('open',s.id)}>Открыть</Button>
        <Button variant="ghost" onPress={() => load('review',s.id)}>Обсуждения · {s.pending}</Button></Row>
      {s.diagrams.map(d => <Button key={d.id} variant="ghost" onPress={() => load('open',s.id,d.id)}>{d.name}</Button>)}
      <Button variant="ghost" onPress={() => load('archive',s.id)}>В архив</Button>
    </Stack>)}
  </Stack>
}
