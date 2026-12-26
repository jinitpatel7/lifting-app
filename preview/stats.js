import { estimatedMax, exerciseAnalytics, loggedPurpose } from './analytics.js';
import { dayOf, equipmentName, historyFilter, historyVariantKey, isStation, matchesHistoryRow, setVolume } from './history.js';
import { dayDistance, offsetDay, scheduleWindow, weekdayOf } from './schedule.js';
import { sessionPlan } from './workout-log.js';
import { workoutTimes } from './workout-tools.js';

export const defaultWeeklyGoal = 3;
export const weekStart = (date, settings) => scheduleWindow(date, { ...settings, mode: 'week' })[0];

const patternGroups = { horizontalPush: 'push', verticalPush: 'push', elbowExtension: 'push', chestFly: 'push', shoulderRaise: 'push',
  horizontalPull: 'pull', verticalPull: 'pull', elbowFlexion: 'pull', shrug: 'pull',
  squat: 'legs', hinge: 'legs', lunge: 'legs', kneeFlexion: 'legs', kneeExtension: 'legs', ankleExtension: 'legs', hipSide: 'legs' };
export const movementGroups = { push: 'Push', pull: 'Pull', legs: 'Legs', other: 'Core and other' };
export const repBands = [['1–3', 1, 3], ['4–6', 4, 6], ['7–9', 7, 9], ['10–12', 10, 12], ['13–15', 13, 15], ['16+', 16, Infinity]];
export const effortBands = [['0', 0, 0.99], ['1', 1, 1.99], ['2', 2, 2.99], ['3', 3, 3.99], ['4+', 4, Infinity]];

// One pass over finished sessions. Everything below reads these facts.
export function trainingFacts(data, lookup = () => null, filter = {}) {
  return historyFilter(data.sessions, filter).filter(session => session.completedAt && session.results.length).map(session => {
    const sets = [];
    for (const row of sessionPlan(session).exercises.filter(row => matchesHistoryRow(row, filter))) {
      const known = lookup(row.exercise.id);
      const profile = row.exercise.primary ? row.exercise : known;
      const primary = [...new Set(profile?.primary ?? [])];
      const secondary = [...new Set(profile?.secondary ?? [])].filter(muscle => !primary.includes(muscle));
      session.results.filter(set => set.exerciseID === row.id).forEach((set, index) => {
        if (loggedPurpose(session, row, set, index) !== 'working') return;
        sets.push({ exerciseID: row.exercise.id, name: row.exercise.name, primary, secondary,
          group: patternGroups[known?.pattern ?? row.exercise.pattern] ?? 'other',
          reps: set.reps == null ? null : Math.max(set.reps, set.rightReps ?? 0),
          rir: set.failure ? 0 : set.rir ?? (set.rpe == null ? null : 10 - set.rpe),
          volume: isStation(row) ? null : setVolume(set, row), estimate: estimatedMax(row, set, 'working') });
      });
    }
    const minutes = session.durationKnown === false ? null : workoutTimes(session, session.completedAt).active / 60;
    return { id: session.id, date: dayOf(session), name: sessionPlan(session).name, minutes, sets,
      volume: sets.reduce((sum, set) => sum + (set.volume ?? 0), 0) };
  }).sort((a, b) => a.date.localeCompare(b.date));
}

export function weeklySeries(facts, count, today, settings) {
  const last = weekStart(today, settings);
  const weeks = Array.from({ length: count }, (_, index) =>
    ({ start: offsetDay(last, (index - count + 1) * 7), workouts: 0, sets: 0, volume: 0, minutes: 0 }));
  for (const session of facts) {
    const week = weeks[Math.floor(dayDistance(weeks[0].start, session.date) / 7)];
    if (!week || session.date < weeks[0].start) continue;
    week.workouts++;
    week.sets += session.sets.length;
    week.volume += session.volume;
    week.minutes += session.minutes ?? 0;
  }
  return weeks;
}

