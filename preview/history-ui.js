import { escapeHTML as html } from './exercises.js';
import { comparisonScopes, compareSessions, dayOf, equipmentKey, equipmentName, historyFilter, historyRows,
  priorComparable, sessionMetrics, sessionStatus } from './history.js';
import { completedCounts } from './analytics.js';
import { bodyweightOn } from './bodyweight-ui.js';
import { photoDates } from './device-photos.js';
import { renderPhotoArea } from './progress-photos-ui.js';
import { offsetDay, weekdayOf } from './schedule.js';
import { renderPlan, setBrief } from './routine-ui.js';
import { hasReps, measurements } from './routines.js';
import { localDayKey, shownMass } from './storage.js';
import { sessionPlan } from './workout-log.js';
import { resultBrief, resultSummary } from './workout-ui.js';
import { gauge } from './charts.js';
import { liftChanges } from './stats.js';
import { renderScore } from './recap-ui.js';
import { workoutScore } from './workout-score.js';
import { clockText, workoutTimes } from './workout-tools.js';
import { renderSessionEnergy } from './recap-ui.js';

const button = (name, action, value = '', extra = '') => `<button type="button" class="secondary" data-action="${action}" data-value="${html(value)}" ${extra}>${html(name)}</button>`;
const option = (value, label, current) => `<option value="${html(value)}"${value === current ? ' selected' : ''}>${html(label)}</option>`;
const options = (items, selected) => [...items].map(([value, label]) => option(value, label, selected)).join('');
const select = (label, attrs, body) => `<label>${html(label)}<select aria-label="${html(label)}" ${attrs}>${body}</select></label>`;
const field = (label, attrs, value, type = 'text') =>
  `<label>${html(label)}<input type="${type}" aria-label="${html(label)}" ${attrs} value="${html(value)}"></label>`;
const text = (label, attrs, value) => `<label>${html(label)}<textarea rows="2" aria-label="${html(label)}" ${attrs}>${html(value)}</textarea></label>`;
const errors = '<p id="history-error" class="entry-error" role="alert"></p>';
const volume = (kg, unit) => new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 }).format(shownMass(kg, unit)) + ' ' + unit;

export function renderHistoryFilters(sessions, filter) {
  const rows = sessions.flatMap(session => sessionPlan(session).exercises);
  const routines = new Map(sessions.filter(session => session.snapshot.revision > 0).map(session => [session.snapshot.routineID, session.snapshot.name]));
  const exercises = new Map(rows.map(row => [row.exercise.id, row.exercise.name]));
  const gear = new Map(rows.map(row => [equipmentKey(row), equipmentName(row)]));
  return `<details class="surface settings-card history-filters" ${Object.values(filter).some(Boolean) ? 'open' : ''}><summary>Filters</summary><div class="builder-fields">
    ${select('Routine', 'data-history-filter="routine"', option('', 'All routines', filter.routine) + options(routines, filter.routine))}
    ${select('Exercise', 'data-history-filter="exercise"', option('', 'All exercises', filter.exercise) + options(exercises, filter.exercise))}
    ${select('Equipment', 'data-history-filter="equipment"', option('', 'All equipment', filter.equipment) + options(gear, filter.equipment))}
    ${field('From date', 'data-history-filter="from"', filter.from, 'date')}${field('Through date', 'data-history-filter="to"', filter.to, 'date')}
    </div>${button('Clear filters', 'history-clear')}</details>`;
}

export function calendarMonth(day, shift = 0) {
  const base = new Date(day.slice(0, 7) + '-01T00:00:00Z');
  base.setUTCMonth(base.getUTCMonth() + shift);
  return base.toISOString().slice(0, 10);
}

