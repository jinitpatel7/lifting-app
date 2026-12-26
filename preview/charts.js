import { escapeHTML as html } from './exercises.js';
import { dayDistance } from './schedule.js';

const round = value => Math.round(value * 100) / 100;
export const compact = value => value >= 10_000 ? new Intl.NumberFormat('en-US', { notation: 'compact', maximumFractionDigits: 1 }).format(value) :
  new Intl.NumberFormat('en-US', { maximumFractionDigits: value < 10 ? 1 : 0 }).format(value);

function niceTop(value) {
  if (!(value > 0)) return 1;
  const unit = 10 ** Math.floor(Math.log10(value));
  // Tops that halve cleanly, so the middle gridline is a round number too.
  return (unit === 1 ? [2, 4, 6, 8, 10] : [1, 1.2, 1.6, 2, 2.4, 3, 4, 5, 6, 8, 10]).map(step => step * unit).find(top => top >= value - 1e-9);
}

// Shared frame. The readout shows the default text until a mark is hovered, tapped or reached with arrow keys.
function plot({ title, readout, note = '', label, body, axis = '', className = '', table = '', level = 3 }) {
  return `<section class="plot ${className}"><div class="plot-head"><h${level}>${html(title)}</h${level}><p class="plot-readout" role="status" data-default="${html(readout)}">${html(readout)}</p></div>
    <div class="plot-area" tabindex="0" role="group" aria-label="${html(label)}. Use the arrow keys to read values.">${body}</div>${axis}
    ${note ? `<p class="builder-hint">${note}</p>` : ''}${table}</section>`;
}
const valuesTable = items => `<details class="plot-table"><summary>Values</summary><ul>${items.map(item => `<li>${html(item)}</li>`).join('')}</ul></details>`;
const grid = (top, low = 0) => `<span class="plot-grid" aria-hidden="true">${[1, 0.5, 0].map(share =>
  `<i style="bottom:${share * 100}%"><b>${low && top - low < 10 ? (low + (top - low) * share).toFixed(1) : compact(low + (top - low) * share)}</b></i>`).join('')}</span>`;

export function columnChart({ title, items, readout, note, target, highlight = -1, className = '', level }) {
  const top = niceTop(Math.max(target?.value ?? 0, ...items.map(item => item.value)));
  const every = Math.ceil(items.length / 7);
  const body = `${grid(top)}<div class="columns" style="--n:${items.length}">${items.map((item, index) =>
    `<span class="hit" data-tip="${html(item.tip)}"><i class="${index === highlight ? 'now' : ''}" style="height:${round(100 * item.value / top)}%;--i:${index}"></i></span>`).join('')}</div>
    ${target ? `<span class="plot-target" style="bottom:${round(100 * target.value / top)}%"><b>${html(target.label)}</b></span>` : ''}`;
  const axis = `<div class="columns plot-axis" style="--n:${items.length}" aria-hidden="true">${items.map((item, index) =>
    `<span>${(items.length - 1 - index) % every === 0 ? html(item.label) : ''}</span>`).join('')}</div>`;
  return plot({ title, readout, note, label: `${title}, ${items.length} columns`, body, axis, className, level, table: valuesTable(items.map(item => item.tip)) });
}