// Consecutive weeks that met the goal. The current week adds to a streak once met and never breaks it.
export function weeklyStreak(facts, goal, today, settings) {
  const current = weekStart(today, settings);
  if (!facts.length || !(goal > 0)) return { current: 0, longest: 0, thisWeek: 0, goal };
  const count = Math.max(1, dayDistance(weekStart(facts[0].date, settings), current) / 7 + 1);
  const weeks = weeklySeries(facts, count, today, settings);
  const met = weeks.map(week => week.workouts >= goal);
  let longest = 0, run = 0;
  for (const hit of met) { run = hit ? run + 1 : 0; longest = Math.max(longest, run); }
  let index = met.length - 1, streak = 0;
  if (!met[index]) index--;
  while (index >= 0 && met[index]) { streak++; index--; }
  return { current: streak, longest, thisWeek: weeks.at(-1).workouts, goal };
}

export function activityDays(facts, today, settings, weeks = 53) {
  const first = offsetDay(weekStart(today, settings), (1 - weeks) * 7);
  const counts = new Map();
  for (const { date, sets } of facts) counts.set(date, (counts.get(date) ?? 0) + sets.length);
  return Array.from({ length: weeks * 7 }, (_, index) => {
    const date = offsetDay(first, index);
    const sets = counts.get(date) ?? 0;
    return { date, sets, trained: counts.has(date), future: date > today, level: !counts.has(date) ? 0 : sets < 8 ? 1 : sets < 14 ? 2 : sets < 20 ? 3 : 4 };
  });
}

export function muscleSets(facts) {
  const result = new Map();
  const add = (muscle, role) => {
    const entry = result.get(muscle) ?? { direct: 0, indirect: 0 };
    entry[role]++;
    result.set(muscle, entry);
  };
  for (const { sets } of facts) for (const set of sets) {
    set.primary.forEach(muscle => add(muscle, 'direct'));
    set.secondary.forEach(muscle => add(muscle, 'indirect'));
  }
  return [...result].map(([muscle, counts]) => ({ muscle, ...counts })).sort((a, b) => b.direct - a.direct || b.indirect - a.indirect);
}

export function movementBalance(facts) {
  const totals = { push: 0, pull: 0, legs: 0, other: 0 };
  for (const { sets } of facts) for (const set of sets) totals[set.group]++;
  return totals;
}

const banded = (values, bands) => bands.map(([label, low, high]) => ({ label, count: values.filter(value => value >= low && value <= high).length }));
export const repDistribution = facts => banded(facts.flatMap(({ sets }) => sets.map(set => set.reps)).filter(reps => reps > 0), repBands);
export const effortDistribution = facts => banded(facts.flatMap(({ sets }) => sets.map(set => set.rir)).filter(rir => rir != null), effortBands);
export function weekdayDistribution(facts, start = 1) {
  const counts = Array(7).fill(0);
  for (const { date } of facts) counts[weekdayOf(date)]++;
  return Array.from({ length: 7 }, (_, index) => ({ weekday: (start + index) % 7, count: counts[(start + index) % 7] }));
}

// Best values by exercise setup, in date order. The first observation is a baseline, not a record.
export function recordTimeline(data, filter = {}) {
  const records = [];
  for (const series of exerciseAnalytics(data, filter)) {
    if (series.row.measurement === 'assistance') continue;
    const metric = ['estimate', 'load', 'duration', 'distance', 'reps'].find(key => series.points.some(point => point.values[key] != null));
    if (!metric) continue;
    let best = null;
    for (const point of series.points) {
      const value = point.values[metric];
      if (value == null) continue;
      if (best != null && value > best + 1e-6) {
        records.push({ date: point.date, exerciseID: series.row.exercise.id, name: series.row.exercise.name,
          equipment: equipmentName(series.row), metric, value, previous: best });
      }
      best = Math.max(best ?? value, value);
    }
  }
  return records.sort((a, b) => b.date.localeCompare(a.date) || a.name.localeCompare(b.name));
}

