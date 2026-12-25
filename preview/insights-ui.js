import { escapeHTML as html, muscleNames } from './exercises.js';
import { columnChart, compact, gauge, goalPips, heatmap, lineChart, radar, rowChart } from './charts.js';
import { renderReplay } from './muscle-map.js';
import { workoutScore } from './workout-score.js';
import { dayOf } from './history.js';
import { goalKinds, goalProgress, weeklyGoal } from './goals.js';
import { bodyweightTrend } from './bodyweight.js';
import { offsetDay, weekdays } from './schedule.js';
import { kilogramsPerPound, shownMass } from './storage.js';
import { activityDays, areaBalance, effortDistribution, movementBalance, movementGroups, muscleSets, muscleWeeks, recordTimeline, repDistribution, strengthSeries,
  trainingFacts, weekStart, weekdayDistribution, weeklySeries, weeklyStreak } from './stats.js';

const mass = (kg, unit) => unit === 'lb' ? kg / kilogramsPerPound : kg;
const number = (value, digits = 0) => new Intl.NumberFormat('en-US', { maximumFractionDigits: digits }).format(value);
export const load = (kg, unit) => `${shownMass(kg, unit)} ${unit}`;
const plural = (count, word) => `${number(count)} ${word}${count === 1 ? '' : 's'}`;
const button = (label, action, value = '', style = 'secondary', extra = '') => `<button type="button" class="${style}" data-action="${action}" data-value="${html(value)}" ${extra}>${html(label)}</button>`;
const recordValue = (record, value, unit) => ({ estimate: () => load(value, unit), load: () => load(value, unit),
  duration: () => number(value) + ' s', distance: () => number(value) + ' m', reps: () => plural(value, 'rep') })[record.metric]();
const recordKind = { estimate: 'Estimated 1RM', load: 'Heaviest load', duration: 'Longest total time', distance: 'Longest distance', reps: 'Most reps in a day' };

export function summarize(data, user, today, lookup) {
  const facts = trainingFacts(data, lookup);
  return { facts, streak: weeklyStreak(facts, weeklyGoal(data), today, data.scheduleSettings), records: recordTimeline(data), lifts: strengthSeries(data),
    weights: bodyweightTrend(Object.values(user.entries), today).map(entry => ({ date: entry.day, value: entry.smoothed ?? entry.kilograms, raw: entry.kilograms })) };
}

export function weeklyVolume(facts, count, today, settings, unit, short, options = {}) {
  const weeks = weeklySeries(facts, count, today, settings);
  const latest = weeks.at(-1);
  return columnChart({ title: 'Weekly volume', highlight: weeks.length - 1, readout: `This week: ${number(mass(latest.volume, unit))} ${unit}`,
    items: weeks.map(week => ({ label: short(week.start), value: mass(week.volume, unit), tip: `Week of ${short(week.start)}: ${number(mass(week.volume, unit))} ${unit}` })), ...options });
}

export function liftChart(lift, unit, short, options = {}) {
  const latest = lift.points.at(-1), first = lift.points[0];
  const change = latest.value - first.value;
  return lineChart({ title: lift.name, readout: `${load(latest.value, unit)}${lift.points.length > 1 ? ` (${change < 0 ? '−' : '+'}${load(Math.abs(change), unit)})` : ''}`,
    points: lift.points.map(point => ({ date: point.date, label: short(point.date), value: mass(point.value, unit), tip: `${short(point.date)}: ${load(point.value, unit)}` })), ...options });
}

export function recordList(records, unit, short, limit, single = false) {
  return `<ol class="record-list">${records.slice(0, limit).map((record, index) => `<li style="--i:${index}"><time datetime="${record.date}">${short(record.date)}</time><span><strong>${single ? recordKind[record.metric] : html(record.name)}</strong>
    <small>${single ? 'Up' : recordKind[record.metric] + ', up'} from ${recordValue(record, record.previous, unit)}</small></span><b>${recordValue(record, record.value, unit)}</b></li>`).join('')}</ol>`;
}

