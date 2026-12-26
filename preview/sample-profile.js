import { historyDraft, saveHistoryEntry } from './history.js';
import { blankSet, createRoutineStore, draftExercise } from './routines.js';
import { offsetDay, weekdayOf } from './schedule.js';
import { createBrowserStore, kilogramsPerPound, localDayKey } from './storage.js';

// A made-up lifter for browsing the app. It lives in memory and never touches personal storage.
export function memoryStorage() {
  const values = new Map();
  return { getItem: key => values.get(key) ?? null, setItem: (key, value) => { values.set(key, String(value)); }, removeItem: key => { values.delete(key); } };
}

const plans = [
  ['Upper A', [['Barbell Bench Press', 4, 5, 6, 77.5, 0.95, 180], ['Barbell Row', 4, 6, 8, 65, 0.7, 150], ['Barbell Overhead Press', 3, 6, 8, 42.5, 0.4, 150], ['Cable Lat Pulldown', 3, 8, 10, 55, 0.5, 120], ['Cable Triceps Pushdown', 3, 10, 12, 22.5, 0.25, 90]]],
  ['Lower A', [['Barbell Back Squat', 4, 5, 6, 100, 1.35, 180], ['Barbell Romanian Deadlift', 3, 6, 8, 85, 1.0, 150], ['Seated Leg Curl', 3, 10, 12, 40, 0.4, 90], ['Standing Calf Raise', 3, 12, 15, 50, 0.5, 90]]],
  ['Upper B', [['Barbell Overhead Press', 4, 4, 6, 45, 0.4, 180], ['One-Arm Dumbbell Row', 3, 8, 10, 28, 0.3, 120], ['Dumbbell Bench Press', 3, 8, 10, 26, 0.3, 120], ['Cable Lat Pulldown', 3, 10, 12, 50, 0.5, 90]]],
  ['Lower B', [['Barbell Romanian Deadlift', 4, 5, 7, 92.5, 1.0, 180], ['Barbell Back Squat', 3, 8, 10, 85, 1.1, 150], ['Seated Leg Curl', 3, 12, 15, 35, 0.4, 90], ['Standing Calf Raise', 3, 10, 12, 55, 0.5, 90]]],
];
const weeks = 26;
const offsets = [0, 1, 3, 5];
const missed = new Set(['5:2', '5:3', '11:1', '11:3', '16:2', '16:3']);

const prefix = 'setline-sample:';
const metaKey = prefix + 'meta';
const sampleKeys = ['setline-personal-routines-v1', 'setline-user-weights-v2', 'setline-exercise-library-v1'];

// Keeps the sample profile across visits under its own keys, so a sample workout survives closing the app.
export function sampleKeeper(backing) {
  const read = () => { try { return JSON.parse(backing.getItem(metaKey)); } catch { return null; } };
  const clear = () => { for (const key of [metaKey, ...sampleKeys.map(name => prefix + name)]) try { backing.removeItem(key); } catch { /* Nothing was kept. */ } };
  const mark = (on, day) => { try { backing.setItem(metaKey, JSON.stringify({ on, day })); } catch { clear(); } };
  const wrap = memory => ({ ...memory, setItem(key, value) {
    memory.setItem(key, value);
    // A full browser store drops the sample copy so personal data keeps its room.
    if (read()) try { backing.setItem(prefix + key, value); } catch { clear(); }
  } });
  return {
    wasOn: () => read()?.on === true,
    open(create, day) {
      const memory = memoryStorage(), meta = read();
      try {
        if (meta) for (const key of sampleKeys) { const value = backing.getItem(prefix + key); if (value) memory.setItem(key, value); }
        const kept = JSON.parse(memory.getItem(sampleKeys[0]));
        if (kept && (meta.day === day || kept.sessions.some(session => !session.completedAt))) { mark(true, meta.day); return wrap(memory); }
      } catch { /* A damaged copy is replaced below. */ }
      const fresh = create();
      mark(true, day);
      const storage = wrap(fresh);
      for (const key of sampleKeys) { const value = fresh.getItem(key); if (value) storage.setItem(key, value); }
      return storage;
    },
    // An unfinished sample workout stays for next time. Anything else is dropped.
    leave(active) { const meta = read(); if (active && meta) mark(false, meta.day); else clear(); },
    enter(storage, day) { if (read()) return mark(true, read().day); mark(true, day); for (const key of sampleKeys) { const value = storage.getItem(key); if (value) storage.setItem(key, value); } },
  };
}

