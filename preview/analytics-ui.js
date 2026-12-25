import { analyticsDefaults, estimateHelp, estimateSource, exerciseAnalytics, metrics, normalizedAnalytics } from './analytics.js';
import { bubbleChart, columnChart, lineChart } from './charts.js';
import { equipmentName } from './history.js';
import { escapeHTML as html } from './exercises.js';
import { recordList } from './insights-ui.js';
import { dayDistance, offsetDay } from './schedule.js';
import { recordTimeline, setPairs } from './stats.js';
import { kilogramsPerPound, shownMass } from './storage.js';

const mass = (value, unit) => unit === 'lb' ? value / kilogramsPerPound : value;
const whole = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 });
const button = (label, action, value = '', pressed) => `<button type="button" class="secondary" data-action="analytics-${action}" data-value="${html(value)}"
  ${pressed == null ? '' : `aria-pressed="${pressed}"`}>${label}</button>`;
const isMass = metric => ['load', 'estimate', 'volume'].includes(metric);

function display(metric, value, unit) {
  if (metric === 'load' || metric === 'estimate') return shownMass(value, unit) + ' ' + unit;
  if (metric === 'volume') return whole.format(mass(value, unit)) + ' ' + unit;
  return whole.format(value) + ({ duration: ' s', distance: ' m', reps: ' reps' }[metric] ?? '');
}

function settingsCard(settings, open) {
  const checks = (items, name, selected) => Object.entries(items).map(([key, label]) =>
    `<label class="builder-check"><input type="checkbox" name="${name}" value="${key}" ${selected.includes(key) ? 'checked' : ''}>${label}</label>`).join('');
  const check = settings.plateauEnabled ? 'checked' : '';
  return `<details class="surface settings-card analytics-options" ${open ? 'open' : ''}><summary>Chart settings</summary>
    <div id="analytics-options" class="stack">
      <fieldset><legend>Charts to show</legend>${checks(metrics, 'metric', settings.visible)}</fieldset>
      <fieldset><legend>Plateau flags</legend>
        <label class="builder-check"><input type="checkbox" name="plateauEnabled" ${check}>Show possible plateau flags</label>
        <div class="builder-fields">
          <label>Plateau metric<select name="plateauMetric" aria-label="Plateau metric">${Object.entries(metrics).map(([key, label]) =>
            `<option value="${key}" ${key === settings.plateauMetric ? 'selected' : ''}>${label}</option>`).join('')}</select></label>
          <label>Comparable sessions<input type="number" aria-label="Comparable sessions" name="plateauSessions" min="3" max="12" value="${settings.plateauSessions}"></label>
          <label>Minimum improvement (%)<input type="number" aria-label="Minimum improvement (%)" name="plateauPercent" min="0.1" max="25" step="0.1" value="${settings.plateauPercent}"></label>
          <label>Training break (days)<input type="number" aria-label="Training break (days)" name="breakDays" min="7" max="90" value="${settings.breakDays}"></label>
        </div>
        <p class="builder-hint">Flags a lift that improves less than this across the window. Deloads and breaks start a new window.</p>
      </fieldset>
      <details><summary>How estimated 1RM works</summary><p>${estimateHelp}</p><a href="${estimateSource}" target="_blank" rel="noreferrer">Validation study</a></details>
      ${button('Save chart settings', 'save')}<p id="analytics-error" role="alert" class="entry-error"></p>
    </div></details>`;
}

export const liftRanges = [[90, '3 months'], [180, '6 months'], [365, '1 year'], [0, 'All']];
const chartNote = { estimate: 'From sets of 1–10 reps.' };

// One entry per exercise, most logged first. Setups of the same exercise stay separate inside it.
function liftIndex(profiles) {
  const lifts = new Map();
  for (const series of profiles) {
    const { id, name } = series.row.exercise, lift = lifts.get(id) ?? { id, name, series: [], count: 0 };
    lift.series.push(series);
    lift.count += series.points.length;
    lifts.set(id, lift);
  }
  for (const lift of lifts.values()) lift.series.sort((a, b) => b.points.length - a.points.length);
  return [...lifts.values()].sort((a, b) => b.count - a.count || a.name.localeCompare(b.name));
}