const dayLevel = sets => sets < 8 ? 1 : sets < 14 ? 2 : sets < 20 ? 3 : 4;
export function renderHistoryCalendar(sessions, month, day, format, photos, readings, missed = []) {
  const first = calendarMonth(month);
  const last = offsetDay(calendarMonth(first, 1), -1);
  const items = [];
  const workouts = new Map();
  const linked = new Set(photoDates(photos)), skipped = new Set(missed.map(entry => entry.date));
  for (const session of sessions) workouts.set(dayOf(session), [...(workouts.get(dayOf(session)) ?? []), session]);
  for (let offset = 0; offset < (weekdayOf(first) + 6) % 7; offset++) items.push('<span aria-hidden="true"></span>');
  for (let date = first; date <= last; date = offsetDay(date, 1)) {
    const logged = workouts.get(date) ?? [];
    const count = logged.filter(item => sessionStatus(item) === 'Completed').length;
    const rest = logged.length - count;
    const visible = String(Number(date.slice(8)));
    const label = visible + ' · ' + format(date, { weekday: 'long', month: 'long', day: 'numeric' }) +
      (logged.length ? ', ' + [count ? count + ' completed' : '', rest ? rest + ' incomplete' : ''].filter(Boolean).join(', ') : skipped.has(date) ? ', missed workout' : ', no workouts') +
      (linked.has(date) ? ', progress photos' : '') + (readings[date] ? ', bodyweight reading' : '');
    const level = logged.length ? dayLevel(logged.reduce((sum, item) => sum + item.results.length, 0)) : 0;
    items.push(`<button type="button" class="history-day${level ? ' trained level-' + level : skipped.has(date) ? ' missed' : ''}" data-action="history-day" data-value="${date}" aria-label="${html(label)}" aria-pressed="${date === day}" ${date === localDayKey() ? 'aria-current="date"' : ''}>
      <span>${visible}</span>${logged.length ? `<b aria-hidden="true">${html(sessionPlan(logged[0]).name)}</b>` : ''}<span class="history-day-dots" aria-hidden="true">${rest ? '<i class="has-incomplete"></i>' : ''}
      ${linked.has(date) ? '<i class="has-photo"></i>' : ''}${readings[date] ? '<i class="has-weight"></i>' : ''}</span></button>`);
  }
  return `<section class="surface settings-card history-month"><div class="section-top"><h2>${format(first, { month: 'long', year: 'numeric' })}</h2>
    <div class="builder-actions">${button('Previous month', 'history-month', '-1')}${button('Next month', 'history-month', '1')}</div></div>
    <div class="history-days">${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map(name => `<span class="history-weekday">${name}</span>`).join('')}${items.join('')}</div>
    <p class="heat-key calendar-key" aria-hidden="true">Fewer sets <i class="level-1"></i><i class="level-2"></i><i class="level-3"></i><i class="level-4"></i> More <i class="missed"></i> Missed <i class="has-weight"></i> Weigh-in</p></section>`;
}

const tile = (label, value, note = '') => `<div class="reading"><span>${label}</span><strong>${value}</strong>${note ? `<small>${note}</small>` : ''}</div>`;
const plannedSets = session => session.snapshot.exercises.reduce((sum, row) => sum + row.work.reduce((count, block) => count + block.sets, 0), 0);
function sessionTiles(session, unit, weights) {
  const metrics = sessionMetrics(session), planned = plannedSets(session), working = completedCounts(session).working;
  const score = weights === undefined || !session.completedAt ? null : workoutScore(session, weights);
  return `<div class="readings session-tiles">${tile('Working sets', planned ? `${working}<em>/${planned}</em>` : working)}${tile('Time', metrics.duration == null ? '––' : clockText(metrics.duration))}
    ${tile('Volume', metrics.volume == null ? '––' : volume(metrics.volume, unit))}${score?.status === 'available' ? tile('Score', `${score.score}<em>/100</em>`) : ''}</div>`;
}

// Each set is one chip. A dashed outline means the set was skipped or fell short of the planned reps.
export function setChips(session, row, unit) {
  const rows = historyRows(session, row);
  if (!rows.some(set => set.result)) return '<p class="builder-hint">No sets logged</p>';
  return `<ul class="set-chips">${rows.map(set => {
    const short = set.result?.reps != null && set.plan?.reps && Math.min(set.result.reps, set.result.rightReps ?? Infinity) < set.plan.reps.minimum;
    const name = set.purpose === 'warm-up' ? 'Warm-up' : 'Set ' + set.order;
    const detail = [name, set.result ? resultSummary(set.result, row, unit) : set.status === 'skipped' ? 'skipped' : 'not done', set.plan && 'planned ' + setBrief(set.plan, row, unit)].filter(Boolean).join(', ');
    return `<li class="${set.purpose === 'warm-up' ? 'warm' : ''}${!set.result ? ' off' : short ? ' short' : ''}" title="${html(detail)}"><span aria-hidden="true">${set.result ? html(resultBrief({ ...set.result, rir: null, rpe: null, failure: false }, row, unit)) : set.status === 'skipped' ? 'Skipped' : 'Not done'}</span><span class="sr-only">${html(detail)}</span></li>`;
  }).join('')}</ul>`;
}

function historyExercise(session, row, unit) {
  const notes = session.log?.exercises.find(exercise => exercise.id === row.id)?.notes;
  return `<div class="history-exercise"><h4>${html(row.exercise.name)}</h4>${setChips(session, row, unit)}${notes ? `<p class="session-note">${html(notes)}</p>` : ''}</div>`;
}

