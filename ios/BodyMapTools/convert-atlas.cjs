// Converts the MIT licensed figures of react-native-body-highlighter (https://github.com/HichamELBSI/react-native-body-highlighter)
// to BodyMapAtlas.json: absolute M/L/C/Q/Z paths, 800 units tall, centred on x = 0.
// Usage: node convert-atlas.cjs <checkout> <out.json>
const fs = require('fs')
const [, , root, out] = process.argv
const groups = {
  chest: 'chest', obliques: 'core', abs: 'core', biceps: 'biceps', triceps: 'triceps', trapezius: 'traps', deltoids: 'shoulders',
  adductors: 'adductors', quadriceps: 'quads', tibialis: 'shins', calves: 'calves', forearm: 'forearms', 'lower-back': 'lowerBack',
  gluteal: 'glutes', hamstring: 'hamstrings',
}

function arc(x1, y1, rx, ry, angle, large, sweep, x2, y2) {
  if (!rx || !ry) return [['L', x2, y2]]
  const f = (angle * Math.PI) / 180, c = Math.cos(f), s = Math.sin(f)
  const dx = (x1 - x2) / 2, dy = (y1 - y2) / 2, x = c * dx + s * dy, y = -s * dx + c * dy
  rx = Math.abs(rx); ry = Math.abs(ry)
  const grow = Math.sqrt(Math.max(1, (x * x) / (rx * rx) + (y * y) / (ry * ry)))
  rx *= grow; ry *= grow
  const n = rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x, d = rx * rx * y * y + ry * ry * x * x
  const k = (large === sweep ? -1 : 1) * Math.sqrt(Math.max(0, n / d)), cx = (k * rx * y) / ry, cy = (-k * ry * x) / rx
  const mx = c * cx - s * cy + (x1 + x2) / 2, my = s * cx + c * cy + (y1 + y2) / 2
  const a = Math.atan2((y - cy) / ry, (x - cx) / rx)
  let sweepBy = Math.atan2((-y - cy) / ry, (-x - cx) / rx) - a
  if (sweep && sweepBy < 0) sweepBy += 2 * Math.PI
  if (!sweep && sweepBy > 0) sweepBy -= 2 * Math.PI
  const parts = Math.ceil(Math.abs(sweepBy) / (Math.PI / 2) - 1e-6), step = sweepBy / parts, h = (4 / 3) * Math.tan(step / 4)
  const at = (u, v) => [mx + rx * u * c - ry * v * s, my + rx * u * s + ry * v * c]
  return Array.from({ length: parts }, (_, i) => {
    const p = a + i * step, q = p + step
    return ['C', ...at(Math.cos(p) - h * Math.sin(p), Math.sin(p) + h * Math.cos(p)), ...at(Math.cos(q) + h * Math.sin(q), Math.sin(q) - h * Math.cos(q)), ...at(Math.cos(q), Math.sin(q))]
  })
}