export function strengthSeries(data, filter = {}) {
  const lifts = new Map();
  for (const series of exerciseAnalytics(data, filter)) {
    const points = series.points.filter(point => point.values.estimate != null).map(point => ({ date: point.date, value: point.values.estimate }));
    if (!points.length) continue;
    const id = series.row.exercise.id;
    const lift = lifts.get(id) ?? { id, name: series.row.exercise.name, points: [] };
    lift.points.push(...points);
    lifts.set(id, lift);
  }
  return [...lifts.values()].map(lift => {
    const daily = new Map();
    for (const { date, value } of lift.points) daily.set(date, Math.max(daily.get(date) ?? value, value));
    return { ...lift, points: [...daily].map(([date, value]) => ({ date, value })).sort((a, b) => a.date.localeCompare(b.date)) };
  }).sort((a, b) => b.points.length - a.points.length || a.name.localeCompare(b.name));
}

export const muscleAreas = { Chest: ['chest'], Back: ['lats', 'traps', 'lowerBack'], Shoulders: ['shoulders'], Arms: ['biceps', 'triceps', 'forearms'],
  Legs: ['quads', 'hamstrings', 'glutes', 'calves', 'shins', 'adductors'], Core: ['core'] };

// Direct sets a week by body area. A set counts once per area even when it lists two muscles there.
export function areaBalance(facts, weeks) {
  return Object.entries(muscleAreas).map(([label, muscles]) => ({ label,
    value: facts.reduce((sum, { sets }) => sum + sets.filter(set => set.primary.some(muscle => muscles.includes(muscle))).length, 0) / weeks }));
}

// Weekly sets per muscle, secondary work at half weight, for the body map replay.
export function muscleWeeks(facts, count, today, settings) {
  const weeks = weeklySeries([], count, today, settings).map(({ start }) => ({ start, sets: {} }));
  for (const { date, sets } of facts) {
    const week = date >= weeks[0].start && weeks[Math.floor(dayDistance(weeks[0].start, date) / 7)];
    if (!week) continue;
    for (const set of sets) {
      for (const muscle of set.primary) week.sets[muscle] = (week.sets[muscle] ?? 0) + 1;
      for (const muscle of set.secondary) week.sets[muscle] = (week.sets[muscle] ?? 0) + 0.5;
    }
  }
  return weeks;
}

// Load and rep pairs for one exercise setup, with how often each happened.
export function setPairs(data, key, from = '') {
  const pairs = new Map();
  for (const session of data.sessions) {
    if (!session.completedAt || dayOf(session) < from) continue;
    for (const row of sessionPlan(session).exercises.filter(item => historyVariantKey(item, session.id) === key)) {
      session.results.filter(set => set.exerciseID === row.id).forEach((set, index) => {
        if (loggedPurpose(session, row, set, index) !== 'working' || !['weight', 'added'].includes(set.amount?.kind) || !(set.reps > 0)) return;
        const id = set.amount.value.toFixed(2) + 'x' + set.reps, pair = pairs.get(id) ?? { load: set.amount.value, reps: set.reps, count: 0, last: '' };
        pair.count++;
        if (dayOf(session) > pair.last) pair.last = dayOf(session);
        pairs.set(id, pair);
      });
    }
  }
  return [...pairs.values()].sort((a, b) => a.load - b.load || a.reps - b.reps);
}

const topSet = sets => sets.reduce((best, set) => !best || (set.amount?.value ?? 0) > (best.amount?.value ?? 0) + 1e-6 ||
  (Math.abs((set.amount?.value ?? 0) - (best.amount?.value ?? 0)) < 1e-6 && (set.reps ?? 0) > (best.reps ?? 0)) ? set : best, null);

// The heaviest working set of each lift beside the same lift last time.
export function liftChanges(session, sessions) {
  const working = (item, row) => item.results.filter(set => set.exerciseID === row.id).filter((set, index) => loggedPurpose(item, row, set, index) === 'working');
  const older = sessions.filter(item => item.completedAt && item.id !== session.id && item.startedAt < session.startedAt).sort((a, b) => b.startedAt.localeCompare(a.startedAt));
  return sessionPlan(session).exercises.flatMap(row => {
    const best = topSet(working(session, row));
    if (!best) return [];
    const key = historyVariantKey(row, session.id);
    for (const item of older) {
      const match = sessionPlan(item).exercises.find(other => historyVariantKey(other, item.id) === key && working(item, other).length);
      if (match) return [{ row, best, previous: topSet(working(item, match)), date: dayOf(item) }];
    }
    return [{ row, best, previous: null }];
  });
}