export function historyCard(session, unit, active, photos, entries, weights) {
  const plan = sessionPlan(session), status = sessionStatus(session);
  return `<article class="surface settings-card saved-routine history-card"><div class="section-top"><h2>${html(plan.name)}</h2><p class="history-status ${status === 'Completed' ? 'is-complete' : ''}">${status}</p></div>
    ${sessionTiles(session, unit, weights)}
    ${session.log?.notes ? `<p class="session-note">${html(session.log.notes)}</p>` : ''}
    <div class="history-lifts">${plan.exercises.map(row => historyExercise(session, row, unit)).join('')}</div>
    <div class="builder-actions">${session.completedAt ? button('Edit workout', 'history-edit', session.id) + button('Compare sessions', 'history-compare', session.id) +
      (active ? '' : button('Repeat workout', 'plan-repeat', session.id)) : button('Resume workout', 'active')}</div>
    ${session.completedAt ? `<details><summary>More</summary><div class="stack">${renderScore(workoutScore(session, weights))}
      ${session.durationKnown !== false && session.log ? `<p class="builder-hint">${historyTime(session)}</p>` : ''}${renderSessionEnergy(session, entries)}
      <section class="history-photos"><h4>Progress photos</h4>${renderPhotoArea(photos, dayOf(session), session.id, true)}</section>
      ${session.snapshot.revision > 0 ? `<details><summary>Original plan, version ${session.snapshot.revision}</summary>${renderPlan(session.snapshot, unit)}</details>` : ''}
      <div class="builder-actions">${button('Share workout summary', 'data-summary', session.id)}</div></div></details>` : ''}</article>`;
}

function historyTime(session) {
  const times = workoutTimes(session, session.completedAt);
  return `Active ${clockText(times.active)}${times.paused ? `, paused ${clockText(times.paused)}` : ''}`;
}

export function renderHistorySessions(data, state, unit, active, format, photos, user, missed = []) {
  const filtered = historyFilter(data.sessions, state.filters);
  const onDay = filtered.filter(session => dayOf(session) === state.day);
  const past = state.day <= localDayKey();
  const lost = missed.filter(entry => entry.date === state.day);
  return `<div class="stack session-list history-content">${renderHistoryFilters(data.sessions, state.filters)}
    <div class="calendar-layout">${renderHistoryCalendar(filtered, state.month, state.day, format, photos, user.entries, missed)}
    <div class="stack"><section class="surface settings-card history-date-details"><div class="section-top"><h2>${html(format(state.day, { weekday: 'long', month: 'short', day: 'numeric' }))}</h2>
      ${past ? `<button type="button" class="${onDay.length ? 'secondary' : 'primary'}" data-action="history-add" data-value="">Add missed workout</button>` : ''}</div>
      ${lost.map(entry => `<div class="missed-row"><span><i class="missed" aria-hidden="true"></i>Missed <strong>${html(entry.name)}</strong></span>${button('Log it', 'history-add', entry.versionID, `aria-label="Log ${html(entry.name)}"`)}</div>`).join('')}
      ${!onDay.length && !lost.length ? `<p class="builder-hint">${Object.values(state.filters).some(Boolean) ? 'No matching workouts on this date.' : 'No workout on this date.'}</p>` : ''}
      <details><summary>Bodyweight and photos</summary><div class="stack">${bodyweightOn(user.entries[state.day], state.day, unit)}${renderPhotoArea(photos, state.day, null, past)}</div></details></section>
    ${onDay.map(session => historyCard(session, unit, active, photos, user.entries, data.scoreWeights)).join('')}</div></div></div>`;
}

const signed = (value, text) => value === 0 ? 'Same' : (value > 0 ? '+' : '−') + text(Math.abs(value));
function changeSummary(comparison, unit, duration) {
  const { left, right, volumeChange, repsChange } = comparison;
  const flags = [comparison.orderChanged && 'Exercise order differed', comparison.equipmentChanged && 'Equipment differed', comparison.exercisesChanged && 'Exercise selection differed'].filter(Boolean);
  return `<div class="readings session-tiles">${tile('Sets', signed(left.count - right.count, String))}
    ${repsChange == null ? '' : tile('Reps', signed(repsChange, String))}${volumeChange == null ? '' : tile('Volume', signed(volumeChange, value => volume(value, unit)))}
    ${duration && left.duration != null && right.duration != null ? tile('Time', signed(left.duration - right.duration, clockText)) : ''}</div>
    ${flags.length ? `<p class="history-flag">${flags.join('. ')}.</p>` : ''}`;
}

