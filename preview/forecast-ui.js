import { escapeHTML as html } from './exercises.js';
import { scoreForecasts } from './forecast.js';
import { rowChart } from './charts.js';
import { shownMass } from './storage.js';
import { variantKey } from './workout-log.js';

const isMass = key => ['weight', 'added', 'assistance'].includes(key);
const shown = (metric, value, unit) => isMass(metric) ? shownMass(value, unit) : Math.round(value);
const suffix = (metric, unit) => isMass(metric) ? ' ' + unit : { reps: ' reps', duration: ' s', distance: ' m' }[metric];

// The result this lift usually lands on, for example "218–226 lb × 5–6 reps".
export function usualResult(session, row, unit) {
  const forecast = session.performanceForecasts?.findLast(item => item.rowID === row.id && item.variant === variantKey(row));
  if (forecast?.status !== 'ready') return '';
  return Object.entries(forecast.ranges).map(([metric, range]) => {
    const low = shown(metric, range.low, unit), high = shown(metric, range.high, unit);
    return (low === high ? low : low + '–' + high) + suffix(metric, unit);
  }).join(' × ');
}

export function renderForecastEvaluation(data, name) {
  const scores = scoreForecasts(data).filter(score => score.name === name);
  if (!scores.length) return '';
  return `<div class="surface">${rowChart({ title: 'Forecast hit rate', level: 2, rows: scores.flatMap(score => Object.entries(score.metrics).map(([metric, result]) => ({
    label: { weight: 'Load', added: 'Added load', assistance: 'Assistance', reps: 'Reps', duration: 'Time', distance: 'Distance' }[metric],
    value: result.inside / score.count, text: `${result.inside} of ${score.count}` }))), note: 'Workouts where your first set landed inside the predicted range.' })}</div>`;
}
