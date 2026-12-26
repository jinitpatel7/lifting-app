import { escapeHTML as html } from './exercises.js';
import { amount, exerciseOptions, setBrief } from './routine-ui.js';
import { hasReps, measurements } from './routines.js';
import { isBarbell, loadKey, previousResult, sessionInput, sessionPlan } from './workout-log.js';
import { kilogramsPerPound } from './storage.js';
import { clockText, plateOptions, typoHint, workoutSequence, workoutTimes } from './workout-tools.js';
import { barbell } from './charts.js';

const action = (label, key, value, style = 'secondary') => `<button type="button" class="${style}" data-action="${key}"${value ? ` data-value="${value}"` : ''}>${html(label)}</button>`;
const select = (label, id, choices) => `<label>${html(label)}<select id="${id}" aria-label="${html(label)}">${Object.entries(choices).map(([value, text]) => `<option value="${value}">${html(text)}</option>`).join('')}</select></label>`;
const field = (label, name, value, mode = 'text') => `<label>${html(label)}<input aria-label="${html(label)}" inputmode="${mode}" data-log-field="${name}" value="${html(value)}"></label>`;
const loadTypes = ['weight', 'added', 'assistance'];
const asNumber = value => value?.trim() ? Number(value.replace(',', '.')) : NaN;
const converted = (value, source, destination) => source === destination ? value : value * (source === 'lb' ? kilogramsPerPound : 1 / kilogramsPerPound);
const short = value => Number(value.toFixed(5));
// Converted loads carry long decimals. The field shows a clean number and the exact value stays until it is edited.
const tidy = value => { if (!/\.\d{3,}$/.test(value ?? '')) return value; const quarter = Math.round(value * 4) / 4; return String(Math.abs(value - quarter) < 0.03 ? quarter : Number(Number(value).toFixed(1))); };

export function workoutStep(session, row, set, field, direction, unit) {
  const input = sessionInput(set, unit);
  const sameLoad = field === 'rightAmount' && loadTypes.includes(row.measurement) ? asNumber(input.amount) : 0;
  const entered = asNumber(input[field]);
  const value = Number.isFinite(entered) ? entered : sameLoad || 0;
  const profile = session.log.loadProfiles?.[loadKey(row)];
  if (field === 'amount' && isBarbell(row) && profile) {
    const options = plateOptions(profile.bar, profile.plates, converted(value, input.unit, profile.unit));
    const candidate = direction > 0 ? options?.upper : options?.lower;
    return candidate == null ? null : String(short(converted(candidate, profile.unit, input.unit)));
  }
  const step = field === 'reps' || field === 'rightReps' ? 1 :
    row.measurement === 'duration' || row.measurement === 'distance' ? 5 :
      !loadTypes.includes(row.measurement) ? null : profile?.increment ? converted(profile.increment, profile.unit, input.unit) : input.unit === 'lb' ? 5 : 2.5;
  return step == null ? null : String(short(Math.max(0, value + step * direction)));
}

function plateText(row, input, profile) {
  if (!isBarbell(row) || !profile) return '';
  const target = asNumber(input.amount);
  if (!Number.isFinite(target)) return 'Enter a target load in the set above.';
  const options = plateOptions(profile.bar, profile.plates, converted(target, input.unit, profile.unit));
  if (!options) return '';
  if (options.exact) return options.plates.length ? `Per side: ${options.plates.join(' + ')} ${profile.unit}` : 'Empty bar.';
  const reachable = [options.lower, options.upper].filter(value => value != null).map(value => value + ' ' + profile.unit);
  return reachable.length ? 'Closest available totals: ' + reachable.join(' or ') + '.' : 'No reachable load.';
}

function plateDrawing(row, input, profile) {
  const target = asNumber(input.amount);
  if (!isBarbell(row) || !profile || !Number.isFinite(target)) return '';
  const options = plateOptions(profile.bar, profile.plates, converted(target, input.unit, profile.unit));
  return options?.exact ? barbell(options.plates, profile.bar, profile.unit) : '';
}

