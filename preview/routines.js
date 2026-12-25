import { isDay, kilogramsPerPound, localDayKey } from './storage.js';
import { applyWorkoutChange, reconcileLog, rememberScoreSlots, repeatLog, routineFromLog, sessionPlan, variantKey, workoutLog } from './workout-log.js';
import { applyScheduleChange, scheduleEntry, scheduleVersion } from './schedule.js';
import { invalidateHistoryPredictions, saveHistoryEntry } from './history.js';
import { programContext, validateAnalytics } from './analytics.js';
import { progressionWorkingSets, suggestProgression, validateProgressionRule } from './progression.js';
import { captureForecasts } from './forecast.js';
import { validEnergyInput } from './workout-energy.js';
import { validateScoreWeights } from './workout-score.js';
import { withGoal } from './goals.js';
export { sessionPlan } from './workout-log.js';

const storageKey = 'setline-personal-routines-v1';
const uuid = () => crypto.randomUUID();

export const measurements = { weight: 'Weight and reps', bodyweight: 'Bodyweight', added: 'Added load', assistance: 'Assistance',
  duration: 'Duration', distance: 'Distance', setting: 'Machine setting' };
export const hasReps = measurement => !['duration', 'distance'].includes(measurement);
export const newest = routine => routine.versions.at(-1);
export const blankSet = () => ({ id: uuid(), sets: '1', minimum: '', maximum: '', target: '', rest: '',
  structure: 'straight', amrap: false, effort: 'none', effortValue: '' });

export function draftExercise(exercise) {
  const { id, name, equipment = null, variation = '', primary, secondary } = exercise;
  const muscles = primary || secondary ? { primary: [...primary ?? []], secondary: [...secondary ?? []] } : {};
  return { id: uuid(), exercise: { id, name, equipment, variation, ...muscles }, equipmentLabel: '', basis: 'total', counting: 'total',
    measurement: equipment ? 'weight' : 'bodyweight', warm: [], work: [blankSet()] };
}

export function newGroup(kind) {
  return { id: uuid(), kind, members: [], rounds: '3', restExercises: '0', restRounds: '0' };
}

function whole(input, label, minimum) {
  const value = Number(input);
  if (String(input).trim() === '' || !Number.isSafeInteger(value) || value < minimum) {
    throw new Error(`${label} must be a whole number of ${minimum} or more.`);
  }
  return value;
}

function optionalNumber(input, label, minimum) {
  const value = Number(input);
  if (!Number.isFinite(value) || value < minimum) throw new Error(`Enter a valid ${label.toLowerCase()}.`);
  return value;
}

function setPrescription(set, measurement, unit, sessionOnly) {
  const sets = whole(set.sets, 'Set count', 1);
  const amrap = hasReps(measurement) && set.amrap;
  let reps = null;
  if (hasReps(measurement) && ((!amrap && !sessionOnly) || set.minimum !== '' || set.maximum !== '')) {
    const minimum = whole(set.minimum, 'Minimum reps', 1);
    reps = { minimum, maximum: whole(set.maximum || set.minimum, 'Maximum reps', minimum) };
  }
  const rest = set.rest === '' ? null : whole(set.rest, 'Rest', 0);
  let effort = null;
  if (set.effort === 'failure') effort = { kind: 'failure' };
  if (set.effort === 'rir') effort = { kind: 'rir', value: whole(set.effortValue, 'RIR', 0) };
  if (set.effort === 'rpe') {
    const value = optionalNumber(set.effortValue, 'RPE', 1);
    if (value > 10) throw new Error('Enter target RPE from 1 to 10.');
    effort = { kind: 'rpe', value };
  }
  const text = String(set.target).trim();
  let target = null;
  if (text && measurement !== 'bodyweight') {
    if (text === set.originalText && set.originalTarget?.kind === measurement) {
      target = set.originalTarget;
    } else if (measurement === 'setting') {
      target = { kind: measurement, value: text };
    } else {
      const value = optionalNumber(text, measurements[measurement], 0);
      if (!hasReps(measurement) && value === 0) throw new Error(`${measurements[measurement]} must be greater than zero.`);
      const physicalLoad = hasReps(measurement) && unit === 'lb' ? value * kilogramsPerPound : value;
      target = { kind: measurement, value: physicalLoad };
    }
  }
  return { id: set.id, sets, reps, target, rest, structure: set.structure, amrap, effort,
    ...(reps && set.progressionFloor != null ? { progressionFloor: Math.min(set.progressionFloor, reps.minimum) } : {}) };
}