// How a lift moved since last time: load first, then reps at the same load.
function liftMove({ row, best, previous }, unit) {
  if (!previous) return ['new', 'First time'];
  const load = (best.amount?.value ?? 0) - (previous.amount?.value ?? 0), reps = (best.reps ?? 0) - (previous.reps ?? 0);
  if (Math.abs(load) > 1e-6) {
    const sign = load > 0 ? '+' : '−', size = Math.abs(load);
    const text = ['weight', 'added', 'assistance'].includes(best.amount?.kind) ? `${shownMass(size, unit)} ${unit}` : `${Math.round(size)}${{ duration: ' s', distance: ' m' }[best.amount?.kind] ?? ''}`;
    return [(row.measurement === 'assistance' ? load < 0 : load > 0) ? 'up' : 'down', sign + text];
  }
  return reps ? [reps > 0 ? 'up' : 'down', `${reps > 0 ? '+' : '−'}${Math.abs(reps)} ${Math.abs(reps) === 1 ? 'rep' : 'reps'}`] : ['same', 'Same'];
}

export function renderFinishSummary(session, sessions, unit, entries, weights, records = '', picture = '') {
  const score = workoutScore(session, weights), changes = liftChanges(session, sessions), prior = priorComparable(session, sessions);
  const arrows = { up: '↑', down: '↓', same: '=', new: '○' };
  return `<div class="stack history-summary enter">${records}
    <div class="finish-top">${score.status === 'available' ? `<div>${gauge(score.score, score.summary)}<p class="builder-hint">Workout score</p></div>` : ''}${picture}</div>
    ${sessionTiles(session, unit)}
    ${changes.length ? `<section><h3>Top sets against last time</h3><ul class="lift-moves">${changes.map((change, index) => { const [kind, text] = liftMove(change, unit);
      return `<li style="--i:${index}"><span>${html(change.row.exercise.name)}</span><strong>${html(resultBrief({ ...change.best, rir: null, rpe: null, failure: false }, change.row, unit))}</strong><em class="${kind}"><i aria-hidden="true">${arrows[kind]}</i> ${text}</em></li>`; }).join('')}</ul></section>` : ''}
    ${renderSessionEnergy(session, entries)}<div class="builder-actions">${prior ? button('Compare sessions', 'history-compare', session.id) : ''}${button('View in Analytics', 'history-view-finished', session.id)}</div></div>`;
}

export function renderComparison(session, candidates, selectedID, scopeID, unit) {
  const other = candidates.find(item => item.id === selectedID) ?? candidates[0];
  if (!other) return '<p>No other finished sessions use this routine or any of its exercises.</p>';
  const scopes = comparisonScopes(session, other);
  const scope = scopes.find(item => item.id === scopeID) ?? scopes[0];
  const stats = compareSessions(session, other, scope.id);
  const side = (item, label) => `<section class="log-panel history-compare-side"><h3>${label}</h3><p class="builder-hint">${dayOf(item)}, ${html(sessionPlan(item).name)}</p>
    ${sessionPlan(item).exercises.filter(row => !scope.id || row.exercise.id === scope.id).map(row => historyExercise(item, row, unit)).join('')}</section>`;
  return `<div class="stack history-comparison">
    <div class="builder-fields">${select('Compare with', 'id="history-other"', options(candidates.map(item => [item.id, dayOf(item) + ' · ' + sessionPlan(item).name]), other.id))}
    ${select('Compare by', 'id="history-scope"', options(scopes.map(item => [item.id, item.name]), scope.id))}</div>
    ${changeSummary(stats, unit, !scope.id)}<div class="history-compare-grid">${side(session, 'Selected')}${side(other, 'Comparison')}</div></div>`;
}