function restDetails(result) {
  const rest = result.actualRest;
  return [rest?.measuredSeconds == null ? '' : `Measured rest ${rest.measuredSeconds}s`,
    rest?.editedSeconds == null ? '' : `Edited rest ${rest.editedSeconds}s`].filter(Boolean).join(' · ');
}

export function updateWorkoutFields(node, session, history, row, set, exercise, unit) {
  const input = sessionInput(set, unit);
  const previous = previousResult(session, history, row, set, exercise);
  const plan = sessionInput({ ...set, input: null }, input.unit);
  const previousInput = previous ? sessionInput({ plan: { target: previous.amount, reps: { minimum: previous.reps } } }, input.unit) : {};
  plan.amount ||= previousInput.amount;
  plan.reps ||= previousInput.reps;
  plan.rightReps ||= previous?.rightReps;
  if (previous?.rightAmount) plan.rightAmount = sessionInput({ plan: { target: previous.rightAmount } }, input.unit).amount;
  plan.repRange = set.plan?.reps;
  const sided = hasReps(row.measurement) ? row.counting === 'separateSides' || (row.counting === 'perSide' && input.separateSides) : input.separateSides;
  node.querySelector('.log-typo').textContent = typoHint(sided ? input : { ...input, rightReps: '', rightAmount: '' }, plan, row);
  const calculator = node.querySelector('[data-log-plate-result]');
  if (calculator) calculator.textContent = plateText(row, input, session.log.loadProfiles?.[loadKey(row)]);
  const drawing = node.querySelector('[data-log-bar]');
  if (drawing) drawing.innerHTML = plateDrawing(row, input, session.log.loadProfiles?.[loadKey(row)]);
}

const stepper = (label, name, value, mode, steps = true) => !steps ? field(label, name, value, mode) : `<div class="stepper">
    <button type="button" class="secondary" data-action="log-step" data-value="${name}/-1" aria-label="Decrease ${html(label.toLowerCase())}">−</button>${field(label, name, value, mode)}
    <button type="button" class="secondary" data-action="log-step" data-value="${name}/1" aria-label="Increase ${html(label.toLowerCase())}">+</button></div>`;

export function resultSummary(result, row, unit, precision) {
  const load = amount(result.amount, unit, precision);
  const right = amount(result.rightAmount, unit, precision);
  const reps = result.rightReps != null ? `${result.reps} left / ${result.rightReps} right`
    : result.reps == null ? '' : `${result.reps} reps${row.counting === 'perSide' ? ' per side' : ''}`;
  return [right ? `${load} left / ${right} right` : load && `${load}${row.basis === 'perDumbbell' && row.measurement === 'weight' ? ' per dumbbell' : ''}`, reps,
    result.rir == null ? '' : `RIR ${result.rir}`, result.rpe == null ? '' : `RPE ${result.rpe}`,
    result.failure ? 'To failure' : ''].filter(Boolean).join(' · ');
}

// A finished set on one short line, such as "225 lb × 6 · RIR 2".
export function resultBrief(result, row, unit) {
  const load = amount(result.amount, unit), right = amount(result.rightAmount, unit);
  const reps = result.reps == null ? '' : result.rightReps != null ? `${result.reps}/${result.rightReps}` : String(result.reps);
  const loads = right ? `${load} / ${right}` : load;
  return [loads && reps ? `${loads} × ${reps}` : loads || (reps && reps + ' reps'), result.failure ? 'to failure' : result.rir != null ? 'RIR ' + result.rir : result.rpe != null ? 'RPE ' + result.rpe : ''].filter(Boolean).join(' · ');
}

