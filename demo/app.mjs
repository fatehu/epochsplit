import { example, step } from '../_build/js/release/build/bridge/bridge.js'

const $ = id => document.getElementById(id)
const base = JSON.parse(example())
const count = base.shards.reduce((n, s) => n + s.rows, 0)
const samples = JSON.parse(step(JSON.stringify({
  ...base, confirm: [], world: 1, settings: { ...base.settings, global_batch: count }
}))).draws
const short = { pear: 'P', cherry: 'C', kiwi: 'K', lime: 'L' }
const pad = value => String(value).padStart(2, '0')
function node(tag, text) {
  const e = document.createElement(tag)
  if (text !== undefined) e.textContent = text
  return e
}
let current, historyId = 0
function dispatch(world, checkpoint, confirm = []) {
  return JSON.parse(step(JSON.stringify({ ...base, confirm, checkpoint, world })))
}
function record(text) {
  const row = node('li')
  row.append(node('span', pad(++historyId)), node('div', text))
  $('history').prepend(row)
}
function commit(result) {
  if (result.error) {
    $('error').hidden = false
    $('error').textContent = '进度未变更 · ' + result.error
    return false
  }
  current = result
  $('error').hidden = true
  $('checkpoint').value = current.checkpoint
  render()
  return true
}
function confirmRanks(ranks) {
  const world = Number($('world').value)
  const outcome = dispatch(world, current.checkpoint, ranks)
  if (outcome.error) {
    commit(outcome)
    return
  }
  const next = dispatch(world, outcome.checkpoint)
  if (commit(next)) {
    record('节点 ' + ranks.join('、') + ' 已确认 ' + (+outcome.after - +outcome.before) +
      ' 条，共完成 ' + outcome.after + ' / ' + outcome.total + '。')
  }
}
function render() {
  const saved = JSON.parse(current.checkpoint)
  const assigned = new Map(current.draws.map(d => [Number(d.index), d.rank]))
  $('revision').textContent = base.settings.revision + ' · Epoch ' + base.settings.epoch
  $('count').textContent = current.after + ' / ' + current.total
  $('completion').style.width = (100 * Number(current.after) / Number(current.total)) + '%'
  $('left').textContent = '剩余 ' + (+current.total - +current.after) + ' 条'
  $('grid').replaceChildren()
  const width = base.settings.global_batch
  for (let offset = 0; offset < count; offset += width) {
    const group = node('div')
    group.className = 'batch'
    for (let i = offset; i < Math.min(offset + width, count); i++) {
      const done = saved.done.some(run => i >= +run.start && i < +run.end)
      const active = assigned.has(i)
      const s = samples[i].sample
      const state = done ? '已确认' : active ? '节点 ' + assigned.get(i) : '未分配'
      const name = '位置 ' + i + ' · ' + s.shard + ' 第 ' + s.row + ' 行 · ' + state
      const cell = node('div')
      cell.className = 'cell' + (done ? ' done' : active ? ' active' : '')
      cell.title = name
      cell.setAttribute('aria-label', name)
      cell.append(node('b', pad(i)), node('span', short[s.shard] + '/' + s.row))
      group.append(cell)
    }
    $('grid').append(group)
  }
  const complete = !current.batch
  $('tasks').replaceChildren()
  $('world').disabled = $('all').disabled = $('confirm').disabled = complete
  if (complete) {
    $('batch').textContent = '本轮完成'
    $('explain').textContent = '36 条样本均已确认。可以重新开始，或恢复之前保存的检查点。'
    $('info').textContent = '全部进度已合并为一个区间 [0, 36)。'
    return
  }
  const { window: win, number, count: pending } = current.batch
  $('batch').textContent = '第 ' + (+number + 1) + ' 批 · ' + pending + ' 条待确认'
  $('explain').textContent = '本批位置 ' + win.start + ' 至 ' + (+win.end - 1) + '。勾选成功节点再确认，其他位置会重新分配。'
  $('info').textContent = '当前检查点包含 ' + saved.done.length + ' 个已确认区间。可随时调整节点数，继续未完成的部分。'
  for (const t of current.tasks) {
    const task = node('label')
    task.className = 'task'
    const input = node('input')
    input.type = 'checkbox'
    input.disabled = t.count === 0
    input.value = t.rank
    input.checked = t.count !== 0
    input.onchange = () => { $('confirm').disabled = !selected().length }
    const spans = t.runs.map(r => +r.end === +r.start + 1 ? pad(r.start) : pad(r.start) + ' – ' + pad(+r.end - 1))
    task.append(input, node('strong', '节点 ' + t.rank), node('code', spans.length ? spans.join(' / ') : '空闲'), node('small', t.count + ' 条'))
    $('tasks').append(task)
  }
}
function selected() {
  return Array.from($('tasks').querySelectorAll('input:checked'), input => Number(input.value))
}
function reset() {
  $('world').value = '3'
  $('history').replaceChildren()
  historyId = 0
  commit(dispatch(3, undefined))
  record('开始分配 36 条样本，每批 12 条，共 3 个节点。')
}
function resize() {
  const n = Number($('world').value)
  const result = dispatch(n, current.checkpoint)
  if (commit(result)) record('从检查点恢复，改用 ' + n + ' 个节点。本批重新分配 ' + current.batch.count + ' 条。')
}
function scenario() {
  reset()
  confirmRanks([0, 2])
  $('world').value = '2'
  resize()
}
$('world').onchange = resize
$('scenario').onclick = scenario
$('reset').onclick = reset
$('confirm').onclick = () => confirmRanks(selected())
$('all').onclick = () => confirmRanks(current.tasks.filter(t => t.count > 0).map(t => t.rank))
$('load').onclick = () => {
  const next = dispatch(Number($('world').value), $('checkpoint').value)
  if (commit(next)) record('已恢复文本中的进度。已确认 ' + current.after + ' 条。')
}
$('save').onclick = () => {
  const a = document.createElement('a')
  a.href = URL.createObjectURL(new Blob([current.checkpoint], { type: 'application/json' }))
  a.download = 'epochsplit-' + current.after + '-of-' + current.total + '.json'
  a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 1000)
}
scenario()