export function validatedPlan(draft, unit, sessionOnly = false) {
  const name = draft.name.trim();
  if (!name || !draft.exercises.length) throw new Error('Enter a routine name and add an exercise.');
  if (new Set(draft.exercises.map(row => row.id)).size !== draft.exercises.length) throw new Error('Each exercise needs its own slot.');
  const exercises = draft.exercises.map(row => {
    const { id, exercise, equipmentLabel, measurement, basis, counting, warm, work } = row;
    if (!Object.hasOwn(measurements, measurement) || (!work.length && !sessionOnly)) throw new Error(`Choose a measurement and working set for ${exercise.name}.`);
    if (measurement === 'setting' && !equipmentLabel.trim()) throw new Error(`Enter the machine name for ${exercise.name}.`);
    if (measurement === 'weight' && basis === 'perDumbbell' && exercise.equipment !== 'dumbbell') {
      throw new Error('Use per-dumbbell load with a dumbbell exercise.');
    }
    try {
      return { id, exercise, equipmentLabel: equipmentLabel.trim(), measurement, basis, counting,
        warm: warm.map(set => setPrescription(set, measurement, unit, sessionOnly)), work: work.map(set => setPrescription(set, measurement, unit, sessionOnly)) };
    } catch (error) { throw new Error(`${exercise.name}: ${error.message}`); }
  });
  const occupied = new Set();
  const groups = draft.groups.map(group => {
    const ids = new Set(group.members);
    const positions = exercises.flatMap((row, index) => ids.has(row.id) ? [index] : []);
    if (ids.size !== group.members.length || ids.size < 2 || (group.kind === 'Superset' && ids.size !== 2)
      || positions.length !== ids.size || positions.at(-1) - positions[0] + 1 !== positions.length
      || [...ids].some(id => occupied.has(id))) {
      throw new Error('Choose two adjacent exercises for a superset or two or more for a circuit. Each exercise can belong to one group.');
    }
    for (const id of ids) occupied.add(id);
    return { ...group, members: positions.map(index => exercises[index].id), rounds: whole(group.rounds, 'Rounds', 1),
      restExercises: whole(group.restExercises, 'Rest between exercises', 0), restRounds: whole(group.restRounds, 'Rest between rounds', 0) };
  });
  return { name, categoryID: draft.categoryID || null, exercises, groups };
}

export function makeDraft(version, unit) {
  if (!version) return { routineID: uuid(), expectedVersionID: null, name: '', categoryID: '', exercises: [], groups: [] };
  const draftSet = set => {
    const isLoad = ['weight', 'added', 'assistance'].includes(set.target?.kind);
    const value = isLoad && unit === 'lb' ? set.target.value / kilogramsPerPound : set.target?.value;
    const formatted = typeof value === 'number' ? String(Number(value.toFixed(6))) : (value ?? '');
    return { ...set, sets: String(set.sets), minimum: String(set.reps?.minimum ?? ''), maximum: String(set.reps?.maximum ?? ''),
      target: formatted, rest: String(set.rest ?? ''), effort: set.effort?.kind ?? 'none', effortValue: String(set.effort?.value ?? ''),
      originalTarget: set.target, originalText: formatted };
  };
  return { routineID: version.routineID, expectedVersionID: version.id, name: version.name, categoryID: version.categoryID ?? '',
    exercises: version.exercises.map(row => ({ ...row, warm: row.warm.map(draftSet), work: row.work.map(draftSet) })),
    groups: version.groups.map(group => ({ ...group, members: [...group.members], rounds: String(group.rounds),
      restExercises: String(group.restExercises), restRounds: String(group.restRounds) })) };
}

export function reorder(items, fromID, toID) {
  const from = items.findIndex(item => item.id === fromID);
  const to = items.findIndex(item => item.id === toID);
  if (from < 0 || to < 0 || from === to) return;
  const [item] = items.splice(from, 1);
  items.splice(to, 0, item);
}