export function lineChart({ title, points, readout, note, target, className = '', level, secondary = [] }) {
  const values = [...points, ...secondary].map(point => point.value).concat(target ? [target.value] : []);
  const low = Math.min(...values), high = Math.max(...values);
  const pad = (high - low) * 0.12 || Math.max(1, high * 0.02);
  const bottom = Math.max(0, low - pad), top = high + pad;
  const ordered = [...points, ...secondary].sort((a, b) => a.date.localeCompare(b.date));
  const span = dayDistance(ordered[0].date, ordered.at(-1).date);
  const x = point => span ? round(100 * dayDistance(ordered[0].date, point.date) / span) : 50;
  const y = value => round(100 * (value - bottom) / (top - bottom));
  const path = points.map((point, index) => `${index ? 'L' : 'M'}${x(point)} ${100 - y(point.value)}`).join('');
  const last = points.at(-1);
  const body = `${grid(top, bottom)}<div class="line-stage"><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
      ${points.length > 1 ? `<path class="line-area" d="${path}L${x(last)} 100L${x(points[0])} 100Z"/><path class="line-mark" d="${path}"/>` : ''}</svg>
    ${secondary.map(point => `<i class="dot raw" style="left:${x(point)}%;bottom:${y(point.value)}%"></i>`).join('')}
    ${points.map(point => `<span class="hit" data-tip="${html(point.tip)}" style="left:${x(point)}%"><i class="dot" style="bottom:${y(point.value)}%"></i></span>`).join('')}
    <i class="dot end" style="left:${x(last)}%;bottom:${y(last.value)}%"></i></div>
    ${target ? `<span class="plot-target" style="bottom:${y(target.value)}%"><b>${html(target.label)}</b></span>` : ''}`;
  const axis = `<div class="line-axis plot-axis" aria-hidden="true"><span>${html(ordered[0].label)}</span>${span ? `<span>${html(ordered.at(-1).label)}</span>` : ''}</div>`;
  return plot({ title, readout, note, label: `${title}, ${points.length} points`, body, axis, className: 'line-plot ' + className, level, table: valuesTable(points.map(point => point.tip)) });
}

export function rowChart({ title, rows, legend, note, level = 3 }) {
  const top = Math.max(1, ...rows.map(row => row.value + (row.extra ?? 0)));
  return `<section class="plot row-plot"><div class="plot-head"><h${level}>${html(title)}</h${level}>${legend ? `<p class="plot-legend"><span><i></i>${html(legend[0])}</span><span><i class="soft"></i>${html(legend[1])}</span></p>` : ''}</div>
    <ul>${rows.map((row, index) => `<li><span>${html(row.label)}</span><span class="row-track" aria-hidden="true">${row.value ? `<i style="width:${round(100 * row.value / top)}%;--i:${index}"></i>` : ''}${row.extra ?
      `<i class="soft" style="width:${round(100 * row.extra / top)}%;--i:${index}"></i>` : ''}</span><strong>${html(row.text)}</strong></li>`).join('')}</ul>${note ? `<p class="builder-hint">${note}</p>` : ''}</section>`;
}

// Share of work per body area. The reference shape is drawn underneath so change is visible at a glance.
export function radar({ title, axes, legend, note, level = 3 }) {
  const top = Math.max(1, ...axes.flatMap(axis => [axis.value, axis.previous ?? 0]));
  const at = (index, share) => { const angle = 2 * Math.PI * index / axes.length - Math.PI / 2; return [round(150 + 88 * share * Math.cos(angle)), round(116 + 88 * share * Math.sin(angle))]; };
  const shape = share => axes.map((axis, index) => at(index, share(axis)).join(',')).join(' ');
  const summary = axes.map(axis => `${axis.label} ${compact(axis.value)}`).join(', ');
  return `<section class="plot radar-plot"><div class="plot-head"><h${level}>${html(title)}</h${level}><p class="plot-legend"><span><i></i>${html(legend[0])}</span>${axes.some(axis => axis.previous) ? `<span><i class="outline"></i>${html(legend[1])}</span>` : ''}</p></div>
    <svg viewBox="0 0 300 236" role="img" aria-label="${html(title + ': ' + summary)}">${[1, 0.67, 0.33].map(share => `<polygon class="web" points="${shape(() => share)}"/>`).join('')}
      ${axes.map((_, index) => `<path class="web" d="M150 116L${at(index, 1).join(' ')}"/>`).join('')}
      ${axes.some(axis => axis.previous) ? `<polygon class="before" points="${shape(axis => (axis.previous ?? 0) / top)}"/>` : ''}<polygon class="now" points="${shape(axis => axis.value / top)}"/>
      ${axes.map((axis, index) => { const [x, y] = at(index, 1.16); return `<text x="${x}" y="${y + 1}" text-anchor="${Math.abs(x - 150) < 6 ? 'middle' : x > 150 ? 'start' : 'end'}">${html(axis.label)}<tspan> ${compact(axis.value)}</tspan></text>`; }).join('')}</svg>
    ${note ? `<p class="builder-hint">${note}</p>` : ''}</section>`;
}

