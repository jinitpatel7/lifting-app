import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { goalProgress, projectDate, validateGoals, weeklyGoal, withGoal } from './goals.js';
import { repMax, repTable, warmupSets } from './lifting-tools.js';
import { makeBackup, validateBackup } from './portability.js';
import { createRoutineStore } from './routines.js';
import { createSampleProfile, memoryStorage } from './sample-profile.js';
import { offsetDay } from './schedule.js';
import { activityDays, effortDistribution, movementBalance, muscleSets, recordTimeline, repDistribution, strengthSeries, trainingFacts, weeklySeries, weeklyStreak } from './stats.js';
import { localDayKey } from './storage.js';
import { workoutScore } from './workout-score.js';

const facts = dates => dates.map(date => ({ date, sets: [{}], volume: 100, minutes: 60 }));

test('a weekly streak survives rest days and an unfinished week, and ends at a missed week', () => {
  // Mondays: Nov 23, Nov 30, Dec 7, Dec 14, Dec 21 of 2026.
  const log = facts(['2026-11-23', '2026-11-24', '2026-12-07', '2026-12-11', '2026-12-14', '2026-12-20', '2026-12-21']);
  assert.deepEqual(weeklyStreak(log, 2, '2026-12-22'), { current: 2, longest: 2, thisWeek: 1, goal: 2 });
  assert.equal(weeklyStreak([...log, ...facts(['2026-12-22'])], 2, '2026-12-22').current, 3);
  assert.equal(weeklyStreak(log, 3, '2026-12-22').current, 0);
  assert.equal(weeklyStreak([], 3, '2026-12-22').current, 0);
});

test('weekly buckets follow the chosen week start and exclude sessions outside the range', () => {
  const log = facts(['2026-12-01', '2026-12-13', '2026-12-14']);
  assert.deepEqual(weeklySeries(log, 2, '2026-12-16').map(week => [week.start, week.workouts]), [['2026-12-07', 1], ['2026-12-14', 1]]);
  assert.deepEqual(weeklySeries(log, 1, '2026-12-16', { weekStart: 0 }).map(week => [week.start, week.workouts]), [['2026-12-13', 2]]);
  const days = activityDays(log, '2026-12-16', undefined, 2);
  assert.equal(days.length, 14);
  assert.equal(days.filter(day => day.trained).length, 2);
  assert.ok(days.at(-1).future);
});

test('working facts skip warm-ups, count both roles once, and keep first results as a baseline', () => {
  const row = { id: 'a', exercise: { id: 'press', name: 'Press', equipment: 'barbell', primary: ['chest'], secondary: ['chest', 'triceps'], pattern: 'horizontalPush' },
    counting: 'total', basis: 'total', measurement: 'weight', equipmentLabel: '', warm: [{ sets: 1 }], work: [{ sets: 2 }] };
  const done = (date, load) => ({ id: 's' + date, localDate: date, startedAt: date + 'T10:00:00Z', completedAt: date + 'T11:00:00Z',
    snapshot: { id: 'v', routineID: 'r', name: 'Push', revision: 1, exercises: [row], groups: [] },
    results: [{ id: 'w' + date, exerciseID: 'a', purpose: 'warm-up', amount: { kind: 'weight', value: 200 }, reps: 5 },
      { id: 'x' + date, exerciseID: 'a', purpose: 'working', amount: { kind: 'weight', value: load }, reps: 5, rpe: 8 }] });
  const data = { sessions: [done('2026-12-01', 100), done('2026-12-08', 95), done('2026-12-15', 105)], schedule: [], routines: [] };
  const log = trainingFacts(data);
  assert.deepEqual(log.map(item => item.volume), [500, 475, 525]);
  assert.deepEqual(muscleSets(log), [{ muscle: 'chest', direct: 3, indirect: 0 }, { muscle: 'triceps', direct: 0, indirect: 3 }]);
  assert.equal(movementBalance(log).push, 3);
  assert.equal(repDistribution(log).find(band => band.label === '4–6').count, 3);
  assert.equal(effortDistribution(log).find(band => band.label === '2').count, 3);
  const records = recordTimeline(data);
  assert.equal(records.length, 1);
  assert.equal(records[0].date, '2026-12-15');
  assert.equal(strengthSeries(data)[0].points.length, 3);
});

