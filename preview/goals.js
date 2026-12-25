import { dayDistance, offsetDay } from './schedule.js';
import { defaultWeeklyGoal } from './stats.js';

export const goalKinds = { weekly: 'Workouts per week', strength: 'Estimated 1RM', bodyweight: 'Bodyweight' };
const identifier = value => typeof value === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(value);

export function validateGoals(goals) {
  if (!Array.isArray(goals) || goals.length > 50) throw new Error('Goals are invalid.');
  const ids = new Set(), subjects = new Set();
  for (const goal of goals) {
    if (!goal || !identifier(goal.id) || ids.has(goal.id) || !Object.hasOwn(goalKinds, goal.kind)) throw new Error('A goal has an invalid or repeated identity.');
    ids.add(goal.id);
    if (goal.kind === 'weekly' ? !Number.isInteger(goal.target) || goal.target < 1 || goal.target > 14 :
      !Number.isFinite(goal.target) || goal.target <= 0 || goal.target > 2000) {
      throw new Error(goal.kind === 'weekly' ? 'Enter 1 to 14 workouts per week.' : 'Enter a target weight greater than zero.');
    }
    if (goal.kind === 'strength' && (!identifier(goal.exerciseID) || typeof goal.name !== 'string' || !goal.name.trim() || goal.name.length > 240)) throw new Error('Choose an exercise for this goal.');
    if (goal.start != null && !(Number.isFinite(goal.start) && goal.start > 0)) throw new Error('A goal has an invalid starting value.');
    const subject = goal.kind + ':' + (goal.exerciseID ?? '');
    if (subjects.has(subject)) throw new Error('Keep one goal for each lift, one for bodyweight, and one for weekly workouts.');
    subjects.add(subject);
  }
  return goals;
}

export const weeklyGoal = data => data.goals?.find(goal => goal.kind === 'weekly')?.target ?? defaultWeeklyGoal;

export function withGoal(goals, goal) {
  const same = item => item.kind === goal.kind && (item.exerciseID ?? '') === (goal.exerciseID ?? '');
  const prior = goals.find(same);
  const next = { ...goal, id: prior?.id ?? goal.id };
  return validateGoals(prior ? goals.map(item => same(item) ? next : item) : [...goals, next]);
}

// Straight-line trend over the latest 90 days. It stays silent when evidence is short, flat, or moving away.
export function projectDate(points, target, today) {
  const recent = points.filter(point => point.date <= today && dayDistance(point.date, today) <= 90);
  if (recent.length < 4 || dayDistance(recent[0].date, recent.at(-1).date) < 21) return null;
  const xs = recent.map(point => dayDistance(today, point.date));
  const mean = values => values.reduce((sum, value) => sum + value, 0) / values.length;
  const mx = mean(xs), my = mean(recent.map(point => point.value));
  const slope = recent.reduce((sum, point, index) => sum + (xs[index] - mx) * (point.value - my), 0) /
    xs.reduce((sum, x) => sum + (x - mx) ** 2, 0);
  const now = my - slope * mx;
  const days = (target - now) / slope;
  return Number.isFinite(days) && days > 0 && days <= 365 ? offsetDay(today, Math.ceil(days)) : null;
}

export function goalProgress(goal, { lifts, weights, streak }, today) {
  if (goal.kind === 'weekly') {
    return { current: streak.thisWeek, fraction: Math.min(1, streak.thisWeek / goal.target), done: streak.thisWeek >= goal.target, projected: null };
  }
  const points = goal.kind === 'strength' ? lifts.find(lift => lift.id === goal.exerciseID)?.points ?? [] : weights;
  if (!points.length) return { current: null, fraction: 0, done: false, projected: null };
  const current = goal.kind === 'strength' ? Math.max(...points.map(point => point.value)) : points.at(-1).value;
  const start = goal.start ?? points[0].value;
  const done = goal.target >= start ? current >= goal.target - 1e-6 : current <= goal.target + 1e-6;
  const span = goal.target - start;
  return { current, start, done, fraction: done ? 1 : span ? Math.max(0, Math.min(1, (current - start) / span)) : 0,
    projected: done ? null : projectDate(points, goal.target, today) };
}
