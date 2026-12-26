import { bodyweightTrend } from './bodyweight.js';
import { dayDistance } from './schedule.js';
import { lineChart } from './charts.js';
import { kilogramsPerPound, localDayKey } from './storage.js';
import { escapeHTML as html } from './exercises.js';

const units = (kg, unit) => unit === 'lb' ? kg / kilogramsPerPound : kg;
const amount = (kg, unit, digits = 2) => new Intl.NumberFormat('en-US', { minimumFractionDigits: 1, maximumFractionDigits: digits }).format(units(kg, unit)) + ' ' + unit;
const edit = (label, date) => `<button type="button" class="secondary" data-action="weight" data-value="${date}">${label}</button>`;

export function bodyweightOn(entry, date, unit, today = localDayKey()) {
  const title = entry ? 'Bodyweight · ' + amount(entry.kilograms, unit) : 'No bodyweight reading';
  return `<p>${title}</p>${date <= today ? edit(entry ? 'Edit bodyweight' : 'Log bodyweight', date) : ''}`;
}

function chart(points, unit, format) {
  const smoothed = points.filter(point => point.smoothed != null), latest = points.at(-1);
  const mark = (point, value) => ({ date: point.day, value: units(value, unit), label: format(point.day),
    tip: `${format(point.day)}: ${amount(point.kilograms, unit)}${point.smoothed == null ? '' : `, average ${amount(point.smoothed, unit)}`}` });
  return lineChart({ title: 'Bodyweight', level: 2, className: 'tall', readout: `Latest: ${amount(latest.kilograms, unit)}`,
    points: smoothed.length ? smoothed.map(point => mark(point, point.smoothed)) : points.map(point => mark(point, point.kilograms)),
    secondary: smoothed.length ? points.map(point => mark(point, point.kilograms)) : [],
    note: smoothed.length ? 'Line: trailing 7-day average. Dots: single readings. The average needs two readings within seven days.' : 'The 7-day average appears after two readings within seven days.' });
}

export function renderBodyweight(user, unit, format, today = localDayKey()) {
  const points = bodyweightTrend(Object.values(user.entries), today);
  const latest = points.at(-1);
  const recent = latest ? points.filter(entry => dayDistance(entry.day, latest.day) < 90) : [];
  const rate = user.targetKgPerWeek;
  return `<section class="surface settings-card bodyweight-history" aria-label="Bodyweight history">
    ${latest ? chart(recent, unit, format) : '<h2>Bodyweight</h2><p class="builder-hint">No readings yet. Log one and the trend starts here.</p>'}
    <button type="button" class="secondary" data-action="weight-target">Edit target rate</button>
    ${rate != null ? `<p>Target rate · ${rate > 0 ? '+' : ''}${amount(rate, unit, 3)} per week</p>` : ''}
    <div class="bodyweight-edit-date"><label>Reading date<input type="date" aria-label="Reading date" id="history-weight-date" value="${today}" max="${today}"></label>
      <button type="button" class="secondary" data-action="weight-history">Log or edit reading</button></div>
    ${points.length ? `<details><summary>Raw readings</summary><ul class="active-exercises">${points.slice().reverse().map(point => `<li>
      <div><time datetime="${point.day}">${html(format(point.day))}</time><p>${amount(point.kilograms, unit)}</p>
      ${point.smoothed == null ? '' : `<p class="builder-hint">Smoothed · ${amount(point.smoothed, unit)}</p>`}</div>${edit('Edit reading', point.day)}</li>`).join('')}</ul></details>` : ''}
    </section>`;
}

export function renderWeightTarget(value, unit) {
  const text = value == null ? '' : String(Number(units(value, unit).toFixed(6)));
  return `<form id="weight-target-form" data-original="${text}"><label for="weight-target-input">Target ${unit} per week</label>
    <input id="weight-target-input" type="number" step="any" inputmode="text" value="${text}">
    <p class="builder-hint">Use a negative number for loss, a positive number for gain, or zero for maintenance. Leave it blank to remove the target.</p>
    <div id="weight-target-error" role="alert"></div><button class="primary" type="submit">Save target</button></form>`;
}