test('goals keep one entry per subject, validate targets, and report direction-aware progress', () => {
  const store = createRoutineStore(memoryStorage());
  store.saveGoal({ id: 'one', kind: 'weekly', target: 3 });
  assert.equal(weeklyGoal(store.saveGoal({ id: 'two', kind: 'weekly', target: 5 })), 5);
  assert.equal(store.load().goals.length, 1);
  assert.throws(() => store.saveGoal({ id: 'x', kind: 'weekly', target: 0 }), /1 to 14/);
  assert.throws(() => withGoal([], { id: 'x', kind: 'strength', target: 100 }), /exercise/);
  assert.throws(() => validateGoals([{ id: 'x', kind: 'constructor', target: 2 }]));
  const context = weights => ({ lifts: [], weights: weights.map((value, index) => ({ date: offsetDay('2026-12-01', index * 7), value })), streak: { thisWeek: 0 } });
  const cut = { id: 'c', kind: 'bodyweight', target: 80, start: 90 };
  assert.equal(goalProgress(cut, context([90, 85]), '2026-12-20').fraction, 0.5);
  assert.equal(goalProgress(cut, context([90, 79]), '2026-12-20').done, true);
  assert.equal(store.removeGoal('one').goals.length, 0);
});

test('projections need enough evidence moving toward the target', () => {
  const line = step => Array.from({ length: 5 }, (_, index) => ({ date: offsetDay('2026-11-01', index * 7), value: 100 + index * step }));
  assert.equal(projectDate(line(1), 106, '2026-11-29'), '2026-12-13');
  assert.equal(projectDate(line(-1), 106, '2026-11-29'), null);
  assert.equal(projectDate(line(0), 106, '2026-11-29'), null);
  assert.equal(projectDate(line(1).slice(0, 3), 106, '2026-11-29'), null);
});

test('rep maximums use the progress formula and warm-ups stay loadable below the working weight', () => {
  assert.equal(repMax(100, 1), 100);
  assert.equal(Math.round(repMax(100, 6)), 120);
  assert.equal(repMax(100, 11), null);
  assert.equal(repTable(120)[5].load, 100);
  const sets = warmupSets(100, 20, [{ weight: 20, count: 2 }, { weight: 10, count: 1 }, { weight: 5, count: 1 }, { weight: 2.5, count: 1 }]);
  assert.deepEqual(sets.map(set => set.load), [20, 40, 55, 70, 85]);
  for (const set of sets) assert.equal(20 + 2 * set.plates.reduce((sum, plate) => sum + plate, 0), set.load);
  assert.deepEqual(warmupSets(20, 20, []), []);
});

test('the sample profile is complete, scored, valid as a backup, and separate from personal storage', () => {
  const catalog = JSON.parse(readFileSync(new URL('../ios/Setline/Resources/ExerciseCatalog.json', import.meta.url)));
  const now = new Date(2026, 11, 24, 6);
  const { routines, browser } = createSampleProfile(catalog, now);
  const plans = routines.load();
  assert.ok(plans.sessions.length > 90);
  assert.ok(plans.sessions.every(session => session.localDate < localDayKey(now)));
  assert.equal(workoutScore(plans.sessions.at(-1)).status, 'available');
  assert.ok(recordTimeline(plans).length > 10);
  const backup = makeBackup({ plans, weights: browser.loadUser(), library: { custom: [], preferences: {} }, preferences: { appearance: 'dark', opaque: false, unit: 'kg' }, photos: [] });
  assert.equal(validateBackup(backup).plans.goals.length, 4);
  assert.equal(makeBackup({ ...backup.payload }, { bodyweight: false }).payload.plans.goals.some(goal => goal.kind === 'bodyweight'), false);
  backup.payload.plans.goals[0].target = -1;
  assert.throws(() => validateBackup(backup), /1 to 14/);
});