export function createRoutineStore(storage) {
  function load() {
    const raw = storage.getItem(storageKey);
    const empty = { categories: [], routines: [], sessions: [], schedule: [], weekdayRules: [], rotations: [], programBlocks: [], readiness: [] };
    if (raw === null) return empty;
    const data = JSON.parse(raw);
    if (![data?.categories, data?.routines, data?.sessions].every(Array.isArray)) throw new Error('Routine storage could not be read.');
    return { ...empty, ...data, schedule: data.schedule ?? [] };
  }

  function save(change) {
    const data = load();
    const before = data.predictions?.length ? structuredClone(data.sessions) : [];
    change(data);
    if (data.predictions?.length) data.predictions = invalidateHistoryPredictions(before, data.sessions, data.predictions);
    storage.setItem(storageKey, JSON.stringify(data));
    return data;
  }

  function addSession(data, snapshot, referenceID = null, scheduleID = null, source = null, now = new Date()) {
    if (data.sessions.some(session => !session.completedAt)) throw new Error('Finish the active workout before starting another.');
    const original = source && data.routines.find(routine => routine.id === snapshot.routineID)?.versions.find(version => version.id === snapshot.id);
    const exactRepeat = source && original && JSON.stringify(original.exercises) === JSON.stringify(snapshot.exercises);
    const queued = !source || exactRepeat ? (data.progressionDecisions ?? []).filter(item => item.versionID === snapshot.id && item.working) : [];
    const eligible = queued.length && programContext(data, { localDate: localDayKey(now), scheduleID }).kind !== 'deload';
    const effective = eligible ? { ...snapshot, exercises: snapshot.exercises.map(row => {
      const decision = queued.find(item => item.rowID === row.id);
      return decision ? { ...row, work: decision.working } : row;
    }) } : snapshot;
    const session = { id: uuid(), snapshot, intendedPlan: eligible ? effective : null,
      override: eligible ? effective : null, referenceID, scheduleID, startedAt: now.toISOString(),
      localDate: localDayKey(now), timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone, completedAt: null,
      results: [], routineBaseID: source?.routineBaseID ?? snapshot.id };
    session.log = source && !eligible ? repeatLog(workoutLog(source)) : workoutLog(session);
    rememberScoreSlots(session);
    captureForecasts(data, session, now);
    data.sessions.push(session);
    if (eligible) data.progressionDecisions = data.progressionDecisions.filter(item => !queued.includes(item));
  }

  function active(data, id) {
    const session = data.sessions.find(item => item.id === id && !item.completedAt);
    if (!session) throw new Error('This workout is already complete.');
    return session;
  }

  return {
    load,
    addCategory(category) {
      return save(data => {
        if (!category.name.trim()) throw new Error('Enter a category name.');
        if (data.categories.some(item => item.name.localeCompare(category.name, undefined, { sensitivity: 'base' }) === 0)) {
          throw new Error('A category with that name already exists.');
        }
        data.categories.push(category);
      });
    },
    saveRoutine(draft, unit) {
      return save(data => {
        const plan = validatedPlan(draft, unit);
        if (plan.categoryID && !data.categories.some(category => category.id === plan.categoryID)) throw new Error('Choose a saved category.');
        const routine = data.routines.find(item => item.id === draft.routineID);
        const prior = routine && newest(routine);
        if ((prior?.id ?? null) !== draft.expectedVersionID) throw new Error('This routine changed. Reopen it before saving an edit.');
        const { name, categoryID, exercises, groups } = prior ?? {};
        if (prior && JSON.stringify(plan) === JSON.stringify({ name, categoryID, exercises, groups })) return;
        const version = { ...plan, id: uuid(), routineID: draft.routineID, revision: (prior?.revision ?? 0) + 1, createdAt: new Date().toISOString() };
        if (routine) routine.versions.push(version);
        else data.routines.push({ id: draft.routineID, versions: [version] });
      });
    },
    saveProgressionRule(routineID, versionID, rowID, rule) {
      return save(data => {
        const { row } = progressionSlot(data, routineID, versionID, rowID);
        if (rule) validateProgressionRule(row, rule);
        const variant = variantKey(row);
        data.progressionRules = (data.progressionRules ?? []).filter(item => item.variant !== variant);
        data.disabledProgression = (data.disabledProgression ?? []).filter(key => key !== variant);
        if (rule) data.progressionRules.push({ variant, rule });
        else data.disabledProgression.push(variant);
      });
    },
    acceptProgression(routineID, versionID, rowID, reviewed, scope = 'routine', editedDraft = null, unit = 'kg') {
      return save(data => {
        const { routine, version, row } = progressionSlot(data, routineID, versionID, rowID);
        const current = suggestProgression(data, version, row);
        if (!current.changes.length || current.fingerprint !== reviewed.fingerprint) {
          throw new Error('The suggestion changed. Reopen the review before accepting it.');
        }
        if (!['once', 'routine', 'dismiss'].includes(scope)) throw new Error('Choose how to apply the recommendation.');
        if (scope === 'routine' && newest(routine).id !== versionID) throw new Error('Review the current routine version to update it.');
        let work = progressionWorkingSets(row, current);
        if (editedDraft && scope !== 'dismiss') {
          const edited = validatedPlan(editedDraft, unit).exercises.find(entry => entry.id === rowID);
          if (!edited || variantKey(edited) !== variantKey(row)) throw new Error('Keep the original exercise and equipment when editing targets.');
          work = edited.work;
        }
        if (work.reduce((sum, block) => sum + block.sets, row.warm.reduce((sum, block) => sum + block.sets, 0)) > 10_000) {
          throw new Error('Reduce this exercise’s set count before saving the recommendation.');
        }
        data.progressionDecisions = (data.progressionDecisions ?? []).filter(item => item.versionID !== versionID || item.rowID !== rowID);
        if (scope !== 'routine') {
          data.progressionDecisions.push({ versionID, rowID, fingerprint: current.fingerprint, working: scope === 'once' ? work : null });
          return;
        }
        const exercises = version.exercises.map(entry => entry.id === rowID ? { ...row, work } : entry);
        routine.versions.push({ ...version, exercises, id: uuid(), revision: version.revision + 1, createdAt: new Date().toISOString() });
      });
    },
    duplicate(routineID) {
      return save(data => {
        const routine = data.routines.find(item => item.id === routineID);
        if (!routine) throw new Error('Routine not found.');
        const copy = structuredClone(newest(routine));
        const ids = new Map();
        for (const row of copy.exercises) {
          const id = uuid();
          ids.set(row.id, id);
          row.id = id;
          for (const set of [...row.warm, ...row.work]) set.id = uuid();
        }
        copy.groups = copy.groups.map(group => ({ ...group, id: uuid(), members: group.members.map(id => ids.get(id)) }));
        const id = uuid();
        data.routines.push({ id, versions: [{ ...copy, name: `${copy.name} copy`, id: uuid(), routineID: id, revision: 1, createdAt: new Date().toISOString() }] });
      });
    },
    start(routineID) {
      return save(data => {
        const routine = data.routines.find(item => item.id === routineID);
        if (!routine) throw new Error('Routine not found.');
        addSession(data, newest(routine));
      });
    },
    startEmpty() {
      return save(data => addSession(data, { id: uuid(), routineID: uuid(), revision: 0, name: 'Empty workout',
        createdAt: new Date().toISOString(), categoryID: null, exercises: [], groups: [] }));
    },
    schedule(routineID, date) {
      return save(data => {
        const routine = data.routines.find(item => item.id === routineID);
        if (!routine || !isDay(date)) throw new Error('Choose a workout date.');
        if (data.schedule.some(item => item.date === date && item.versionID === newest(routine).id)) return;
        data.schedule.push({ id: uuid(), date, versionID: newest(routine).id });
      });
    },
    changeSchedule(change, today) {
      return save(data => applyScheduleChange(data, change, today));
    },
    saveHistory(draft, now) {
      return save(data => saveHistoryEntry(data, draft, now));
    },
    saveWorkoutEnergy(sessionID, input) {
      return save(data => {
        const session = data.sessions.find(item => item.id === sessionID && item.completedAt && item.results.length);
        if (!session) throw new Error('Choose a finished workout with logged work.');
        if (input != null && !validEnergyInput(input)) throw new Error('Choose an activity and enter minutes greater than 0 and up to 1,440.');
        session.energyInput = input ?? null;
      });
    },
    saveAnalytics(settings) {
      return save(data => { data.analyticsSettings = validateAnalytics(settings); });
    },
    saveScoreWeights(weights) {
      return save(data => { data.scoreWeights = validateScoreWeights(weights); });
    },
    saveGoal(goal) {
      return save(data => { data.goals = withGoal(data.goals ?? [], goal); });
    },
    removeGoal(id) {
      return save(data => { data.goals = (data.goals ?? []).filter(goal => goal.id !== id); });
    },
    startScheduled(id, date, now = new Date()) {
      return save(data => {
        const today = localDayKey(now);
        const entry = scheduleEntry(data, id, date ?? data.schedule.find(item => item.id === id)?.date, today);
        if (entry.rotationID && entry.date !== today) throw new Error('Start the rotation on its scheduled date, or move it to today.');
        const version = scheduleVersion(data, entry.versionID);
        if (!version) throw new Error('Scheduled routine not found.');
        addSession(data, version, null, entry.id, null, now);
      });
    },
    repeat(sessionID) {
      return save(data => {
        const session = data.sessions.find(item => item.id === sessionID && item.completedAt);
        if (!session) throw new Error('Choose a completed workout to repeat.');
        addSession(data, sessionPlan(session), sessionID, null, session);
      });
    },
    editSession(sessionID, draft, unit) {
      return save(data => {
        const session = active(data, sessionID);
        const prior = sessionPlan(session);
        const plan = validatedPlan(draft, unit, true);
        if (session.results.some(result => variantKey(prior.exercises.find(row => row.id === result.exerciseID)) !==
          variantKey(plan.exercises.find(row => row.id === result.exerciseID)))) {
          throw new Error('Keep the exercise and measurement for sets already logged in this workout.');
        }
        session.log ??= workoutLog(session);
        rememberScoreSlots(session);
        session.override = { ...prior, ...plan, categoryID: prior.categoryID };
        reconcileLog(session, prior, session.override);
        captureForecasts(data, session, new Date());
      });
    },
    prepare(sessionID) {
      return save(data => {
        const session = active(data, sessionID);
        if (!session.log) {
          session.results = session.results.map(result => result.id ? result : { ...result, id: uuid() });
          session.log = workoutLog(session);
        }
        rememberScoreSlots(session);
      });
    },
    logChange(sessionID, change, unit, now) {
      return save(data => {
        const session = active(data, sessionID);
        session.log ??= workoutLog(session);
        rememberScoreSlots(session);
        const performed = new Set([...(session.forecastPerformedSlots ?? []), ...session.results.map(result => result.exerciseID)]);
        applyWorkoutChange(session, change, unit, now);
        session.results.forEach(result => performed.add(result.exerciseID));
        if (performed.size) session.forecastPerformedSlots = [...performed];
        if (['addExercise', 'moveExercise', 'removeExercise', 'skipSet', 'moveSet', 'removeSet', 'restoreSet', 'skipExercise', 'restoreExercise', 'undoLast'].includes(change.action)) {
          captureForecasts(data, session, now ? new Date(now) : new Date());
        }
      });
    },
    updateRoutine(sessionID) {
      return save(data => {
        const session = active(data, sessionID);
        const routine = data.routines.find(item => item.id === sessionPlan(session).routineID);
        if (!routine) throw new Error('This workout has no linked routine.');
        const current = newest(routine);
        if (current.id !== (session.routineBaseID ?? session.snapshot.id)) throw new Error('A newer routine version exists. Open Routines to edit it directly.');
        const proposal = routineFromLog(session);
        if (JSON.stringify([current.exercises, current.groups]) === JSON.stringify([proposal.exercises, proposal.groups])) return;
        const version = { ...current, ...proposal, id: uuid(), revision: current.revision + 1, createdAt: new Date().toISOString() };
        routine.versions.push(version);
        session.routineBaseID = version.id;
      });
    },
    finish(sessionID, early = false, now = new Date()) {
      return save(data => {
        const session = active(data, sessionID);
        session.endedEarly = early || session.log?.exercises.some(exercise => exercise.sets.some(set => set.status === 'pending')) || false;
        session.completedAt = now.toISOString();
        session.forecastEvidenceAt = session.completedAt;
        session.finishedLocalDate = localDayKey(now, session.timeZone);
        if (session.log) Object.assign(session.log, { undo: null, rest: null });
      });
    },
  };
}

function progressionSlot(data, routineID, versionID, rowID) {
  const routine = data.routines.find(item => item.id === routineID);
  const version = routine?.versions.find(item => item.id === versionID);
  const row = version?.exercises.find(item => item.id === rowID);
  if (version?.id !== versionID || !row) throw new Error('This routine changed. Reopen the progression review.');
  return { routine, version, row };
}
