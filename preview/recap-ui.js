import { escapeHTML as html } from './exercises.js';
import { programContext } from './analytics.js';
import { gauge, rowChart } from './charts.js';
import { dayOf } from './history.js';
import { liftList } from './routine-ui.js';
import { offsetDay } from './schedule.js';
import { shownMass } from './storage.js';
import { energyActivities, energyReference, energySource, workoutEnergy } from './workout-energy.js';

const format = (value, maximumFractionDigits = 2) => new Intl.NumberFormat(undefined, { maximumFractionDigits }).format(value);
const displayMass = (kg, unit) => format(Math.abs(kg) >= 1000 ? Math.round(shownMass(kg, unit)) : shownMass(kg, unit));
const units = { reps: 'reps', duration: 's', distance: 'm' };
const isMass = metric => ['weight', 'added', 'assistance'].includes(metric);
const quantity = (metric, value, unit) => `${isMass(metric) ? displayMass(value, unit) : format(value)} ${units[metric] ?? unit}`;
const sourceLinks = `<a href="${energySource}" target="_blank" rel="noreferrer">Adult Compendium activity table</a> · <a href="${energyReference}" target="_blank" rel="noreferrer">MET definition</a>`;

export function renderScore(assessment, open = false) {
  if (assessment.status === 'unavailable') return `<p class="builder-hint workout-score">${html(assessment.reason)}</p>`;
  return `<details class="workout-score" ${open ? 'open' : ''}><summary>${html(assessment.summary)}</summary><dl class="score-parts">${assessment.components.filter(component => component.points != null).map(component =>
    `<div title="${html(component.detail)}"><dt>${html(component.name)}</dt><dd class="goal-track" aria-hidden="true"><i style="width:${100 * component.value}%"></i></dd><dd>${format(component.points, 0)}/${format(component.weight * 100, 0)}</dd></div>`).join('')}</dl></details>`;
}

export function renderWeeklyRecap(report, database, unit, today, names, dateLabel) {
  const { jobs, training, records, changes, weight, energy, next, first, last } = report;
  const statuses = [[jobs.pending, 'upcoming'], [jobs.missed, 'missed'], [jobs.skipped, 'skipped']].filter(([count]) => count).map(([count, label]) => `${count} ${label}`);
  const volume = training.totals.volume;
  const nextDeload = next && programContext(database, { localDate: next.entry.date, scheduleID: next.entry.id }).kind === 'deload';
  const moved = changes.map(change => ({ change, text: Object.keys(change.current.values).filter(metric => change.current.values[metric] !== change.previous.values[metric])
    .map(metric => `${quantity(metric, change.previous.values[metric], unit)} → ${quantity(metric, change.current.values[metric], unit)}`).join(', ') })).filter(item => item.text);
  const muscles = [...training.muscles].filter(([, count]) => count.working.direct).sort(([, a], [, b]) => b.working.direct - a.working.direct);
  const tile = (label, value, note) => `<div class="reading"><span>${label}</span><strong>${value}</strong><small>${note}</small></div>`;
  return `<section class="surface settings-card weekly-recap" aria-labelledby="weekly-recap-title"><div class="section-top"><h2 id="weekly-recap-title">Week of ${html(dateLabel(first))} – ${html(dateLabel(last))}</h2>
    <div class="builder-actions"><button class="secondary" type="button" data-action="recap-week" data-value="-7" aria-label="Previous recap week">Previous</button>
      <button class="secondary" type="button" data-action="recap-week" data-value="7" aria-label="Next recap week" ${offsetDay(first, 7) > today ? 'disabled' : ''}>Next</button></div></div>
    <div class="readings session-tiles">${tile('Scheduled', `${jobs.scheduled}<em>/${jobs.planned}</em>`, statuses.join(', ') || (jobs.planned ? 'All done' : 'Nothing scheduled'))}
      ${tile('Extra workouts', jobs.unscheduled, jobs.deload ? 'Deload week' : '')}
      ${tile('Volume', volume == null ? '––' : displayMass(volume, unit), unit)}
      ${tile('Bodyweight', weight.latest ? displayMass(weight.latest.smoothed, unit) : '––', weight.latest && weight.initial ? `${weight.latest.smoothed >= weight.initial.smoothed ? '+' : '−'}${displayMass(Math.abs(weight.latest.smoothed - weight.initial.smoothed), unit)} ${unit} this week` : unit)}</div>
    ${energy.count ? `<p class="builder-hint">About ${format(energy.total, 0)} kcal across ${energy.count} ${energy.count === 1 ? 'workout' : 'workouts'}</p>` : ''}
    ${records.length || moved.length ? `<details class="recap-disclosure"><summary>${[records.length && `${records.length} ${records.length === 1 ? 'record' : 'records'}`, moved.length && `${moved.length} ${moved.length === 1 ? 'lift' : 'lifts'} changed`].filter(Boolean).join(', ')}</summary><ul class="recap-list">
      ${records.map(record => `<li><span>${html(record.name)}</span><strong>${record.effort ? `${displayMass(record.effort.load, unit)} ${unit} × ${record.effort.reps}` : quantity(record.metric, record.value, unit)}</strong><em>Record</em></li>`).join('')}
      ${moved.map(({ change, text }) => `<li><span>${html(change.name)}</span><strong>${text}</strong></li>`).join('')}</ul></details>` : ''}
    ${muscles.length ? `<details class="recap-disclosure"><summary>Muscle coverage</summary>${rowChart({ title: 'Direct sets this week', rows: muscles.map(([id, count]) => ({ label: names[id] ?? id, value: count.working.direct, text: String(count.working.direct) })) })}</details>` : ''}
    ${next ? `<details class="recap-disclosure"><summary>Next: ${html(next.plan.name)}, ${html(dateLabel(next.entry.date))}${nextDeload ? ' (deload)' : ''}</summary>${liftList(next.plan)}</details>` : ''}</section>`;
}