test('logger suggestions, rounding, balance and per-lift history read the saved results', async () => {
  const { shownMass, kilogramsPerPound } = await import('./storage.js');
  const { suggestedSets } = await import('./progression-ui.js');
  const { areaBalance, liftChanges, muscleWeeks, setPairs } = await import('./stats.js');
  const { variantKey } = await import('./workout-log.js');
  assert.deepEqual([shownMass(102.5, 'lb'), shownMass(61.25, 'kg'), shownMass(30, 'lb'), shownMass(225 * kilogramsPerPound, 'lb')], [226, 61.25, 66.1, 225]);

  const block = (sets, minimum, value) => ({ sets, reps: { minimum, maximum: 8 }, target: { kind: 'weight', value } });
  const row = { work: [block(3, 6, 100), block(1, 8, 80)] };
  assert.equal(suggestedSets(row, { changes: [] }).length, 4);
  assert.deepEqual(suggestedSets(row, { changes: [{ index: 0, prescription: block(1, 7, 100), replacement: [block(1, 7, 100), block(2, 6, 100)] }] }).map(plan => plan.reps.minimum), [7, 6, 6, 8]);
  assert.equal(suggestedSets(row, { changes: [{ index: 1, prescription: block(0, 8, 80), replacement: [] }] }).length, 3);

  const bench = { id: 'bench', exercise: { id: 'bench', name: 'Bench', equipment: 'barbell' }, measurement: 'weight', equipmentLabel: '', basis: 'total', counting: 'total', warm: [], work: [] };
  const log = (id, day, sets) => ({ id, localDate: day, startedAt: day + 'T10:00:00Z', completedAt: day + 'T11:00:00Z', snapshot: { exercises: [bench], groups: [] },
    results: sets.map(([value, reps], index) => ({ id: id + index, exerciseID: 'bench', purpose: 'working', reps, amount: { kind: 'weight', value } })) });
  const first = log('a', '2026-11-02', [[100, 5], [100, 5]]), second = log('b', '2026-11-09', [[100, 6], [105, 4]]);
  const sessions = [first, second];
  const [change] = liftChanges(second, sessions);
  assert.deepEqual([change.best.amount.value, change.previous.amount.value, change.date], [105, 100, '2026-11-02']);
  assert.equal(liftChanges(first, sessions)[0].previous, null);
  assert.deepEqual(setPairs({ sessions }, variantKey(bench)).map(pair => [pair.load, pair.reps, pair.count]), [[100, 5, 2], [100, 6, 1], [105, 4, 1]]);

  const facts = [{ date: '2026-11-09', sets: [{ primary: ['lats', 'traps'], secondary: ['biceps'] }] }];
  assert.equal(areaBalance(facts, 2).find(area => area.label === 'Back').value, 0.5);
  assert.deepEqual(muscleWeeks(facts, 2, '2026-11-10', { weekStart: 1 }).at(-1).sets, { lats: 1, traps: 1, biceps: 0.5 });
});

test('a sample workout survives a relaunch, and stale or full sample copies are dropped', async () => {
  const { sampleKeeper } = await import('./sample-profile.js');
  const values = new Map();
  let full = false;
  const backing = { getItem: key => values.get(key) ?? null, removeItem: key => values.delete(key),
    setItem(key, value) { if (full) throw new Error('QuotaExceeded'); values.set(key, value); } };
  const key = 'setline-personal-routines-v1';
  const create = sessions => () => { const memory = memoryStorage(); memory.setItem(key, JSON.stringify({ sessions })); return memory; };
  const open = sessions => sampleKeeper(backing).open(create(sessions), '2026-12-25');
  const read = storage => JSON.parse(storage.getItem(key)).sessions.map(item => item.id);

  values.set(key, 'personal');
  const first = sampleKeeper(backing).open(create([{ id: 'a', completedAt: 'x' }]), '2026-12-24');
  assert.equal(sampleKeeper(backing).wasOn(), true);
  first.setItem(key, JSON.stringify({ sessions: [{ id: 'live' }] }));
  assert.deepEqual(read(open([])), ['live'], 'an unfinished workout outlives the day');
  first.setItem(key, JSON.stringify({ sessions: [{ id: 'live', completedAt: 'x' }] }));
  assert.deepEqual(read(open([{ id: 'fresh' }])), ['fresh'], 'a finished one is replaced on a new day');
  sampleKeeper(backing).leave(true);
  assert.deepEqual([sampleKeeper(backing).wasOn(), read(open([]))], [false, ['fresh']]);
  full = true;
  const live = open([]);
  live.setItem(key, JSON.stringify({ sessions: [] }));
  assert.deepEqual([...values], [[key, 'personal']], 'personal data is untouched');
  full = false;
  sampleKeeper(backing).leave(false);
  assert.equal(sampleKeeper(backing).wasOn(), false);
});