export function createSampleProfile(catalog, now = new Date(), unit = 'kg') {
  // Plates come in round numbers of the unit on screen.
  const step = unit === 'lb' ? 5 * kilogramsPerPound : 2.5;
  const storage = memoryStorage();
  const routines = createRoutineStore(storage);
  const browser = createBrowserStore(storage);
  const today = localDayKey(now);
  let seed = 7;
  const random = () => (seed = seed * 16807 % 2147483647) / 2147483647;
  const names = new Map(catalog.map(item => [item.name, item]));
  for (const [name, exercises] of plans) {
    routines.saveRoutine({ routineID: crypto.randomUUID(), expectedVersionID: null, name, categoryID: '', groups: [],
      exercises: exercises.filter(([label]) => names.has(label)).map(([label, sets, low, high, load, gain, rest]) => {
        const row = draftExercise(names.get(label));
        const target = Math.round((load + gain * weeks) / step) * step;
        if (names.get(label).equipment === 'dumbbell') Object.assign(row, { basis: 'perDumbbell' });
        if (['machine', 'cable'].includes(names.get(label).equipment)) row.equipmentLabel = 'Station ' + label.split(' ').at(-1);
        row.work = [{ ...blankSet(), sets: String(sets), minimum: String(low), maximum: String(high), target: String(target), rest: String(rest), effort: 'rir', effortValue: '2' }];
        return row;
      }) }, 'kg');
  }
  const data = routines.load();
  const versions = data.routines.map(routine => routine.versions[0]);
  for (let week = weeks; week >= 1; week--) offsets.forEach((offset, slot) => {
    if (missed.has(week + ':' + slot)) return;
    const day = offsetDay(today, offset - week * 7);
    const version = versions[slot];
    const elapsed = weeks - week;
    const draft = historyDraft(null, version, day, 'kg');
    draft.start = slot % 2 ? '17:30' : '07:15';
    draft.minutes = String(Math.round(50 + random() * 22));
    draft.exercises.forEach((exercise, index) => {
      const [, , low, high, load, gain] = plans[slot][1][index];
      const weight = Math.max(step, Math.round((load + gain * elapsed * (0.9 + random() * 0.2)) / step) * step);
      exercise.sets.forEach((set, position) => {
        const reps = Math.max(low, Math.round(high - position * 0.5 - random() * 1.4));
        set.status = 'completed';
        set.input = { ...set.input, amount: String(weight), reps: String(reps), rir: String(Math.max(0, Math.min(4, Math.round(2.8 - position * 0.6 + random())))) };
      });
    });
    saveHistoryEntry(data, draft, now);
    if (week <= 2) {
      const entry = { id: crypto.randomUUID(), date: day, versionID: version.id };
      data.schedule.push(entry);
      data.sessions.at(-1).scheduleID = entry.id;
    }
  });
  data.weekdayRules = offsets.map((offset, slot) => ({ id: crypto.randomUUID(), weekday: weekdayOf(offsetDay(today, offset)), versionID: versions[slot].id, start: today }));
  data.programBlocks = [{ id: crypto.randomUUID(), name: 'Strength block', first: offsetDay(today, -14), last: offsetDay(today, 27),
    weeks: { 0: { kind: 'training', notes: '' }, 3: { kind: 'progression', notes: '' }, 5: { kind: 'deload', notes: 'Keep load, halve the sets.' } } }];
  data.readiness = [{ id: crypto.randomUUID(), date: today, soreness: 2, sleep: 4, energy: 4, motivation: 5, updatedAt: now.toISOString() }];
  const lift = name => names.get(name);
  data.goals = [{ id: crypto.randomUUID(), kind: 'weekly', target: 4 },
    ...[['Barbell Back Squat', 175, 116], ['Barbell Bench Press', 130, 92]].filter(([name]) => lift(name))
      .map(([name, target, start]) => ({ id: crypto.randomUUID(), kind: 'strength', exerciseID: lift(name).id, name, target, start })),
    { id: crypto.randomUUID(), kind: 'bodyweight', target: 84, start: 79.6 }];
  storage.setItem('setline-personal-routines-v1', JSON.stringify(data));
  const entries = {};
  for (let back = 120; back >= 0; back -= 2) {
    const day = offsetDay(today, -back);
    entries[day] = { id: crypto.randomUUID(), day, kilograms: Math.round((82.4 - back * 0.023 + (random() - 0.5) * 0.9) * 10) / 10, createdAt: now.toISOString(), updatedAt: now.toISOString() };
  }
  storage.setItem('setline-user-weights-v2', JSON.stringify({ schemaVersion: 2, entries }));
  return { storage, routines, browser };
}