const emptyState = (title, text, actions = '') => `<section class="surface settings-card empty-state">${gauge(null, 'No data yet')}<h2>${title}</h2><p>${text}</p>${actions ? `<div class="builder-actions">${actions}</div>` : ''}</section>`;
export const noTraining = sampleMode => emptyState('Nothing logged yet', 'Finish a workout and this page fills in by itself.',
  button('Go to routines', 'choose-routine', '', 'primary') + (sampleMode ? '' : button('Explore with sample data', 'sample-mode')));

export function renderOverview(data, filters, weeks, unit, today, lookup, short, sampleMode, anatomy) {
  const all = trainingFacts(data, lookup, filters);
  if (!trainingFacts(data, lookup).length) return noTraining(sampleMode);
  const settings = data.scheduleSettings;
  const first = offsetDay(weekStart(today, settings), (1 - weeks) * 7);
  const before = offsetDay(first, -weeks * 7);
  const facts = all.filter(session => session.date >= first && session.date <= today);
  const prior = all.filter(session => session.date >= before && session.date < first);
  const total = (list, pick) => list.reduce((sum, item) => sum + pick(item), 0);
  const tile = (label, pick, format) => {
    const value = total(facts, pick), old = total(prior, pick), change = old ? Math.round(100 * (value - old) / old) : null;
    return `<div class="reading"><span>${label}</span><strong>${format(value)}</strong><small>${change == null ? 'No earlier period to compare' : change === 0 ? 'Same as previous period' : `${change > 0 ? 'Up' : 'Down'} ${Math.abs(change)}% on previous period`}</small></div>`;
  };
  const range = `<div class="segmented range-picker" role="group" aria-label="Time range">${[[4, '4 weeks'], [12, '12 weeks'], [26, '6 months'], [52, '1 year']].map(([value, label]) =>
    `<button type="button" data-action="insight-range" data-value="${value}" aria-pressed="${weeks === value}">${label}</button>`).join('')}</div>`;
  if (!facts.length) return `${range}<section class="surface settings-card"><h2>No workouts in this range</h2><p class="builder-hint">Pick a longer range or clear the filters.</p></section>`;
  const series = weeklySeries(facts, weeks, today, settings);
  const muscles = muscleSets(facts);
  const balance = movementBalance(facts);
  const allSets = Object.values(balance).reduce((sum, count) => sum + count, 0);
  const reps = repDistribution(facts), effort = effortDistribution(facts);
  const days = weekdayDistribution(facts, settings?.weekStart ?? 1);
  const areas = areaBalance(facts, weeks), areasBefore = areaBalance(prior, weeks);
  const ids = new Map(data.sessions.map(session => [session.id, session]));
  const scores = facts.map(({ id }) => ({ date: dayOf(ids.get(id)), result: workoutScore(ids.get(id), data.scoreWeights) })).filter(item => item.result.status === 'available');
  const timed = facts.filter(session => session.minutes != null);
  const lifts = strengthSeries(data, filters).map(lift => ({ ...lift, points: lift.points.filter(point => point.date >= first) })).filter(lift => lift.points.length > 1).slice(0, 6);
  const busiest = [...days].sort((a, b) => b.count - a.count)[0];
  const common = [...reps].sort((a, b) => b.count - a.count)[0];
  const rated = effort.reduce((sum, band) => sum + band.count, 0);
  const average = timed.length ? total(timed, item => item.minutes) / timed.length : null;
  return `${range}<div class="readings surface">${tile('Workouts', () => 1, number)}${tile('Working sets', item => item.sets.length, number)}
      ${tile(`Volume (${unit})`, item => mass(item.volume, unit), compact)}${tile('Active time', item => (item.minutes ?? 0) / 60, value => number(value, 1) + ' h')}</div>
    <div class="insight-grid">
      <div class="surface wide">${weeklyVolume(facts, weeks, today, settings, unit, short, { level: 2, note: 'Weight times reps. Machine and cable sets are left out because stations differ.' })}</div>
      <div class="surface">${renderReplay(anatomy, muscleWeeks(facts, Math.min(weeks, 26), today, settings), start => 'Week of ' + short(start))}</div>
      <div class="surface">${radar({ title: 'Muscle balance', level: 2, legend: ['This period', 'Previous'], axes: areas.map((area, index) => ({ ...area, previous: areasBefore[index].value })), note: 'Direct sets a week.' })}</div>
      <div class="surface">${columnChart({ title: 'Weekly working sets', level: 2, highlight: weeks - 1, readout: `${number(allSets / weeks, 1)} a week on average`,
        items: series.map(week => ({ label: short(week.start), value: week.sets, tip: `Week of ${short(week.start)}: ${plural(week.sets, 'set')}` })) })}</div>
      <div class="surface">${rowChart({ title: 'Push, pull and legs', level: 2, rows: Object.entries(movementGroups).filter(([key]) => key !== 'other' || balance.other).map(([key, label]) =>
        ({ label, value: balance[key], text: `${Math.round(100 * balance[key] / (allSets || 1))}%` })) })}</div>
      <div class="surface wide">${rowChart({ title: 'Sets by muscle', level: 2, legend: ['Primary', 'Secondary'], rows: muscles.map(row =>
        ({ label: muscleNames[row.muscle] ?? row.muscle, value: row.direct, extra: row.indirect, text: `${row.direct} + ${row.indirect}` })) })}</div>
      ${lifts.length ? `<section class="surface wide lift-multiples"><h2>Estimated 1RM by lift</h2><div>${lifts.map(lift => liftChart(lift, unit, short)).join('')}</div>
        </section>` : ''}
      ${scores.length > 1 ? `<div class="surface wide">${lineChart({ title: 'Workout score', level: 2, readout: `${number(scores.reduce((sum, item) => sum + item.result.score, 0) / scores.length)} on average`,
        points: scores.map(item => ({ date: item.date, label: short(item.date), value: item.result.score, tip: `${short(item.date)}: ${item.result.score} of 100` })) })}</div>` : ''}
      <div class="surface">${columnChart({ title: 'Rep ranges', level: 2, readout: `Most sets: ${common.label} reps`, items: reps.map(band => ({ label: band.label, value: band.count, tip: `${band.label} reps: ${plural(band.count, 'set')}` })) })}</div>
      <div class="surface">${rated ? columnChart({ title: 'Reps in reserve', level: 2, readout: `${plural(rated, 'rated set')}`, items: effort.map(band => ({ label: band.label, value: band.count, tip: `${band.label} in reserve: ${plural(band.count, 'set')}` })) }) :
        '<h2>Reps in reserve</h2><p class="builder-hint">Record RIR or RPE on a set to see how hard you train.</p>'}</div>
      <div class="surface">${columnChart({ title: 'Training days', level: 2, readout: `Most often ${weekdays[busiest.weekday]}`, items: days.map(day => ({ label: weekdays[day.weekday].slice(0, 3), value: day.count, tip: `${weekdays[day.weekday]}: ${plural(day.count, 'workout')}` })) })}</div>
      <div class="surface">${timed.length ? lineChart({ title: 'Session length', level: 2, readout: `${number(average)} min on average`, points: timed.map(item => ({ date: item.date, label: short(item.date), value: item.minutes, tip: `${short(item.date)}: ${number(item.minutes)} min` })) }) :
        '<h2>Session length</h2><p class="builder-hint">Workouts with a recorded duration appear here.</p>'}</div>
    </div>`;
}