// Warm-ups and working sets count separately: W1, W2, then 1, 2, 3.
const setNumber = (exercise, set) => exercise.sets.filter(item => item.purpose === set.purpose).indexOf(set) + 1;
const setName = (exercise, set) => (set.purpose === 'warm-up' ? 'Warm-up ' : 'Set ') + setNumber(exercise, set);

function setCard(session, history, exercise, row, set, index, unit) {
  const input = sessionInput(set, unit);
  const previous = previousResult(session, history, row, set, exercise);
  const result = session.results.find(item => item.id === set.id);
  const badge = set.status === 'pending' ? (set.input ? 'Edited' : 'Planned') : set.status === 'completed' ? 'Completed' : 'Skipped';
  const amountLabel = ({ duration: 'Duration (seconds)', distance: 'Distance (meters)', setting: 'Machine setting',
    added: `Added load (${input.unit})`, assistance: `Assistance (${input.unit})` })[row.measurement]
    ?? (row.basis === 'perDumbbell' ? `Load per dumbbell (${input.unit})` : `Weight (${input.unit})`);
  const repBased = hasReps(row.measurement);
  const sided = repBased ? row.counting === 'separateSides' || (row.counting === 'perSide' && input.separateSides) : input.separateSides;
  const repsLabel = sided ? 'Left reps' : row.counting === 'perSide' ? 'Reps per side' : 'Reps';
  const profile = session.log.loadProfiles?.[loadKey(row)];
  const configure = loadTypes.includes(row.measurement);
  const options = `<details class="log-set-options" data-log-disclosure="set-${set.id}"><summary>Set options</summary><div class="builder-actions">
      ${set.status === 'pending' ? action('Skip set', 'log-skip-set', set.id) : ''}
      ${index ? action('Move set up', 'log-set-up', set.id) : ''}
      ${index + 1 < exercise.sets.length ? action('Move set down', 'log-set-down', set.id) : ''}
      ${action('Delete set', 'log-delete-set', set.id)}</div></details>`;
  return `<div class="log-set ${badge.toLowerCase()}" data-log-set="${set.id}">
    <div class="section-top"><strong>${setName(exercise, set)}</strong>${result && set.status === 'completed' ? `<span class="log-result">${html(resultBrief(result, row, unit))}</span>` : `<span class="log-badge">${badge}</span>`}</div>
    ${set.status === 'pending' && (set.plan || previous) ? `<p class="log-lines">${set.plan ? `<span><b>Plan</b> ${html(setBrief(set.plan, row, unit))}</span>` : ''}${previous ? `<span><b>Last</b> ${html(resultBrief(previous, row, unit))}</span>` : ''}</p>` : ''}
    ${set.status === 'pending' ? `<div class="builder-fields log-fields">
      ${row.measurement === 'bodyweight' ? '' : stepper(sided ? 'Left · ' + amountLabel : amountLabel, 'amount', tidy(input.amount), row.measurement === 'setting' ? 'text' : 'decimal', row.measurement !== 'setting')}
      ${hasReps(row.measurement) ? stepper(repsLabel, 'reps', input.reps, 'numeric') : ''}
      ${sided && repBased ? stepper('Right reps', 'rightReps', input.rightReps, 'numeric') : ''}
      ${sided && row.measurement !== 'bodyweight' ? stepper('Right · ' + amountLabel + (repBased ? ' (optional)' : ''), 'rightAmount', tidy(input.rightAmount) ?? '', row.measurement === 'setting' ? 'text' : 'decimal', row.measurement !== 'setting' && !isBarbell(row)) : ''}
      </div>${!repBased || row.counting === 'perSide' ? action(sided ? 'Use a single result' : 'Log left and right', 'log-sides', set.id) : ''}
      ${configure && isBarbell(row) ? `<div data-log-bar>${plateDrawing(row, input, profile)}</div>` : ''}
      ${configure ? `<details data-log-disclosure="gear-${exercise.id}"><summary>${isBarbell(row) ? 'Plate calculator' : 'Equipment increment'}</summary>
        <div class="builder-fields">
          ${isBarbell(row) ? `<label>Bar weight (${profile?.unit ?? input.unit})<input aria-label="Bar weight" inputmode="decimal" data-log-gear="bar" value="${profile?.bar ?? ''}"></label>
          <label>Available plates, weight × pairs<input aria-label="Available plates" data-log-gear="plates" placeholder="20x2, 5x1" value="${html(profile?.plates.map(plate => plate.weight + 'x' + plate.count).join(', ') ?? '')}"></label>`
          : `<label>Load step (${profile?.unit ?? input.unit})<input aria-label="Load step" inputmode="decimal" data-log-gear="increment" value="${profile?.increment ?? ''}"></label>`}
        </div>${action('Save equipment', 'log-save-equipment', set.id)}
        <p class="builder-hint" data-log-plate-result>${html(plateText(row, input, profile))}</p></details>` : ''}
      <p class="log-typo builder-hint" role="status"></p>
      <details class="log-effort" data-log-disclosure="effort-${exercise.id}"><summary>Actual effort</summary><div class="builder-fields">
        ${field('Actual RIR', 'rir', input.rir, 'numeric')}${field('Actual RPE', 'rpe', input.rpe, 'decimal')}
        <label class="builder-check"><input type="checkbox" data-log-field="failure" ${input.failure ? 'checked' : ''}>Reached failure</label></div>
      </details>` : ''}
    ${result && set.status === 'completed' ? `<details data-log-disclosure="rest-${set.id}"><summary>Edit${restDetails(result) ? ' · ' + restDetails(result) : ''}</summary>
        ${action('Undo completion', 'log-undo', set.id)}<label>Edited rest (seconds)<input aria-label="Edited rest (seconds)" inputmode="numeric" data-log-rest-edit value="${result.actualRest?.editedSeconds ?? ''}"></label>${options}
      </details>` : ''}
    ${set.status === 'skipped' ? action('Restore set', 'log-restore-set', set.id) : ''}
    ${set.status === 'completed' ? '' : options}
  </div>`;
}