const amountLabel = { weight: 'Weight', added: 'Added load', assistance: 'Assistance', duration: 'Duration (seconds)', distance: 'Distance (meters)', setting: 'Machine setting' };
function historyEditableSet(row, set, index) {
  const measurement = row.measurement;
  const reps = hasReps(measurement);
  const sided = row.counting === 'separateSides' || set.input.separateSides;
  const input = set.input;
  const label = (amountLabel[measurement] ?? '') + (['weight', 'added', 'assistance'].includes(measurement) ? ' (' + input.unit + ')' : '');
  const typed = (title, key, mode = 'decimal') => field(title, `data-history-input="${key}" inputmode="${mode}"`, input[key]);
  return `<div class="history-set-editor log-panel" data-history-set="${html(set.id)}"><strong>${set.purpose === 'warm-up' ? 'Warm-up set' : 'Set'} ${index + 1}</strong>
    ${set.plan ? `<p class="builder-hint">Plan ${html(setBrief(set.plan, row, input.unit))}</p>` : ''}
    ${select('Set status', 'data-history-set-field="status"', options(Object.entries({ pending: 'Unfinished', completed: 'Performed', skipped: 'Skipped' }), set.status))}
    ${set.status === 'completed' ? `<div class="builder-fields">${measurement !== 'bodyweight' ? typed(sided ? 'Left ' + label : label, 'amount', measurement === 'setting' ? 'text' : 'decimal') : ''}
      ${reps ? typed(sided ? 'Left reps' : row.counting === 'perSide' ? 'Reps per side' : 'Reps', 'reps', 'numeric') : ''}
      ${reps && sided ? typed('Right reps', 'rightReps', 'numeric') : ''}
      ${sided && measurement !== 'bodyweight' ? typed('Right ' + label, 'rightAmount', measurement === 'setting' ? 'text' : 'decimal') : ''}</div>
      ${(row.counting === 'perSide' || !reps) ? `<label class="builder-check"><input type="checkbox" data-history-input="separateSides" ${input.separateSides ? 'checked' : ''}>Log left and right</label>` : ''}
      <details data-history-disclosure="effort-${html(set.id)}"><summary>Actual effort</summary><div class="builder-fields">${typed('Actual RIR', 'rir', 'numeric')}
      ${typed('Actual RPE', 'rpe')}</div><label class="builder-check"><input type="checkbox" data-history-input="failure" ${input.failure ? 'checked' : ''}>Reached failure</label></details>` : ''}
    ${!set.plan ? button('Remove set', 'history-remove-set', set.id) : ''}</div>`;
}

export function renderHistoryEditor(draft, data, library) {
  const versions = data.routines.flatMap(routine => routine.versions.slice().reverse()).map(item => [item.id, item.name + ' · v' + item.revision]);
  return `<div class="stack history-editor">${draft.sessionID ? '<p class="builder-hint">Correct recorded results and notes. The original routine prescription stays with the workout.</p>' : `<div class="builder-fields">
    ${select('Routine template', 'data-history-draft="versionID"', option('', 'Standalone workout', draft.versionID) + options(versions, draft.versionID))}
    ${draft.versionID ? '' : field('Workout name', 'data-history-draft="name"', draft.name)}
    ${field('Workout date', 'data-history-draft="day" max="' + localDayKey() + '"', draft.day, 'date')}
    ${field('Start time', 'data-history-draft="start"', draft.start, 'time')}
    ${field('Duration in minutes (optional)', 'data-history-draft="minutes" inputmode="decimal"', draft.minutes)}</div>`}
    ${text('Workout notes', 'data-history-draft="notes"', draft.notes)}
    <label class="builder-check"><input type="checkbox" data-history-draft="incomplete" ${draft.incomplete ? 'checked' : ''}>Mark as incomplete</label>
    ${draft.exercises.map(exercise => `<section class="log-panel" data-history-exercise="${exercise.row.id}"><h3>${html(exercise.row.exercise.name)}</h3>
      <p class="builder-hint">${html(equipmentName(exercise.row))}</p>${text('Exercise notes', 'data-history-exercise-note', exercise.notes)}
      ${exercise.sets.map((set, index) => historyEditableSet(exercise.row, set, index)).join('')}
      ${button('Add set', 'history-add-set', exercise.row.id)}</section>`).join('')}
    <details class="log-panel" data-history-disclosure="exercise-add"><summary>Add exercise</summary><div class="builder-fields">
      ${select('Exercise to add', 'id="history-exercise-choice"', option('', 'Choose an exercise', '') + options(library.map(item => [item.id, item.name]), ''))}
      ${select('Track by', 'id="history-measurement"', options(Object.entries(measurements), 'weight'))}
      ${select('Rep counting', 'id="history-counting"', options(Object.entries({ total: 'Total reps', perSide: 'Equal per side', separateSides: 'Separate left and right' }), 'total'))}
      ${select('Load convention', 'id="history-basis"', options(Object.entries({ total: 'Total load', perDumbbell: 'Per dumbbell' }), 'total'))}
      ${field('Equipment or machine name', 'id="history-equipment"', '')}</div>${button('Add to workout', 'history-add-exercise')}</details>
    ${errors}<button type="button" class="primary" data-action="history-save">${draft.sessionID ? 'Save corrections' : 'Save missed workout'}</button></div>`;
}
