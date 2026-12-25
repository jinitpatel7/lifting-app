import { escapeHTML as html } from './exercises.js';
import { gauge, goalPips } from './charts.js';
import { liftChart, recordList, weeklyVolume } from './insights-ui.js';
import { shownMass } from './storage.js';
import { readinessFields } from './schedule-ui.js';
import { liftList } from './routine-ui.js';

const action = (label, key, value = '', style = 'secondary') => `<button type="button" class="${style}" data-action="${key}" data-value="${html(value)}">${label}</button>`;

function workoutPanel({ entry, version, active, more }) {
  if (active) return `<section class="surface session-panel is-live"><p class="panel-state"><i class="live-dot"></i>In progress</p><h2>${html(active.name)}</h2>
    <p class="builder-hint">${active.done} of ${active.total} sets done</p><span class="goal-track" aria-hidden="true"><i style="width:${active.total ? 100 * active.done / active.total : 0}%"></i></span>
    ${action('Resume workout', 'active', '', 'primary')}</section>`;
  if (!version) return `<section class="surface session-panel"><p class="panel-state">Nothing scheduled today</p><h2>Train anyway?</h2>
    <p class="builder-hint">Pick a routine, or start empty and add lifts as you go.</p>
    <div class="builder-actions">${action('Choose a routine', 'choose-routine', '', 'primary')}${action('Start empty workout', 'log-start-empty')}</div></section>`;
  const finished = entry.status === 'completed';
  return `<section class="surface session-panel" data-schedule-date="${entry.date}"><p class="panel-state">${finished ? 'Finished today' : entry.status === 'skipped' ? 'Skipped today' : 'Today’s workout'}</p><h2>${html(version.name)}</h2>
    ${liftList(version)}
    ${['planned', 'rescheduled'].includes(entry.status) ? action('Start workout', 'log-start-scheduled', entry.key, 'primary') : action('Start empty workout', 'log-start-empty')}
    ${more ? `<p class="builder-hint">${more} more scheduled today. See Routines, Schedule.</p>` : ''}</section>`;
}

export function renderToday(context) {
  const { title, map, workout, summary, score, unit, today, settings, short, weight, readiness } = context;
  const { facts, streak, records, lifts } = summary;
  const lift = lifts[0];
  const kg = value => shownMass(value, unit);
  const previous = summary.weights.filter(point => point.date < today).at(-1);
  return `<div class="page-heading today-heading"><h1>${title}</h1></div>
    <div class="cockpit">${map}${workoutPanel(workout)}</div>
    <div class="instruments">
      <div class="surface wide">${facts.length ? weeklyVolume(facts, 8, today, settings, unit, short, { level: 2 }) : '<h2>Weekly volume</h2><p class="builder-hint">Your first finished workout starts this chart.</p>'}</div>
      <section class="surface instrument"><h2>Streak</h2><p class="hero-number"><b data-count="${streak.current}">${streak.current}</b> ${streak.current === 1 ? 'week' : 'weeks'}</p>${goalPips(streak.thisWeek, streak.goal)}
        <p class="builder-hint">${streak.thisWeek} of ${streak.goal} workouts this week</p></section>
      <section class="surface instrument"><h2>Last workout score</h2>${gauge(score.status === 'available' ? score.score : null, score.summary ?? 'No score yet')}<p class="builder-hint">${html(score.status === 'available' ? score.label : score.reason)}</p></section>
      <div class="surface wide">${lift ? liftChart({ ...lift, points: lift.points.slice(-16) }, unit, short, { level: 2, note: 'Estimated 1RM for your most-trained lift.' }) : '<h2>Strength trend</h2><p class="builder-hint">Log a free-weight lift for 1–10 reps to begin a trend.</p>'}</div>
      <section class="surface wide"><div class="section-top"><h2>Latest records</h2>${records.length ? action('See all', 'history', 'milestones') : ''}</div>${records.length ? recordList(records, unit, short, 3) : '<p class="builder-hint">Beat a previous best and it shows up here.</p>'}</section>
      <section class="surface instrument wide check-in"><div><h2>Bodyweight</h2><p class="hero-number"><b>${weight ? kg(weight) : '––'}</b> ${unit}</p><p class="builder-hint">${weight ? 'Logged today' : previous ? `Average on ${short(previous.date)}: ${kg(previous.value)} ${unit}` : 'No readings yet'}</p>${action(weight ? 'Edit' : 'Log weight', 'weight', today)}</div>
        <div><h2>Readiness</h2>${readiness ? `<dl class="levels">${Object.entries(readinessFields).map(([key, name]) => `<div><dt>${name}</dt><dd aria-label="${readiness[key]} of 5">${[1, 2, 3, 4, 5].map(level => `<i class="${level <= readiness[key] ? 'on' : ''}"></i>`).join('')}</dd></div>`).join('')}</dl>` :
          '<p class="builder-hint">Rate soreness, sleep, energy and motivation in a few seconds.</p>'}${action(readiness ? 'Edit check-in' : 'Check in', 'schedule-readiness', today)}</div></section>
    </div>`;
}