// Every load and rep pairing ever logged. Bigger dots happened more often.
export function bubbleChart({ title, points, readout, note, level, xLabel }) {
  const loads = points.map(point => point.x), reps = points.map(point => point.y);
  const low = Math.min(...loads), high = Math.max(...loads), pad = (high - low) * 0.06 || Math.max(1, high * 0.05);
  const top = Math.max(4, Math.ceil((Math.max(...reps) + 1) / 2) * 2), most = Math.max(...points.map(point => point.count));
  const x = value => round(100 * (value - low + pad) / (high - low + 2 * pad));
  const body = `${grid(top)}<div class="line-stage scatter">${points.map((point, index) =>
    `<span class="hit" data-tip="${html(point.tip)}" style="left:${x(point.x)}%;bottom:${round(100 * point.y / top)}%;--size:${round(7 + 15 * Math.sqrt(point.count / most))}px;--i:${index}"><i class="${point.best ? 'best' : ''}"></i></span>`).join('')}</div>`;
  const axis = `<div class="line-axis plot-axis scatter-axis" aria-hidden="true"><span>${html(xLabel(low))}</span>${high > low ? `<span>${html(xLabel(high))}</span>` : ''}</div>`;
  return plot({ title, readout, note, level, label: `${title}, ${points.length} load and rep pairs`, body, axis, table: valuesTable(points.map(point => point.tip)) });
}

export function spark(values, label) {
  if (values.length < 2) return '';
  const low = Math.min(...values), spread = Math.max(...values) - low || 1;
  const at = (value, index) => `${round(3 + 74 * index / (values.length - 1))} ${round(21 - 17 * (value - low) / spread)}`;
  return `<svg class="spark" viewBox="0 0 80 24" role="img" aria-label="${html(label)}"><path d="M${values.map(at).join('L')}"/><circle cx="77" cy="${at(values.at(-1), values.length - 1).split(' ')[1]}" r="2.6"/></svg>`;
}

export function heatmap(days, { title, readout, formatDay, formatMonth }) {
  const weeks = days.length / 7;
  const months = Array.from({ length: weeks }, (_, index) => {
    const month = days[index * 7].date.slice(5, 7);
    return index && month !== days[index * 7 - 7].date.slice(5, 7) ? `<span style="grid-column:${index + 1}">${formatMonth(days[index * 7].date)}</span>` : '';
  }).join('');
  const body = `<div class="heat-scroll"><div class="heat-months" style="--n:${weeks}" aria-hidden="true">${months}</div><div class="heat" style="--n:${weeks}">${days.map((day, index) =>
    day.future ? '<span></span>' : `<span class="hit level-${day.level}" style="--i:${Math.floor(index / 7)}" data-tip="${html(formatDay(day.date) + ': ' + (day.trained ? day.sets + ' working sets' : 'no training'))}"></span>`).join('')}</div></div>`;
  return plot({ title, readout, label: title, body, className: 'heat-plot', level: 2,
    axis: '<p class="heat-key" aria-hidden="true">Fewer sets <i class="level-0"></i><i class="level-1"></i><i class="level-2"></i><i class="level-3"></i><i class="level-4"></i> More sets</p>' });
}

export function gauge(value, label) {
  const ticks = Array.from({ length: 41 }, (_, index) => {
    const angle = Math.PI * (1 - index / 40), inner = index % 10 ? 45 : 41;
    const point = radius => `${round(60 + radius * Math.cos(angle))} ${round(58 - radius * Math.sin(angle))}`;
    return `<path d="M${point(54)}L${point(inner)}" class="${value != null && index / 40 <= value / 100 ? 'on' : ''}" style="--i:${index}"/>`;
  }).join('');
  return `<svg class="gauge" viewBox="0 0 120 64" role="img" aria-label="${html(label)}">${ticks}<text x="60" y="57" text-anchor="middle"${value == null ? '' : ` data-count="${value}"`}>${value ?? '––'}</text></svg>`;
}