export function renderSessionEnergy(session, entries = {}) {
  const kilograms = entries[dayOf(session)]?.kilograms;
  const estimate = session.completedAt && session.results.length ? workoutEnergy(session.energyInput, kilograms) : null;
  return `<div class="session-energy">${estimate ? `<strong>About ${format(estimate.kilocalories, 0)} kcal</strong>` : ''}
    ${session.completedAt && session.results.length ? `<button type="button" class="secondary" data-action="energy-edit" data-value="${html(session.id)}">${estimate ? 'Edit calories' : 'Estimate calories'}</button>` : ''}</div>`;
}

export function renderEnergyEditor(session, entries, dateLabel) {
  const input = session.energyInput;
  const day = dayOf(session);
  const weight = entries[day]?.kilograms;
  const estimate = workoutEnergy(input, weight);
  return `<form id="energy-form" class="stack"><p class="dialog-description">${html(dateLabel(day))} · ${weight ? `${displayMass(weight, 'kg')} kg recorded bodyweight` : 'No bodyweight reading on this date'}</p>
    <label>Activity category<select name="activity" aria-label="Activity category"><option value="">Choose a matching activity</option>
      ${Object.entries(energyActivities).map(([key, activity]) => `<option value="${key}" ${input?.activity === key ? 'selected' : ''}>${html(activity.title)} · ${activity.met} MET</option>`).join('')}</select></label>
    <label>Activity minutes<input name="minutes" aria-label="Activity minutes" inputmode="decimal" value="${input?.minutes ?? ''}"></label>
    <p class="builder-hint">Enter minutes for the selected activity. Leave out unrelated activity and extended idle time.</p>
    <p><strong>${estimate ? `Estimated gross calories · ${format(estimate.kilocalories, 0)} kcal` : 'Calories unavailable'}</strong></p>
    <details><summary>Estimation method and assumptions</summary><div class="stack recap-content"><p>Estimated kcal = MET × bodyweight in kg × activity hours. This uses the standard approximation of 1 kcal per kg per hour for 1 MET.</p>
      <p>Gross calories include energy at rest during the entered time. Adult Compendium values are population estimates. Actual energy use varies.</p><p>${sourceLinks}</p></div></details>
    <p id="energy-error" class="entry-error" role="alert"></p><div class="builder-actions"><button class="primary" type="submit">Save calorie inputs</button>
    ${input ? '<button class="secondary" type="button" data-action="energy-clear">Clear inputs</button>' : ''}</div></form>`;
}