function trendChart(metric, points, unit, short, label, options = {}) {
  const known = points.filter(point => point.values[metric] != null);
  if (!known.length) return '';
  const value = point => isMass(metric) ? mass(point.values[metric], unit) : point.values[metric];
  const items = known.map(point => ({ date: point.date, label: short(point.date), value: value(point),
    tip: `${short(point.date)}: ${display(metric, point.values[metric], unit)}${point.events.length ? ` (${point.events.join(', ')})` : ''}` }));
  const best = Math.max(...known.map(point => point.values[metric]));
  const base = { title: label, level: 2, readout: `Best: ${display(metric, best, unit)}`, ...options };
  return ['volume', 'reps'].includes(metric) ? columnChart({ ...base, items, highlight: items.length - 1 }) : lineChart({ ...base, points: items });
}

export function renderAnalytics(data, unit, view, today, short, picture = () => '', extra = () => '') {
  const settings = normalizedAnalytics(data.analyticsSettings);
  const purpose = view.purpose ?? 'working';
  const lifts = liftIndex(exerciseAnalytics(data, {}, purpose, settings));
  const options = `${settingsCard(settings, view.settingsOpen)}`;
  const kinds = `<div class="segmented" role="group" aria-label="Set type">${[['working', 'Working sets'], ['warm-up', 'Warm-ups']].map(([value, label]) =>
    `<button type="button" data-action="analytics-purpose" data-value="${value}" aria-pressed="${purpose === value}">${label}</button>`).join('')}</div>`;
  if (!lifts.length) return `<section class="surface settings-card"><h2>No ${purpose === 'warm-up' ? 'warm-ups' : 'lifts'} logged yet</h2>${purpose === 'warm-up' ? '' : '<p class="builder-hint">Finish a workout and each lift gets its own page here.</p>'}${purpose === 'warm-up' ? kinds : ''}</section>`;
  const lift = lifts.find(item => item.id === view.exercise) ?? lifts[0];
  const series = lift.series.find(item => item.key === view.setup) ?? lift.series[0];
  const { row, plateau, records } = series;
  const range = view.range ?? 180, from = range ? offsetDay(today, -range) : '';
  const points = series.points.filter(point => point.date >= from);
  const shown = settings.visible.filter(metric => points.some(point => point.values[metric] != null));
  const lead = ['estimate', 'load', 'duration', 'distance', 'reps'].find(metric => shown.includes(metric));
  const latest = series.points.at(-1), leadPoints = points.filter(point => point.values[lead] != null);
  const change = leadPoints.length > 1 ? leadPoints.at(-1).values[lead] - leadPoints[0].values[lead] : null;
  const percent = change == null || !leadPoints[0].values[lead] ? null : Math.round(1000 * change / leadPoints[0].values[lead]) / 10;
  const loadLabel = row.measurement === 'assistance' ? 'Assistance' : row.measurement === 'added' ? 'Added load' : row.basis === 'perDumbbell' ? 'Load per dumbbell' : 'Top load';
  const names = { ...metrics, load: loadLabel, volume: 'Volume per workout', reps: 'Reps per workout' };
  const pairs = purpose === 'working' ? setPairs(data, series.key, from) : [];
  const best = pairs.reduce((top, pair) => !top || pair.load > top.load + 1e-6 || (Math.abs(pair.load - top.load) < 1e-6 && pair.reps > top.reps) ? pair : top, null);
  const bests = [...new Map([...pairs].sort((a, b) => a.load - b.load).map(pair => [pair.reps, pair])).values()].sort((a, b) => a.reps - b.reps);
  const goal = data.goals?.find(item => item.kind === 'strength' && item.exerciseID === lift.id);
  const milestones = purpose === 'working' ? recordTimeline(data, { exercise: lift.id }).filter(record => record.equipment === equipmentName(row)) : [];
  const gap = dayDistance(latest.date, today);
  const tile = (label, value, note) => `<div class="reading"><span>${label}</span><strong>${value}</strong><small>${note}</small></div>`;
  const change90 = change == null ? 'First result in this range' : `${change < 0 ? 'Down' : 'Up'} ${display(lead, Math.abs(change), unit)}${percent == null ? '' : ` (${Math.abs(percent)}%)`}`;
  return `<section class="surface lift-picker"><label>Exercise<select data-lift-choice aria-label="Exercise">${lifts.map(item => `<option value="${html(item.id)}" ${item === lift ? 'selected' : ''}>${html(item.name)}</option>`).join('')}</select></label>
      ${lift.series.length > 1 ? `<label>Setup<select data-lift-setup aria-label="Setup">${lift.series.map(item => `<option value="${html(item.key)}" ${item === series ? 'selected' : ''}>${html(equipmentName(item.row))}</option>`).join('')}</select></label>` : ''}
      <div class="segmented range-picker" role="group" aria-label="Time range">${liftRanges.map(([value, label]) => `<button type="button" data-action="analytics-range" data-value="${value}" aria-pressed="${range === value}">${label}</button>`).join('')}</div>
      <div class="lift-tabs" role="group" aria-label="Most trained lifts">${lifts.slice(0, 6).map(item => `<button type="button" data-action="analytics-lift" data-value="${html(item.id)}" aria-pressed="${item === lift}">${html(item.name)}</button>`).join('')}</div></section>
    <section class="surface lift-hero"><div class="lift-title">${picture(lift.id)}<div><h2>${html(lift.name)}</h2><p class="builder-hint">${html(equipmentName(row))}</p>
      ${plateau?.state === 'flag' ? `<p class="analytics-notice">Possible plateau over ${plateau.count} workouts</p>` : plateau?.state === 'deload' ? '<p class="analytics-notice">Deload week</p>' : ''}
      <button type="button" class="secondary" data-action="progression-open" data-value="">Progression rules</button></div></div>
      ${lead ? trendChart(lead, points, unit, short, names[lead], { className: 'tall', readout: `${display(lead, leadPoints.at(-1).values[lead], unit)}, ${change90.toLowerCase()}`, note: chartNote[lead],
        ...(goal && lead === 'estimate' ? { target: { value: mass(goal.target, unit), label: 'Goal' } } : {}) }) : `<p class="builder-hint">${points.length ? 'Turn on a chart in Chart settings.' : 'Nothing logged in this range. Pick a longer one.'}</p>`}</section>
    <div class="readings surface">${lead ? tile(names[lead], display(lead, leadPoints.at(-1).values[lead], unit), change90) : ''}
      ${records.heaviest ? tile('Heaviest set', `${display('load', records.heaviest.load, unit)}`, `${records.heaviest.reps} reps on ${short(records.heaviest.date)}`) : ''}
      ${tile('Workouts', points.length, `${series.points.length} all time`)}${tile('Last trained', gap <= 0 ? 'Today' : gap === 1 ? '1 day' : gap + ' days', short(latest.date))}</div>
    <div class="insight-grid lift-grid">${shown.filter(metric => metric !== lead).map(metric => `<div class="surface">${trendChart(metric, points, unit, short, names[metric])}</div>`).join('')}
      ${bests.length > 1 ? `<div class="surface">${columnChart({ title: 'Best load at each rep count', level: 2, readout: `Heaviest: ${display('load', best.load, unit)} × ${best.reps}`, items: bests.map(pair => ({ label: String(pair.reps), value: mass(pair.load, unit), tip: `${pair.reps} reps: ${display('load', pair.load, unit)}` })) })}</div>` : ''}
      ${pairs.length > 1 ? `<div class="surface">${bubbleChart({ title: 'Every set', level: 2, readout: `${pairs.reduce((sum, pair) => sum + pair.count, 0)} sets`, xLabel: value => shownMass(value, unit) + ' ' + unit, note: 'Load across, reps up. Bigger dots are pairs you hit more often.',
        points: pairs.map(pair => ({ x: pair.load, y: pair.reps, count: pair.count, best: pair === best, tip: `${display('load', pair.load, unit)} × ${pair.reps}: ${pair.count} ${pair.count === 1 ? 'set' : 'sets'}, last ${short(pair.last)}` })) })}</div>` : ''}
      ${milestones.length ? `<section class="surface"><h2>Records</h2>${recordList(milestones, unit, short, 5, true)}</section>` : ''}${extra(lift.name)}</div>
    <div class="lift-options">${kinds}</div>${options}`;
}

export function readAnalyticsSettings(section, saved) {
  const value = key => section.querySelector(`[name="${key}"]`);
  return { ...analyticsDefaults, visible: [...section.querySelectorAll('[name="metric"]:checked')].map(item => item.value), dashboard: normalizedAnalytics(saved).dashboard, plateauEnabled: value('plateauEnabled').checked,
    plateauMetric: value('plateauMetric').value, plateauSessions: Number(value('plateauSessions').value),
    plateauPercent: Number(value('plateauPercent').value), breakDays: Number(value('breakDays').value) };
}