export function renderGoal(goal, summary, unit, today, long) {
  const progress = goalProgress(goal, summary, today);
  const show = value => goal.kind === 'weekly' ? number(value) : load(value, unit);
  const name = goal.kind === 'strength' ? goal.name : goalKinds[goal.kind];
  const status = progress.done ? goal.kind === 'weekly' ? 'Done for this week' : 'Goal reached' : progress.current == null ? 'No results logged yet' :
    progress.projected ? `On trend for ${long(progress.projected)}` : goal.kind === 'weekly' ? `${goal.target - progress.current} to go this week` : 'No clear trend toward this yet';
  return `<li class="goal${progress.done ? ' done' : ''}"><div><strong>${html(name)}</strong><small>${goal.kind === 'strength' ? 'Estimated 1RM' : goal.kind === 'weekly' ? 'Sets your streak' : 'Seven-day average'}</small></div>
    <p><b>${progress.current == null ? '––' : show(progress.current)}</b> of ${show(goal.target)}</p>
    <span class="goal-track" role="progressbar" aria-label="${html(name)} progress" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${Math.round(progress.fraction * 100)}"><i style="width:${progress.fraction * 100}%"></i></span>
    <small>${status}</small><div class="builder-actions">${button('Edit', 'goal-edit', goal.id, 'secondary', `aria-label="Edit ${html(name)} goal"`)}${button('Remove', 'goal-remove', goal.id, 'secondary', `aria-label="Remove ${html(name)} goal"`)}</div></li>`;
}