export const goalPips = (done, total) => `<span class="pips" role="img" aria-label="${done} of ${total} workouts this week">${Array.from({ length: Math.max(done, total) }, (_, index) =>
  `<i class="${index < done ? 'on' : ''}" style="--i:${index}"></i>`).join('')}</span>`;

// Plates for one side, heaviest first, mirrored to the other sleeve.
export function barbell(plates, bar, unit) {
  const heaviest = Math.max(...plates, unit === 'lb' ? 45 : 25);
  let inset = 0;
  const drawn = plates.slice(0, 9).map((weight, index) => {
    const height = round(26 + 48 * Math.sqrt(weight / heaviest)), width = weight >= heaviest * 0.35 ? 12 : 8;
    const left = 108 - inset - width, right = 212 + inset;
    inset += width + 2;
    return [left, right].map(x => `<g class="plate" style="--i:${index}"><rect x="${x}" y="${round(42 - height / 2)}" width="${width}" height="${height}" rx="2"/>
      <text transform="translate(${x + width / 2 + 2.6} 42) rotate(-90)" text-anchor="middle">${weight}</text></g>`).join('');
  }).join('');
  const label = plates.length ? `${bar} ${unit} bar with ${plates.join(', ')} ${unit} on each side` : `Empty ${bar} ${unit} bar`;
  return `<svg class="barbell" viewBox="0 0 320 84" role="img" aria-label="${html(label)}"><path class="shaft" d="M4 42H316"/><path class="collar" d="M111 33V51M209 33V51"/>${drawn}</svg>`;
}

export function wirePlots(root) {
  const show = (area, hit) => {
    area.querySelector('.hit.active')?.classList.remove('active');
    hit?.classList.add('active');
    const readout = area.closest('.plot').querySelector('.plot-readout');
    readout.textContent = hit ? hit.dataset.tip : readout.dataset.default;
  };
  const point = event => {
    const area = event.target.closest?.('.plot-area');
    if (!area) return;
    if (area.querySelector('.heat')) { const cell = event.target.closest('.hit'); if (cell) show(area, cell); return; }
    let nearest = null, distance = Infinity;
    const scattered = area.querySelector('.scatter');
    for (const hit of area.querySelectorAll('.hit')) {
      const box = hit.getBoundingClientRect(), across = Math.abs(box.left + box.width / 2 - event.clientX);
      const gap = scattered ? Math.hypot(across, box.top + box.height / 2 - event.clientY) : across;
      if (gap < distance) { distance = gap; nearest = hit; }
    }
    show(area, nearest);
  };
  root.addEventListener('pointermove', point);
  root.addEventListener('pointerdown', point);
  root.addEventListener('pointerout', event => {
    const area = event.target.closest?.('.plot-area');
    if (area && event.pointerType === 'mouse' && !area.contains(event.relatedTarget)) show(area, null);
  });
  root.addEventListener('focusout', event => { if (event.target.matches?.('.plot-area')) show(event.target, null); });
  root.addEventListener('keydown', event => {
    if (!event.target.matches?.('.plot-area')) return;
    const heat = Boolean(event.target.querySelector('.heat'));
    const step = { ArrowLeft: heat ? -7 : -1, ArrowRight: heat ? 7 : 1, ArrowUp: heat ? -1 : 0, ArrowDown: heat ? 1 : 0 }[event.key];
    if (!step) return;
    event.preventDefault();
    const hits = [...event.target.querySelectorAll('.hit')];
    const current = hits.findIndex(hit => hit.classList.contains('active'));
    const next = hits[current < 0 ? hits.length - 1 : Math.max(0, Math.min(hits.length - 1, current + step))];
    show(event.target, next);
    if (heat) next?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  });
}

export function countUp(root) {
  for (const node of root.querySelectorAll('[data-count]')) {
    const target = Number(node.dataset.count), text = node.textContent, start = performance.now();
    const format = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 });
    const step = now => {
      if (!node.isConnected) return;
      const share = Math.min(1, (now - start) / 700);
      node.textContent = share === 1 ? text : format.format(target * (1 - (1 - share) ** 3));
      if (share < 1) requestAnimationFrame(step);
    };
    requestAnimationFrame(step);
  }
}