// Which exercise and set the logger shows. It follows the planned order until another one is picked.
export function workoutFocus(log, plan, view = {}) {
  const open = log.exercises.filter(exercise => !exercise.queuedAt && plan.exercises.some(row => row.id === exercise.id));
  const next = workoutSequence(log, plan).find(item => item.set.status === 'pending') ?? null;
  const exercise = open.find(item => item.id === view.exerciseID) ?? open.find(item => item.id === next?.exerciseID) ?? open.at(-1) ?? null;
  const set = exercise?.sets.find(item => item.id === view.setID) ?? (next?.exerciseID === exercise?.id ? next?.set : null) ??
    exercise?.sets.find(item => item.status === 'pending') ?? exercise?.sets.at(-1) ?? null;
  return { open, next, exercise, set };
}

export function renderWorkout(session, database, catalog, exercises, unit, suggest = () => '', view = {}) {
  const plan = sessionPlan(session);
  const log = session.log;
  const { open, next, exercise, set } = workoutFocus(log, plan, view);
  const rowOf = item => plan.exercises.find(row => row.id === item?.id);
  const allSets = log.exercises.flatMap(item => item.sets);
  const queued = log.exercises.filter(item => item.queuedAt).sort((a, b) => a.queuedAt.localeCompare(b.queuedAt));
  const linked = database.routines.some(routine => routine.id === plan.routineID);
  const paused = Boolean(log.clock?.pausedAt);
  const timing = workoutTimes(session, new Date().toISOString());
  const done = item => item.sets.filter(entry => entry.status === 'completed').length;
  const ticks = item => item.sets.map(entry => `<i class="${entry.status}${entry === set ? ' next' : ''}"></i>`).join('');
  const picker = (item, body) => `<button type="button" data-action="log-view-exercise" data-value="${item.id}" ${item === exercise ? 'aria-current="step"' : ''} aria-label="${html(rowOf(item).exercise.name)}, ${done(item)} of ${item.sets.length} sets done">${body}</button>`;
  const position = open.indexOf(exercise), row = rowOf(exercise);
  const group = plan.groups.find(item => item.members.includes(exercise?.id));
  const move = (offset, label, sign) => `<button type="button" class="icon-button" data-action="log-view-exercise" data-value="${open[position + offset]?.id ?? ''}" ${open[position + offset] ? '' : 'disabled'} aria-label="${label}">${sign}</button>`;
  const primary = set?.status === 'pending' ? paused ? action('Resume to log sets', 'log-workout-resume', '', 'primary') : action(`Complete ${setName(exercise, set).toLowerCase()}`, 'log-complete-next', exercise.id + '/' + set.id, 'primary') :
    next ? action(`Next: ${next.exerciseID === exercise?.id ? setName(exercise, next.set) : rowOf(log.exercises.find(item => item.id === next.exerciseID)).exercise.name}`, 'log-view-next', '', 'primary') :
      queued.length || !allSets.length ? '' : action('Finish workout', 'plan-finish', session.id, 'primary');
  return `<div class="workout-editor">
    <div class="log-top"><div class="log-timing"><span><strong>${session.results.length}</strong> of ${allSets.length} sets</span><span><strong data-clock="active">${clockText(timing.active)}</strong>${paused ? ' paused' : ''}</span></div>
      <div class="set-track" role="group" aria-label="Exercises">${open.map(item => `<span style="flex-grow:${Math.max(1, item.sets.length)}">${picker(item, ticks(item))}</span>`).join('')}</div></div>
    <div class="log-stage"><nav class="log-rail" aria-label="Exercises in this workout"><ol>${open.map(item => `<li>${picker(item, `<span>${html(rowOf(item).exercise.name)}</span><small>${done(item)}/${item.sets.length}</small>`)}</li>`).join('')}</ol></nav>
    <div class="log-main"><p class="entry-error" role="alert" id="plan-session-error"></p><div id="log-confirmation"></div>
    ${exercise ? `<section class="log-exercise" data-log-exercise="${exercise.id}"><div class="log-heading">${move(-1, 'Previous exercise', '‹')}<div><p>Exercise ${position + 1} of ${open.length}</p><h3>${html(row.exercise.name)}</h3></div>${move(1, 'Next exercise', '›')}</div>
        ${suggest(row, exercise)}
        ${group ? `<p class="plan-group-label">${html(group.kind)}, ${group.rounds} rounds, with ${html(group.members.filter(id => id !== exercise.id).map(id => plan.exercises.find(item => item.id === id)?.exercise.name).filter(Boolean).join(', '))}</p>` : ''}
        ${exercise.notes ? `<p class="session-note">${html(exercise.notes)}</p>` : ''}
        <div class="set-tabs" role="group" aria-label="Sets">${exercise.sets.map(item => { const result = session.results.find(entry => entry.id === item.id);
          return `<button type="button" class="${item.status}" data-action="log-view-set" data-value="${item.id}" ${item === set ? 'aria-current="step"' : ''} aria-label="${setName(exercise, item)}, ${item.status === 'pending' ? 'to do' : item.status}"><b>${item.purpose === 'warm-up' ? 'W' : ''}${setNumber(exercise, item)}</b><small>${item.status === 'completed' && result ? html(resultBrief({ ...result, rir: null, rpe: null, failure: false }, row, unit).replace(` ${unit}`, '')) : item.status === 'skipped' ? 'Skipped' : ''}</small></button>`; }).join('')}
          <button type="button" data-action="log-add-set" data-value="${exercise.id}" aria-label="Add working set"><b>+</b><small>Set</small></button></div>
        ${set ? setCard(session, database.sessions, exercise, row, set, exercise.sets.indexOf(set), unit) : '<p class="builder-hint">Add a set to start logging.</p>'}
        <details data-log-disclosure="exercise-options"><summary>Exercise notes and options</summary>
          <label class="log-notes">Exercise notes<textarea aria-label="Exercise notes" data-log-field="exerciseNotes" rows="2">${html(exercise.notes)}</textarea></label><div class="builder-actions">
          ${action('Add warm-up set', 'log-add-warm', exercise.id)}${action('Equipment busy', 'log-queue', exercise.id)}${action('Skip remaining sets', 'log-skip-exercise', exercise.id)}
          ${exercise.sets.some(item => item.status === 'skipped') ? action('Restore skipped sets', 'log-restore-exercise', exercise.id) : ''}
          ${position > 0 ? action('Move exercise earlier', 'log-exercise-up', exercise.id) : ''}
          ${position + 1 < open.length ? action('Move exercise later', 'log-exercise-down', exercise.id) : ''}
          ${action('Delete exercise', 'log-delete-exercise', exercise.id)}</div></details></section>` : '<p class="builder-hint">Open Workout options to add an exercise.</p>'}
    ${queued.length ? `<section class="log-panel" aria-label="Busy equipment queue"><h3>Busy equipment</h3>
      ${queued.map(item => `<div class="section-top"><span>${html(rowOf(item)?.exercise.name)}</span>${action('Resume exercise', 'log-resume', item.id)}</div>`).join('')}</section>` : ''}
    <details class="log-panel" data-log-disclosure="workout-options" ${exercise ? '' : 'open'}><summary>Workout options</summary><div class="stack">
      <label class="log-notes">Workout notes<textarea aria-label="Workout notes" data-log-field="sessionNotes" rows="2">${html(log.notes)}</textarea></label>
      <label class="builder-check"><input type="checkbox" data-log-field="trackRest" ${log.trackRest ? 'checked' : ''}>Track actual rest</label>
      <details data-log-disclosure="add-exercise"><summary>Add exercise</summary><div class="builder-fields">
        <label>Search exercises<input type="search" id="log-exercise-search" aria-label="Search exercises"></label>
        <label>Exercise<select id="log-exercise-choice" aria-label="Exercise">${exerciseOptions(catalog, exercises, '')}</select></label>
        ${select('Track by', 'log-measurement', measurements)}
        ${select('Rep counting', 'log-counting', { total: 'Total reps', perSide: 'Per side', separateSides: 'Separate sides' })}
        ${select('Load convention', 'log-basis', { total: 'Total load', perDumbbell: 'Per dumbbell' })}
        <label>Equipment or machine name<input id="log-equipment" aria-label="Equipment or machine name"></label>
      </div>${action('Add to workout', 'log-add-exercise')}</details>
      <div class="builder-actions">${action('Edit this workout', 'plan-session-edit', session.id)}${linked ? action('Update routine', 'log-update-routine') : ''}${action('End early', 'log-end-early')}</div></div></details>
    </div></div>
    <aside class="log-dock" aria-label="Workout controls">
      ${log.rest ? `<div class="log-rest-dock"><span class="rest-dial"><svg viewBox="0 0 44 44" aria-hidden="true"><circle cx="22" cy="22" r="19"/><circle data-rest-dial data-total="${log.rest.targetSeconds + log.rest.extension}" pathLength="1" cx="22" cy="22" r="19"/></svg><span role="timer" data-clock="rest"></span></span><strong>Rest</strong>
        <div class="log-quick">${paused ? '' : action('+15s', 'log-timer-extend') + action('Restart', 'log-timer-restart')}${action('Skip rest', 'log-timer-skip')}</div></div>` : ''}
      <div class="log-controls">${action(paused ? 'Resume' : 'Pause', paused ? 'log-workout-resume' : 'log-workout-pause')}${log.undo ? action('Undo', 'log-undo-last') : ''}${primary}</div>
    </aside>
  </div>`;
}