export function renderMilestones(data, summary, unit, today, format, limit) {
  const { facts, streak, records } = summary;
  const goals = data.goals ?? [];
  const short = date => format(date, { month: 'short', day: 'numeric' });
  const long = date => format(date, { month: 'short', day: 'numeric', year: 'numeric' });
  const days = activityDays(facts, today, data.scheduleSettings);
  const trained = days.filter(day => day.trained).length;
  return `<div class="surface">${heatmap(days, { title: 'Training year', readout: `${plural(trained, 'training day')} in the past year`, formatDay: long, formatMonth: date => format(date, { month: 'short' }) })}</div>
    <section class="surface settings-card"><div class="section-top"><h2>Goals</h2>${button('Add goal', 'goal-add', '', 'primary')}</div>
      ${goals.length ? `<ul class="goal-list">${goals.map(goal => renderGoal(goal, summary, unit, today, long)).join('')}</ul>` :
        '<p class="builder-hint">Set a target for a lift, your bodyweight, or workouts per week.</p>'}</section>
    <section class="surface streak-panel"><div><h2>Streak</h2><p class="hero-number"><b>${streak.current}</b> ${streak.current === 1 ? 'week' : 'weeks'}</p></div>
      <div><span>This week</span>${goalPips(streak.thisWeek, streak.goal)}<small>${streak.thisWeek} of ${streak.goal} workouts</small></div>
      <div><span>Longest streak</span><strong>${plural(streak.longest, 'week')}</strong></div>
      <p class="builder-hint">Reach ${plural(streak.goal, 'workout')} in a week to keep it. Rest days never break it.</p></section>
    <section class="surface settings-card"><div class="section-top"><h2>Personal records</h2><span class="meta">${records.length}</span></div>
      ${records.length ? recordList(records, unit, long, limit) + (records.length > limit ? button('Show more records', 'records-more') : '') : '<p class="builder-hint">Your first result on each lift sets a baseline. Beat it and the record lands here.</p>'}</section>`;
}

export function renderGoalForm(goal, exercises, unit) {
  const kind = goal?.kind ?? 'strength';
  const value = !goal ? '' : goal.kind === 'weekly' ? goal.target : Number(mass(goal.target, unit).toFixed(2));
  return `<form id="goal-form" class="stack" data-original="${value}" data-goal="${goal?.id ?? ''}"><label ${goal ? 'hidden' : ''}>Goal type<select name="kind" aria-label="Goal type">${Object.entries({ strength: 'Lift (estimated 1RM)', bodyweight: 'Bodyweight', weekly: 'Workouts per week' }).map(([key, label]) =>
      `<option value="${key}" ${key === kind ? 'selected' : ''}>${label}</option>`).join('')}</select></label>
    <label data-goal-lift ${kind === 'strength' && !goal ? '' : 'hidden'}>Lift<select name="exercise" aria-label="Lift">${exercises.map(item => `<option value="${html(item.id)}" ${item.id === goal?.exerciseID ? 'selected' : ''}>${html(item.name)}</option>`).join('')}</select></label>
    ${goal?.name ? `<p>${html(goal.name)}</p>` : ''}<label><span data-goal-unit>${kind === 'weekly' ? 'Workouts per week' : `Target (${unit})`}</span><input name="target" aria-label="Target" type="number" step="any" min="0" inputmode="decimal" required value="${value}" autofocus></label>
    <p class="entry-error" role="alert" id="goal-error"></p><button class="primary" type="submit">Save goal</button></form>`;
}