const sizes = { M: 2, L: 2, H: 1, V: 1, C: 6, S: 4, Q: 4, T: 2, A: 7, Z: 0 }
function absolute(d) {
  const out = []
  let i = 0, x = 0, y = 0, sx = 0, sy = 0, cx = 0, cy = 0, command = '', previous = ''
  const skip = () => { while (i < d.length && /[\s,]/.test(d[i])) i++ }
  const number = () => { skip(); const m = /^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?/i.exec(d.slice(i)); if (!m) throw Error('number at ' + d.slice(i, i + 20)); i += m[0].length; return +m[0] }
  const flag = () => { skip(); return +d[i++] } // arc flags may be written without separators
  for (skip(); i < d.length; skip()) {
    if (/[a-z]/i.test(d[i])) command = d[i++]
    const type = command.toUpperCase(), relative = command !== type
    const v = Array.from({ length: sizes[type] }, (_, k) => (type === 'A' && (k === 3 || k === 4) ? flag() : number()))
    const px = (k) => v[k] + (relative ? x : 0), py = (k) => v[k] + (relative ? y : 0)
    let nx = x, ny = y
    if (type === 'M') { [nx, ny] = [px(0), py(1)]; out.push(['M', nx, ny]); [sx, sy] = [nx, ny]; command = relative ? 'l' : 'L' }
    if (type === 'L') { [nx, ny] = [px(0), py(1)]; out.push(['L', nx, ny]) }
    if (type === 'H') { nx = px(0); out.push(['L', nx, ny]) }
    if (type === 'V') { ny = py(0); out.push(['L', nx, ny]) }
    if (type === 'C') { [nx, ny] = [px(4), py(5)]; [cx, cy] = [px(2), py(3)]; out.push(['C', px(0), py(1), cx, cy, nx, ny]) }
    if (type === 'S') { const a = 'CS'.includes(previous) ? [2 * x - cx, 2 * y - cy] : [x, y]; [nx, ny] = [px(2), py(3)]; [cx, cy] = [px(0), py(1)]; out.push(['C', ...a, cx, cy, nx, ny]) }
    if (type === 'Q') { [nx, ny] = [px(2), py(3)]; [cx, cy] = [px(0), py(1)]; out.push(['Q', cx, cy, nx, ny]) }
    if (type === 'T') { [cx, cy] = 'QT'.includes(previous) ? [2 * x - cx, 2 * y - cy] : [x, y]; [nx, ny] = [px(0), py(1)]; out.push(['Q', cx, cy, nx, ny]) }
    if (type === 'A') { [nx, ny] = [px(5), py(6)]; out.push(...arc(x, y, v[0], v[1], v[2], v[3], v[4], nx, ny)) }
    if (type === 'Z') { [nx, ny] = [sx, sy]; out.push(['Z']) }
    ;[x, y] = [nx, ny]; previous = type
  }
  return out
}

const points = (segments) => segments.flatMap((s) => { const p = []; for (let k = 1; k < s.length; k += 2) p.push([s[k], s[k + 1]]); return p })
const bounds = (all) => { const p = points(all), xs = p.map((q) => q[0]), ys = p.map((q) => q[1]); return [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)] }

const result = {}
for (const [name, file, wrapper, side] of [['maleFront', 'bodyFront', 'Male', 0], ['maleBack', 'bodyBack', 'Male', 1], ['femaleFront', 'bodyFemaleFront', 'Female', 0], ['femaleBack', 'bodyFemaleBack', 'Female', 1]]) {
  const shapes = []
  let slug
  for (const line of fs.readFileSync(`${root}/assets/${file}.ts`, 'utf8').split('\n')) {
    const m = line.match(/slug: "([^"]+)"/)
    if (m) slug = m[1]
    for (const d of line.matchAll(/"([Mm][^"]+)"/g)) shapes.push([slug, absolute(d[1])])
  }
  const source = fs.readFileSync(`${root}/components/Svg${wrapper}Wrapper.tsx`, 'utf8').split('side === "back" &&')[side]
  const outline = [...source.matchAll(/\bd="([Mm][^"]+)"/g)].flatMap((m) => absolute(m[1]))
  const body = bounds(shapes.filter(([s]) => s !== 'hair' && s !== 'head').flatMap(([, d]) => d))
  const [, top] = bounds(shapes.flatMap(([, d]) => d)), bottom = Math.max(body[3], bounds(outline)[3])
  const k = 800 / (bottom - top), middle = (body[0] + body[2]) / 2
  const text = (d) => d.map(([c, ...v]) => c + v.map((n, i) => +((i % 2 ? n - top : n - middle) * k).toFixed(1)).join(' ')).join('')
  const pick = (want) => shapes.filter(([s]) => s === want).map(([, d]) => text(d)).join('')
  result[name] = {
    outline: text(outline), head: pick('head'), hair: pick('hair'),
    parts: shapes.filter(([s]) => s !== 'hair' && s !== 'head').map(([s, d]) => {
      const b = bounds(d)
      // The source calls the whole region "upper back"; the tall shape is the latissimus.
      return { group: s === 'upper-back' ? ((b[3] - b[1]) * k > 60 ? 'lats' : 'traps') : groups[s], d: text(d) }
    }),
  }
  console.log(name, result[name].parts.length, 'k', k.toFixed(3), 'width', ((body[2] - body[0]) * k).toFixed(0), shapes.filter(([s]) => s === 'upper-back').map(([, d]) => ((bounds(d)[3] - bounds(d)[1]) * k).toFixed(0)).join(' '), 'outline', bounds(outline).map(Math.round).join(' '))
}
fs.writeFileSync(out, JSON.stringify(result))
