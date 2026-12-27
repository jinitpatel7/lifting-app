import { createBrowserStore, isDay, kilogramsPerPound, localDayKey } from './storage.js';
import { createExerciseStore, escapeHTML, exerciseEditor, readExerciseForm, renderExerciseDetail, renderLibrary,
  renderSearchResults, renderSubstitutions, renderSubstitutionResults } from './exercises.js';
import { miniMap, muscleInvolvement, renderMuscleMap, showReplayWeek } from './muscle-map.js';
import { countUp, wirePlots } from './charts.js';
import { liftChart, recordList, renderGoalForm, renderMilestones, renderOverview, summarize } from './insights-ui.js';
import { recordTimeline, strengthSeries } from './stats.js';
import { renderToday } from './today-ui.js';
import { barResult, defaultTools, renderTools, repMaxResult } from './tools-ui.js';
import { createSampleProfile, sampleKeeper } from './sample-profile.js';
import { blankSet, createRoutineStore, draftExercise, makeDraft, newGroup, newest, reorder, sessionPlan } from './routines.js';
import { exerciseOptions, liftList, renderPersonalRoutines, renderRoutineBuilder, renderVersions } from './routine-ui.js';
import { renderWorkout, updateWorkoutFields, workoutStep } from './workout-ui.js';
import { clockText, restRemaining, workoutTimes } from './workout-tools.js';
import { loadKey, variantKey } from './workout-log.js';
import { offsetDay, recentMuscles, scheduleEntries, scheduleWindow, statusLabels, weekKinds } from './schedule.js';
import { readinessFields, renderMove, renderProgramWeek, renderReadiness, renderSchedulePlanner, rotationSteps, scheduleSummary } from './schedule-ui.js';
import { comparisonScopes, dayOf, historyDraft, newHistorySet, priorComparable, sessionsByDate } from './history.js';
import { calendarMonth, renderComparison, renderFinishSummary, renderHistoryEditor, renderHistoryFilters, renderHistorySessions } from './history-ui.js';
import { readAnalyticsSettings, renderAnalytics } from './analytics-ui.js';
import { programContext } from './analytics.js';
import { renderBodyweight, renderWeightTarget } from './bodyweight-ui.js';
import { createDevicePhotoStore, photoDates, requestDevicePhoto } from './device-photos.js';
import { cancelPhotoPreviews, paintPhotoPreviews, renderManagePhotos, renderPhotoComparison } from './progress-photos-ui.js';
import { readProgressionRule, renderProgressionDetail, renderProgressionList, renderSuggestion, suggestedInput, suggestedSets, updateProgressionFields } from './progression-ui.js';
import { progressionRule, progressionWorkingSets, suggestProgression } from './progression.js';
import { renderForecastEvaluation } from './forecast-ui.js';
import { renderEnergyEditor, renderWeeklyRecap } from './recap-ui.js';
import { weeklyRecap } from './weekly-recap.js';
import { defaultScoreWeights, workoutScore } from './workout-score.js';
import { createProfileStorage } from './portability.js';
import { createPortabilityUI } from './portability-ui.js';

const icons = {
  mark: '<path d="M3 15.5V8.5m4 10v-13m5 11v-9m5 11v-13m4 10v-7M7 12h10"/>',
  today: '<rect x="3" y="4.5" width="18" height="16" rx="3"/><path d="M7.5 3v4m9-4v4M3 9.5h18m-12 5h6m-3-3v6"/>',
  routines: '<path d="m12 3 9 5-9 5-9-5 9-5Zm-9 9 9 5 9-5M3 16l9 5 9-5"/>',
  history: '<path d="M4 4v15a1 1 0 0 0 1 1h15M8 15l4-4 3 2 5-6m-4 0h4v4"/>',
  tools: '<path d="M3 12h18M6 7v10m-3-8v6m15-8v10m3-8v6"/>',
  settings: '<path d="M10 3h4l.7 2.5 2 .9 2.3-1 2 3.4-1.8 1.8v2.8l1.8 1.8-2 3.4-2.3-1-2 .9L14 21h-4l-.7-2.5-2-.9-2.3 1-2-3.4 1.8-1.8v-2.8L3 8.8l2-3.4 2.3 1 2-.9L10 3Z"/><circle cx="12" cy="12" r="3"/>',
  moon: '<path d="M20.5 14A8.7 8.7 0 0 1 10 3.5 8.7 8.7 0 1 0 20.5 14Z"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M4.9 4.9l1.4 1.4m11.4 11.4 1.4 1.4M2 12h2m16 0h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  calendar: '<rect x="3" y="5" width="18" height="16" rx="3"/><path d="M7 3v4m10-4v4M3 10h18"/>',
  clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
  dumbbell: '<rect x="3" y="7" width="4" height="10" rx="1"/><rect x="17" y="7" width="4" height="10" rx="1"/><path d="M7 12h10M1 10v4m22-4v4"/>',
  play: '<path d="m9 5 11 7-11 7V5Z" fill="currentColor" stroke-linejoin="round"/>',
  arrow: '<path d="M4 12h15m-6-6 6 6-6 6"/>',
  chevron: '<path d="m9 6 6 6-6 6"/>',
  down: '<path d="m6 9 6 6 6-6"/>',
  body: '<circle cx="12" cy="4.5" r="2"/><path d="m5 9 7 2 7-2m-7 2v4m0 0-4 6m4-6 4 6"/>',
  scale: '<rect x="4" y="4" width="16" height="16" rx="4"/><path d="M8 10a4 4 0 0 1 8 0m-4 2 1-3"/>',
  plus: '<path d="M5 12h14m-7-7v14"/>',
  pencil: '<path d="m4 16-.5 4.5L8 20 20 8l-4-4L4 16Zm10-10 4 4"/>',
  spark: '<path d="M10 3c.8 4.5 2.5 6.2 7 7-4.5.8-6.2 2.5-7 7-.8-4.5-2.5-6.2-7-7 4.5-.8 6.2-2.5 7-7Zm9 10c.3 2.4 1.1 3.2 3.5 3.5-2.4.3-3.2 1.1-3.5 3.5-.3-2.4-1.1-3.2-3.5-3.5 2.4-.3 3.2-1.1 3.5-3.5Z"/>',
  close: '<path d="m6 6 12 12M18 6 6 18"/>',
  check: '<path d="m5 12 4 4L19 6"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5m0-8h.01"/>',
};

const icon = (name, size = 20) => `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${icons[name]}</svg>`;
const asset = name => `/shared/${name}`;
const main = document.querySelector('#main');
const header = document.querySelector('#topbar');
const dock = document.querySelector('#dock');
const dialog = document.querySelector('#dialog');
const announcement = document.querySelector('#announcement');
const systemDark = matchMedia('(prefers-color-scheme: dark)');
const storage = createProfileStorage(localStorage);
const personal = { browser: createBrowserStore(storage), library: createExerciseStore(storage), routines: createRoutineStore(storage) };
// The active profile. Sample mode swaps all three for stores under separate keys, so nothing there can reach personal data.
let { browser: store, library: exerciseStore, routines: routineStore } = personal;
let sampleProfile = null;
const keeper = sampleKeeper(localStorage);
const photoStore = createDevicePhotoStore(window.indexedDB, storage.photoScope);
const tabs = [
  ['today', 'Today', 'Today / Log'], ['routines', 'Routines', 'Routines'],
  ['history', 'Analytics', 'Analytics / Progress'], ['tools', 'Tools', 'Tools'], ['settings', 'Settings', 'Settings'],
];

function readStorage(load, fallback) {
  try { return load(); }
  catch { return fallback; }
}

const saved = readStorage(store.loadPreferences, {});
const newExerciseQuery = (muscle = '') => ({ name: '', muscle, equipment: '', pattern: '', collection: 'all' });
const state = {
  tab: tabs.some(([id]) => `#${id}` === location.hash) ? location.hash.slice(1) : 'today',
  appearance: saved.appearance ?? 'dark',
  opaque: saved.opaque === true,
  unit: saved.unit === 'lb' ? 'lb' : 'kg',
  user: readStorage(store.loadUser, { entries: {} }),
  sampleMode: false,
  date: localDayKey(), history: 'overview', routineView: 'schedule', insightWeeks: 12, recordLimit: 8, tools: null,
  historyView: { day: localDayKey(), month: localDayKey(), filters: {} },
  analyticsView: { purpose: 'working', settingsOpen: false },
  recapWeek: null,
  libraryOpen: false, exerciseDetail: null, substituteFor: null, availableEquipment: new Set(),
  exerciseQuery: newExerciseQuery(), exercises: readStorage(exerciseStore.load, { custom: [], preferences: {} }),
  muscleRegion: '', muscleView: 'recent', calendarAnchor: null,
  planRecords: readStorage(routineStore.load, { categories: [], routines: [], sessions: [], schedule: [] }),
  builder: null, routineCategory: '',
  photoLinks: [],
};

const boot = document.querySelector('#boot');
let loaded = 0;
async function bundled(name) {
  try {
    const response = await fetch(asset(name));
    return response.ok ? await response.json() : null;
  } catch { return null; }
}
const step = async (label, work) => {
  const result = await work;
  loaded++;
  boot?.style.setProperty('--progress', loaded / 3);
  const status = boot?.querySelector('#boot-status');
  if (status) status.textContent = label;
  return result;
};

const [catalogResource, anatomy, links] = await Promise.all([
  step('Exercises ready', bundled('ExerciseCatalog.json')), step('Muscle map ready', bundled('MuscleRegions.json')),
  step('Your log is ready', photoStore.list().catch(() => [])),
]);
state.photoLinks = links;
const catalog = Array.isArray(catalogResource) ? catalogResource : [];
const libraryItems = () => [...catalog, ...state.exercises.custom];
const libraryExercise = id => libraryItems().find(exercise => exercise.id === id);
const personalRoutine = id => state.planRecords.routines.find(routine => routine.id === id);
const personalSession = id => state.planRecords.sessions.find(session => session.id === id);
const personalVersion = id => state.planRecords.routines.flatMap(routine => routine.versions).find(version => version.id === id);
const scheduledFor = date => scheduleEntries(state.planRecords, [date], today());
const activePersonal = () => state.planRecords.sessions.find(session => !session.completedAt);
let lastLocalDay = localDayKey();

function refreshLocalCalendar() {
  const current = localDayKey();
  if (current === lastLocalDay || dialog.open) return;
  if (!state.calendarAnchor && state.date === lastLocalDay) state.date = current;
  lastLocalDay = current;
  if (state.tab === 'today') render();
}

function savePreferences() {
  const { appearance, opaque, unit } = state;
  try { personal.browser.savePreferences({ appearance, opaque, unit }); }
  catch { announce('Browser storage is unavailable. Changes are available for this visit.'); }
}

function setSampleMode(on) {
  if (on && sampleProfile) keeper.enter(sampleProfile.storage, today());
  else if (on) {
    const kept = keeper.open(() => createSampleProfile(catalog, new Date(), state.unit).storage, today());
    sampleProfile = { storage: kept, routines: createRoutineStore(kept), browser: createBrowserStore(kept), library: createExerciseStore(kept) };
  } else keeper.leave(Boolean(activePersonal()));
  ({ browser: store, library: exerciseStore, routines: routineStore } = on ? sampleProfile : personal);
  state.sampleMode = on;
  state.planRecords = readStorage(routineStore.load, { categories: [], routines: [], sessions: [], schedule: [] });
  state.user = readStorage(store.loadUser, { entries: {} });
  state.exercises = readStorage(exerciseStore.load, { custom: [], preferences: {} });
  Object.assign(state, { date: today(), calendarAnchor: null, builder: null, libraryOpen: false, exerciseDetail: null, substituteFor: null, recapWeek: null,
    routineCategory: '', muscleRegion: '', recordLimit: 8, tools: null, analyticsView: { purpose: 'working', settingsOpen: false },
    historyView: { day: today(), month: today(), filters: {} } });
}

const systemTheme = () => systemDark.matches ? 'dark' : 'light';
const theme = () => state.appearance === 'system' ? systemTheme() : state.appearance;
function applyAppearance() {
  document.documentElement.dataset.theme = theme();
  document.documentElement.dataset.opaque = state.opaque;
  document.querySelector('meta[name="theme-color"]').content = theme() === 'dark' ? '#101512' : '#e6ebe7';
}

const day = key => new Date(`${key}T12:00:00Z`);
const dateLabel = (key, options) => new Intl.DateTimeFormat('en-US', { ...options, timeZone: 'UTC' }).format(day(key));
const shortDate = key => dateLabel(key, { month: 'short', day: 'numeric' });
const longDate = key => dateLabel(key, { weekday: 'long', month: 'long', day: 'numeric' });
const today = () => localDayKey();
const kilogramsPerUnit = () => state.unit === 'lb' ? kilogramsPerPound : 1;
const announce = message => { announcement.textContent = message; };

function renderHeader() {
  const destination = theme() === 'dark' ? 'light' : 'dark';
  header.innerHTML = `
    <div class="topbar-inner">
      <a class="brand" href="#today" aria-label="Biggz home">
        <span class="brand-mark">${icon('mark', 23)}</span>
        <span>Biggz<span class="brand-dot">.</span></span>
      </a>
      <div class="top-actions">
        ${catalog.length ? `<button type="button" class="sample${state.sampleMode ? ' is-on' : ''}" data-action="sample-mode"
          aria-label="${state.sampleMode ? 'Leave sample data' : 'View sample data'}">
          <span></span>${state.sampleMode ? 'Leave sample data' : 'View sample data'}
        </button>` : ''}
        <button type="button" class="icon-button theme-button" data-action="theme"
          aria-label="Switch to ${destination} appearance" title="Switch to ${destination} appearance">
          ${icon(theme() === 'dark' ? 'sun' : 'moon', 19)}
        </button>
      </div>
    </div>`;
}

function sectionTitle(title, subtitle) {
  return `<div class="page-heading">${subtitle ? `<p class="eyebrow">${subtitle}</p>` : ''}<h1>${title}</h1></div>`;
}

function weekView() {
  const settings = state.planRecords.scheduleSettings;
  const week = scheduleWindow(state.calendarAnchor ?? today(), settings);
  const weekEntries = scheduleEntries(state.planRecords, week, today());
  return `<section class="surface week" aria-labelledby="week-title"><div class="section-top"><h2 id="week-title">${shortDate(week[0])} – ${shortDate(week.at(-1))}</h2>
    <div class="schedule-nav"><button type="button" class="secondary" data-action="schedule-calendar" data-value="-7">Previous</button>
    <button type="button" class="secondary" data-action="schedule-calendar" data-value="0">Today</button>
    <button type="button" class="secondary" data-action="schedule-calendar" data-value="7">Next</button></div></div>
    <div class="days">${week.map(date => {
    const entries = weekEntries.filter(item => item.date === date);
    const selected = date === state.date;
    const name = entry => personalVersion(entry.versionID)?.name ?? 'Workout';
    const description = entries.map(entry => statusLabels[entry.status] + ' ' + name(entry)).join(', ') || 'no workout scheduled';
    return `<button class="day${selected ? ' selected' : ''}" type="button" data-action="date" data-value="${date}" aria-pressed="${selected}" ${date === today() ? 'aria-current="date"' : ''}
      aria-label="${escapeHTML(longDate(date) + ', ' + description)}"><span class="day-name">${dateLabel(date, { weekday: 'short' })}</span><span class="day-number">${day(date).getUTCDate()}</span>
      <span class="day-plans">${entries.slice(0, 2).map(entry => `<span class="schedule-${entry.status}"><i></i><b>${escapeHTML(name(entry))}</b></span>`).join('')}</span></button>`;
  }).join('')}</div></section>`;
}

function blockTimeline() {
  return (state.planRecords.programBlocks ?? []).filter(block => block.last >= today()).map(block => {
    const count = Math.round((Date.parse(block.last) - Date.parse(block.first)) / 604_800_000);
    const now = Math.floor((Date.parse(today()) - Date.parse(block.first)) / 604_800_000);
    return `<section class="surface settings-card block-timeline"><div class="section-top"><h2>${escapeHTML(block.name)}</h2><button type="button" class="secondary" data-action="schedule-open-block" data-value="${block.id}">Open program</button></div>
      <ol>${Array.from({ length: count }, (_, index) => {
        const kind = block.weeks?.[index]?.kind ?? 'training';
        return `<li class="${kind}${index === now ? ' now' : index < now ? ' past' : ''}"${index === now ? ' aria-current="step"' : ''}><b>${index + 1}</b><span>${weekKinds[kind]}</span></li>`;
      }).join('')}</ol></section>`;
  }).join('');
}

const involvementOf = version => muscleInvolvement((version?.exercises ?? []).map(entry => entry.exercise.primary ? entry.exercise : libraryExercise(entry.exercise.id)).filter(Boolean));

function scheduleCard(entry) {
  const version = personalVersion(entry.versionID);
  if (!version) return '';
  const summary = scheduleSummary(state.planRecords, entry, shortDate);
  const actionable = ['planned', 'rescheduled', 'missed'].includes(entry.status) && !(entry.rotationID && entry.status === 'missed');
  const label = entry.status === 'active' || activePersonal() ? 'Resume workout' : 'Start workout';
  return `<article class="surface settings-card saved-routine schedule-card schedule-${entry.status}" data-schedule-date="${entry.date}"><div class="routine-face">${miniMap(anatomy, involvementOf(version))}<div>
      <p class="panel-state">${summary.name}${summary.detail ? ', ' + escapeHTML(summary.detail) : ''}</p><h2>${escapeHTML(version.name)}</h2>
      ${summary.block ? `<p class="builder-hint">${escapeHTML(summary.block.name)}, week ${summary.index + 1}, ${summary.kind}${summary.notes ? '. ' + escapeHTML(summary.notes) : ''}</p>` : ''}${actionable || entry.status === 'active' ? liftList(version) : ''}</div></div>
      <div class="builder-actions">${(actionable && (!entry.rotationID || entry.date === today())) || entry.status === 'active' ? `<button type="button" class="primary" data-action="log-start-scheduled" data-value="${entry.key}">${label}</button>` : ''}
      ${actionable ? `<button type="button" class="secondary" data-action="schedule-move" data-value="${entry.key}">Move session</button>
      <button type="button" class="secondary" data-action="schedule-skip" data-value="${entry.key}">Skip session</button>` : ''}</div></article>`;
}

function schedulePage() {
  const entries = scheduledFor(state.date);
  return `<div class="stack">${weekView()}<div class="section-top"><h2>${longDate(state.date)}</h2><button type="button" class="secondary" data-action="schedule-open">Edit schedule</button></div>
    ${entries.map(scheduleCard).join('') || `<section class="surface settings-card"><h3>Nothing scheduled</h3><p class="builder-hint">Assign routines to weekdays, set a rotation, or build a program block in Edit schedule.</p></section>`}${blockTimeline()}</div>`;
}

function todayPage() {
  const now = today();
  const session = activePersonal();
  const scheduled = scheduledFor(now).filter(entry => entry.status !== 'moved' && personalVersion(entry.versionID));
  const entry = scheduled.find(item => ['planned', 'rescheduled'].includes(item.status)) ?? scheduled[0];
  const version = entry && personalVersion(entry.versionID);
  const targets = session ? sessionPlan(session) : { exercises: scheduled.flatMap(item => personalVersion(item.versionID).exercises) };
  const map = renderMuscleMap(anatomy, involvementOf(targets), state.muscleRegion,
    { view: state.muscleView, recent: recentMuscles(state.planRecords.sessions, now, libraryExercise) });
  const summary = summarize(state.planRecords, state.user, now, libraryExercise);
  const finished = sessionsByDate(state.planRecords.sessions.filter(item => item.completedAt));
  const last = finished[0];
  const score = workoutScore(last, state.planRecords.scoreWeights);
  const sets = session?.log?.exercises.flatMap(exercise => exercise.sets) ?? [];
  return renderToday({ title: longDate(now), map, summary, unit: state.unit, today: now, settings: state.planRecords.scheduleSettings, short: shortDate,
    score: { ...score, label: last ? sessionPlan(last).name + ', ' + shortDate(dayOf(last)) : '' },
    weight: state.user.entries[now]?.kilograms, readiness: state.planRecords.readiness?.find(item => item.date === now),
    workout: { entry, version, more: Math.max(0, scheduled.filter(item => ['planned', 'rescheduled'].includes(item.status)).length - 1),
      active: session && { name: sessionPlan(session).name, done: sets.filter(set => set.status === 'completed').length, total: sets.length } } });
}

function routinesPage() {
  if (state.libraryOpen) return exerciseLibraryPage();
  if (state.builder) return renderRoutineBuilder(state.builder, state.planRecords, catalog, state.exercises, state.unit);
  const schedule = state.routineView === 'schedule';
  return sectionTitle('Routines') + `<div class="view-switch">${segment('routine-view', [['schedule', 'Schedule'], ['plans', 'Routines']], state.routineView)}
    <button type="button" class="secondary" data-action="exercise-library" data-value="">Exercise library</button></div>` +
    (schedule ? schedulePage() : renderPersonalRoutines(state.planRecords, state.routineCategory, activePersonal(), plan => miniMap(anatomy, involvementOf(plan))));
}

function exerciseLibraryPage() {
  const source = libraryExercise(state.substituteFor);
  const exercise = libraryExercise(state.exerciseDetail);
  const back = (label, action) => `<button type="button" class="back-button" data-action="${action}">${icon('arrow', 17)} ${label}</button>`;
  if (source && state.exerciseDetail === source.id) return back('Exercise details', 'substitution-back')
    + renderSubstitutions(source, libraryItems(), state.availableEquipment, state.exercises.preferences);
  if (exercise) return back(source ? 'Substitutions' : 'All exercises', 'exercise-back') + renderExerciseDetail(exercise, state.exercises,
    miniMap(anatomy, muscleInvolvement([exercise])), exerciseTrend(exercise.id));
  return back('All routines', 'library-back') + renderLibrary(catalog, state.exercises, state.exerciseQuery);
}

function exerciseTrend(id) {
  const lift = summarize(state.planRecords, state.user, today(), libraryExercise).lifts.find(item => item.id === id);
  return lift ? liftChart({ ...lift, name: 'Your estimated 1RM' }, state.unit, shortDate, { level: 2 }) : '<h2>Your progress</h2><p class="builder-hint">Log this lift with free weights for 1–10 reps to see a trend.</p>';
}

const historyViews = [['overview', 'Overview'], ['milestones', 'Milestones'], ['lifts', 'Lifts'], ['body', 'Body'], ['sessions', 'Sessions']];
function historyPage() {
  const view = historyViews.some(([id]) => id === state.history) ? state.history : 'overview';
  const heading = sectionTitle('Analytics') + `<div class="view-switch">${segment('history', historyViews, view, 'Analytics view')}</div>`;
  const names = Object.fromEntries(Object.entries(anatomy?.regions ?? {}).map(([key, region]) => [key, region.name]));
  const filters = () => renderHistoryFilters(state.planRecords.sessions, state.historyView.filters);
  const pages = {
    overview: () => {
      const recap = weeklyRecap(state.planRecords, state.user.entries, state.recapWeek ?? today(), libraryExercise, today());
      return (state.planRecords.sessions.length ? filters() : '') + renderOverview(state.planRecords, state.historyView.filters, state.insightWeeks, state.unit, today(), libraryExercise, shortDate, state.sampleMode, anatomy) +
        (state.planRecords.sessions.length ? renderWeeklyRecap(recap, state.planRecords, state.unit, today(), names, shortDate) : '');
    },
    milestones: () => renderMilestones(state.planRecords, summarize(state.planRecords, state.user, today(), libraryExercise), state.unit, today(), dateLabel, state.recordLimit),
    lifts: () => renderAnalytics(state.planRecords, state.unit, state.analyticsView, today(), shortDate,
      id => miniMap(anatomy, muscleInvolvement([libraryExercise(id)].filter(Boolean))), name => renderForecastEvaluation(state.planRecords, name)),
    body: () => `${renderBodyweight(state.user, state.unit, shortDate)}<section class="surface settings-card"><h2>Progress photos</h2><p class="builder-hint">Put two dates side by side. Photos stay on this device.</p>
      <div class="builder-actions"><button type="button" class="secondary" data-action="photos-compare">Compare progress photos</button></div></section>`,
    sessions: () => renderHistorySessions(state.planRecords, state.historyView, state.unit, activePersonal(), dateLabel, state.photoLinks, state.user, missedWorkouts(state.historyView.month)),
  };
  return heading + `<div class="stack history-view view-${view}">${pages[view]()}</div>`;
}

// Scheduled days in a month that passed with nothing logged for that routine.
function missedWorkouts(month) {
  const first = calendarMonth(month), days = [];
  for (let date = first; date < calendarMonth(first, 1) && date < today(); date = offsetDay(date, 1)) days.push(date);
  const done = new Set(state.planRecords.sessions.map(session => dayOf(session) + session.snapshot.routineID));
  return scheduleEntries(state.planRecords, days, today()).flatMap(entry => {
    const version = entry.status === 'missed' && personalVersion(entry.versionID);
    return version && !done.has(entry.date + version.routineID) ? [{ date: entry.date, versionID: version.id, name: version.name }] : [];
  });
}

function recentLifts() {
  const lifts = new Map();
  for (const session of sessionsByDate(state.planRecords.sessions.filter(item => item.completedAt))) for (const row of sessionPlan(session).exercises) {
    if (row.exercise.equipment !== 'barbell' || row.measurement !== 'weight' || lifts.has(row.exercise.id)) continue;
    const loads = session.results.filter(set => set.exerciseID === row.id && set.purpose !== 'warm-up' && set.amount?.kind === 'weight').map(set => set.amount.value);
    if (loads.length) lifts.set(row.exercise.id, { name: row.exercise.name, load: String(Number((Math.max(...loads) / kilogramsPerUnit()).toFixed(1))) });
  }
  return [...lifts.values()].slice(0, 12);
}

function toolsPage() {
  state.tools ??= defaultTools(state.planRecords.sessions, state.unit);
  return renderTools(state.tools, state.unit, recentLifts());
}

function segment(group, values, selected, label = group) {
  return `<div class="segmented" role="group" aria-label="${label}">${values.map(([value, text]) => `<button type="button" data-action="${group}" data-value="${value}" aria-pressed="${selected === value}">${text}</button>`).join('')}</div>`;
}

function settingsPage() {
  return `${sectionTitle('Settings', 'Preferences')}
    <div class="settings-grid">
      <section class="surface settings-card">
        <div class="section-label"><span class="tile-icon small">${icon('sun', 19)}</span><h2>Appearance</h2></div>
        ${segment('appearance', [['system', 'System'], ['light', 'Light'], ['dark', 'Dark']], state.appearance)}
        <div class="setting-toggle">
          <div><strong id="transparency-label">Reduce transparency</strong><p>Use a solid background for navigation.</p></div>
          <button class="switch" type="button" role="switch" aria-checked="${state.opaque}" aria-labelledby="transparency-label" data-action="transparency"><span></span></button>
        </div>
      </section>
      <section class="surface settings-card">
        <div class="section-label"><span class="tile-icon small">${icon('scale', 19)}</span><h2>Weight units</h2></div>
        ${segment('unit', [['kg', 'Kilograms'], ['lb', 'Pounds']], state.unit)}
      </section>
      <section class="surface settings-card settings-note">
        <details><summary>Workout score weights</summary>
          <form id="score-weights" class="stack">
            ${Object.entries(defaultScoreWeights).map(([key, value]) =>
              `<label>${{ completion: 'Prescribed work completed', targets: 'Targets met', effort: 'Effort alignment' }[key]}<input name="${key}" type="number" min="0" max="100" step="any" required value="${Number(state.planRecords.scoreWeights?.[key] ?? value)}"></label>`).join('')}
            <button class="secondary" type="submit">Save score weights</button><p id="score-weights-error" class="builder-hint" role="status"></p>
          </form>
        </details>
      </section>
      <section class="surface settings-card settings-note">
        <div class="section-label"><span class="tile-icon small">${icon('info', 19)}</span><h2>Local data</h2></div>
        <p>Routines, workouts, bodyweight entries, and preferences are saved in this browser. Sample data is made up, kept in memory, and cleared when you reload.</p>
        <div class="builder-actions"><button class="secondary" data-action="data-open">Data portability</button><button class="secondary" data-action="data-account">Account storage</button></div>
      </section>
    </div>`;
}

function renderDock() {
  const session = activePersonal();
  dock.innerHTML = `<div class="dock-inner">${session ? `<button type="button" class="active-bar" data-action="active"><span class="active-icon">${icon('dumbbell', 20)}</span><span class="active-text"><strong>${escapeHTML(sessionPlan(session).name)}</strong><span><span class="live-dot"></span><span data-workout-status>Active workout</span></span></span><span class="active-arrow">${icon('chevron', 18)}</span></button>` : ''}<nav class="tab-bar" aria-label="Main navigation">${tabs.map(([id, title, label]) => `<a href="#${id}" ${state.tab === id ? 'aria-current="page"' : ''} aria-label="${label}">${icon(id, 21)}<span>${title}</span></a>`).join('')}</nav></div>`;
  paintWorkoutClocks();
}

const calmMotion = matchMedia('(prefers-reduced-motion: reduce)');
let entrance = 0;
// Charts draw themselves when a screen opens, not on every edit within it.
function playEntrance() {
  if (calmMotion.matches) return;
  clearTimeout(entrance);
  main.classList.remove('enter');
  void main.offsetWidth;
  main.classList.add('enter');
  countUp(main);
  entrance = setTimeout(() => main.classList.remove('enter'), 1800);
}

function render({ scroll = false, focus = null, animate = scroll } = {}) {
  applyAppearance();
  renderHeader();
  const pages = { today: todayPage, routines: routinesPage, history: historyPage, tools: toolsPage, settings: settingsPage };
  if (!animate) main.classList.remove('enter');
  main.innerHTML = pages[state.tab]();
  for (const strip of main.querySelectorAll('.heat-scroll')) strip.scrollLeft = strip.scrollWidth;
  main.querySelector('.view-switch [aria-pressed="true"]')?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  if (animate) playEntrance();
  paintPhotoPreviews(main, state.photoLinks);
  renderDock();
  if (scroll) window.scrollTo(0, 0);
  if (focus) document.querySelector(focus)?.focus({ preventScroll: true });
}

let dialogAction = null;
let dialogTrigger = null;
let returnToWorkout = false;
// Remembers whether the workout screen was open and which exercise it showed.
const screenKey = 'setline-workout-screen';
const workoutView = { exerciseID: null, setID: null };
function rememberScreen(open) {
  try { localStorage.setItem(screenKey, JSON.stringify({ open, session: activePersonal()?.id ?? null, ...workoutView })); } catch { /* The workout itself is saved separately. */ }
}
function restoreScreen() {
  let kept = null;
  try { kept = JSON.parse(localStorage.getItem(screenKey)); } catch { return; }
  if (!kept?.open || !activePersonal() || kept.session !== activePersonal().id) return;
  Object.assign(workoutView, { exerciseID: kept.exerciseID, setID: kept.setID });
  showSession('.active-bar');
}
let energyContext = null;
let exerciseDraft = null;
let progressionReview = null;
let progressionRoutineID = '';

function showDialog(type, title, body, trigger) {
  const fresh = type !== dialogAction, logging = type === 'personal-workout';
  if (logging) returnToWorkout = false;
  else if (dialogAction === 'personal-workout' && type.startsWith('progression')) returnToWorkout = true;
  dialogAction = type;
  dialogTrigger = trigger;
  dialog.classList.toggle('workout-dialog', logging);
  dialog.classList.toggle('full-dialog', logging || type === 'history-finish');
  dialog.innerHTML = `<div class="dialog-header"><h2 id="dialog-title">${title}</h2>${logging ? `<button type="button" class="secondary" data-action="plan-finish" data-value="${activePersonal().id}">Finish</button>` : ''}<button type="button" class="icon-button" data-action="close" aria-label="${logging ? 'Minimize workout' : 'Close'}">${icon(logging ? 'chevron' : 'close', 20)}</button></div>${body}`;
  paintPhotoPreviews(dialog, state.photoLinks);
  if (!dialog.open) dialog.showModal();
  dialog.querySelector('[autofocus]')?.focus();
  if (fresh) dialog.scrollTop = 0;
}

const portability = createPortabilityUI({ dialog, show: showDialog, storage, photos: photoStore, catalog, lookup: libraryExercise, announce,
  read: () => ({ plans: personal.routines.load(), weights: personal.browser.loadUser(), library: personal.library.load(), photos: state.photoLinks,
    preferences: { appearance: state.appearance, opaque: state.opaque, unit: state.unit } }),
  refresh: async () => {
    state.planRecords = routineStore.load();
    state.user = store.loadUser();
    state.exercises = exerciseStore.load();
    state.photoLinks = await photoStore.list().catch(() => []);
    Object.assign(state, store.loadPreferences());
    state.unit ??= 'kg'; state.appearance ??= 'dark'; state.tools = null; state.opaque ??= false;
    state.builder = null;
    state.historyView.filters = {};
    render();
  },
});

function showWeight(trigger, date = state.date) {
  if (!isDay(date)) return;
  const value = state.user.entries[date]?.kilograms;
  const entered = value ? Math.round(value / kilogramsPerUnit() * 10) / 10 : '';
  showDialog('weight', 'Log bodyweight', `<p class="dialog-description">${longDate(date)}</p><form id="weight-form" data-day="${date}"><label for="weight-input">Bodyweight (${state.unit})</label><input id="weight-input" type="number" inputmode="decimal" name="weight" required min="0.1" step="0.1" value="${entered}" autofocus><div id="weight-error" role="alert"></div><button class="primary" type="submit">${icon('check', 19)} Save entry</button></form>`, trigger);
}

function showGoal(goal, trigger) {
  const trained = new Set(state.planRecords.sessions.flatMap(session => sessionPlan(session).exercises.map(row => row.exercise.id)));
  const lifts = libraryItems().filter(item => ['barbell', 'dumbbell', 'kettlebell'].includes(item.equipment))
    .sort((a, b) => trained.has(b.id) - trained.has(a.id) || a.name.localeCompare(b.name));
  showDialog('goal', goal ? 'Edit goal' : 'New goal', renderGoalForm(goal, lifts, state.unit), trigger);
}

function saveGoal(form) {
  const values = new FormData(form), edited = state.planRecords.goals?.find(goal => goal.id === form.dataset.goal);
  const kind = edited?.kind ?? values.get('kind'), exerciseID = edited?.exerciseID ?? values.get('exercise');
  const text = String(values.get('target')), prior = edited ?? state.planRecords.goals?.find(goal => goal.kind === kind && (kind !== 'strength' || goal.exerciseID === exerciseID));
  const target = edited && text === form.dataset.original ? edited.target : Number(text) * (kind === 'weekly' ? 1 : kilogramsPerUnit());
  const goal = { id: crypto.randomUUID(), kind, target };
  if (kind === 'strength') Object.assign(goal, { exerciseID, name: prior?.name ?? libraryExercise(exerciseID)?.name });
  if (kind !== 'weekly') {
    const summary = summarize(state.planRecords, state.user, today(), libraryExercise);
    const points = kind === 'strength' ? summary.lifts.find(lift => lift.id === goal.exerciseID)?.points ?? [] : summary.weights.slice(-1);
    const start = prior?.start ?? (points.length ? Math.max(...points.map(point => point.value)) : null);
    if (start) goal.start = start;
  }
  state.planRecords = routineStore.saveGoal(goal);
  closeDialog();
  render();
  announce('Goal saved.');
}

function showProgressionList(trigger, routineID = progressionRoutineID) {
  progressionRoutineID = routineID;
  progressionReview = null;
  const plans = state.planRecords.routines.filter(routine => !routineID || routine.id === routineID).map(newest);
  showDialog('progression-list', 'Exercise progression', renderProgressionList(state.planRecords, plans, dateLabel), trigger);
  focusProgressionTitle();
}

function showProgressionReview(routineID, rowID, trigger, ruleOpen = false, versionID = null) {
  const routine = personalRoutine(routineID);
  const version = versionID ? routine?.versions.find(item => item.id === versionID) : routine && newest(routine);
  const row = version?.exercises.find(item => item.id === rowID);
  if (!row) return showProgressionList(trigger);
  const suggestion = suggestProgression(state.planRecords, version, row);
  progressionReview = { routineID, version, row, suggestion };
  showDialog('progression-detail', escapeHTML(row.exercise.name),
    renderProgressionDetail(state.planRecords, version, row, suggestion, state.unit, dateLabel, ruleOpen), trigger);
  const form = dialog.querySelector('#progression-form');
  if (form) updateProgressionFields(form);
  focusProgressionTitle();
}

function focusProgressionTitle() {
  const title = dialog.querySelector('#dialog-title');
  title.tabIndex = -1;
  title.focus();
}

function handleProgressionAction(action, value, focus) {
  if (action === 'progression-open') return showProgressionList(dialog.open ? dialogTrigger : focus, value ?? '');
  if (action === 'progression-list') return showProgressionList(dialogTrigger);
  if (action === 'progression-review') {
    const [routineID, rowID, versionID] = value.split(':');
    return showProgressionReview(routineID, rowID, dialog.open ? dialogTrigger : focus, false, versionID);
  }
  if (!progressionReview) return;
  const { routineID, version, row, suggestion } = progressionReview;
  if (action === 'progression-override') {
    dialogTrigger = null;
    returnToWorkout = false;
    closeDialog();
    selectTab('routines');
    const edited = { ...version, exercises: version.exercises.map(entry =>
      entry.id === row.id ? { ...entry, work: progressionWorkingSets(row, suggestion) } : entry) };
    return openBuilder(edited, null, row.id, progressionReview);
  }
  const scope = { 'progression-once': 'once', 'progression-accept': 'routine', 'progression-dismiss': 'dismiss' }[action];
  if (!scope) return;
  try {
    state.planRecords = routineStore.acceptProgression(routineID, version.id, row.id, suggestion, scope);
    render();
    showProgressionReview(routineID, row.id, dialogTrigger, false, scope === 'routine' ? null : version.id);
    const status = document.createElement('p');
    status.className = 'builder-hint';
    status.setAttribute('role', 'status');
    status.textContent = { routine: 'Recommendation saved as a new routine version.', once: 'Queued for the next matching workout.', dismiss: 'Recommendation dismissed.' }[scope];
    dialog.querySelector('.progression-detail').prepend(status);
    announce(status.textContent);
  } catch (error) { dialog.querySelector('#progression-error').textContent = error.message; }
}

let photoContext = null;
let photoComparison = null;

function showPhotoManager(trigger) {
  showDialog('photos-manage', 'Progress photos', renderManagePhotos(state.photoLinks, photoContext, typeof window.showOpenFilePicker === 'function'), trigger);
}

function showPhotoComparison(trigger) {
  showDialog('photos-compare', 'Compare progress photos', renderPhotoComparison(state.photoLinks, photoComparison, longDate), trigger);
}

async function handlePhotoAction(action, value, focus) {
  const trigger = dialogTrigger ?? focus;
  try {
    switch (action) {
      case 'photos-compare': {
        const dates = photoDates(state.photoLinks);
        const selected = state.historyView.day;
        const second = dates.includes(selected) ? selected : dates.at(-1) ?? selected;
        const first = dates.filter(day => day < second).at(-1) ?? dates.find(day => day !== second) ?? offsetDay(second, -7);
        photoComparison = { first, second };
        return showPhotoComparison(focus);
      }
      case 'photos-manage': {
        const workout = personalSession(value);
        const day = workout ? dayOf(workout) : value;
        if (!isDay(day) || (workout && !workout.completedAt)) return;
        photoContext = { day, sessionID: workout?.id ?? null, workout: workout && sessionPlan(workout).name, returnToFinish: dialogAction === 'history-finish' };
        return showPhotoManager(trigger);
      }
      case 'photos-choose': {
        const context = photoContext;
        const handles = await window.showOpenFilePicker({
          multiple: true,
          types: [{ description: 'Photos', accept: { 'image/jpeg': ['.jpg', '.jpeg'], 'image/png': ['.png'], 'image/webp': ['.webp'],
            'image/heic': ['.heic', '.heif'], 'image/avif': ['.avif'] } }],
        });
        state.photoLinks = await photoStore.link(handles, context.day, context.sessionID);
        render();
        if (photoContext === context) showPhotoManager(trigger);
        return announce('Progress photo links saved.');
      }
      case 'photos-allow': {
        const link = state.photoLinks.find(item => item.id === value);
        await requestDevicePhoto(link?.handle);
        paintPhotoPreviews(main, state.photoLinks);
        if (dialog.open) paintPhotoPreviews(dialog, state.photoLinks);
        return;
      }
      case 'photos-remove':
      case 'photos-cancel-remove':
        photoContext.pendingRemove = action === 'photos-remove' ? value : null;
        return showPhotoManager(trigger);
      case 'photos-confirm-remove': {
        const context = photoContext;
        if (context?.pendingRemove !== value) return;
        state.photoLinks = await photoStore.unlink(value);
        context.pendingRemove = null;
        render();
        if (photoContext === context) showPhotoManager(trigger);
        return;
      }
      case 'photos-back-finish':
        photoContext = null;
        return showFinishedWorkout(personalSession(value));
    }
  } catch (error) {
    if (error.name === 'AbortError') return;
    const notice = dialog.querySelector('#photo-error');
    const message = error.name === 'NotAllowedError' || error.name === 'SecurityError' ? 'Photo access is off.' : 'The photo link could not be saved or opened.';
    if (notice) notice.textContent = message;
    else announce(message);
  }
}

let rotationDraft = [];
let historyEdit = null;
let historyComparison = null;

function openHistoryEditor(trigger) {
  const expanded = new Set([...dialog.querySelectorAll('[data-history-disclosure][open]')].map(item => item.dataset.historyDisclosure));
  const scroll = dialog.scrollTop;
  showDialog('history-edit', historyEdit.sessionID ? 'Edit workout' : 'Add missed workout',
    renderHistoryEditor(historyEdit, state.planRecords, libraryItems()), trigger);
  for (const item of dialog.querySelectorAll('[data-history-disclosure]')) item.open = expanded.has(item.dataset.historyDisclosure);
  dialog.scrollTop = scroll;
}

function openHistoryComparison(trigger) {
  const selected = personalSession(historyComparison.id);
  const candidates = sessionsByDate(state.planRecords.sessions).filter(other =>
    other.id !== selected.id && other.completedAt && comparisonScopes(selected, other).length);
  showDialog('history-compare', 'Compare sessions',
    renderComparison(selected, candidates, historyComparison.other, historyComparison.scope, state.unit), trigger);
}

function handleHistoryAction(action, value, target, focus) {
  const view = state.historyView;
  const trigger = dialogTrigger ?? focus;
  const editRow = target.closest('[data-history-exercise]');
  const exercise = historyEdit?.exercises.find(item => item.row.id === (editRow?.dataset.historyExercise ?? value));
  try {
    switch (action) {
      case 'history-day':
        view.day = value;
        return render({ focus });
      case 'history-month':
        view.month = calendarMonth(view.month, Number(value));
        view.day = view.month;
        return render({ focus });
      case 'history-clear':
        view.filters = {};
        return render();
      case 'history-add': {
        const day = view.day < localDayKey() ? view.day : localDayKey();
        historyEdit = historyDraft(null, value ? personalVersion(value) : null, day, state.unit);
        const now = new Date();
        if (day === localDayKey() && now.getHours() < 9) historyEdit.start = [now.getHours(), now.getMinutes()].map(value => String(value).padStart(2, '0')).join(':');
        return openHistoryEditor(focus);
      }
      case 'history-edit':
        historyEdit = historyDraft(personalSession(value), null, view.day, state.unit);
        return openHistoryEditor(focus);
      case 'history-add-set':
        exercise.sets.push(newHistorySet(state.unit));
        return openHistoryEditor(trigger);
      case 'history-remove-set':
        exercise.sets = exercise.sets.filter(set => set.id !== value);
        return openHistoryEditor(trigger);
      case 'history-add-exercise': {
        const read = id => dialog.querySelector('#history-' + id).value;
        const selected = libraryExercise(read('exercise-choice'));
        if (!selected) throw new Error('Choose an exercise to add.');
        const row = draftExercise(selected);
        Object.assign(row, { measurement: read('measurement'), counting: read('counting'), basis: read('basis'),
          equipmentLabel: read('equipment').trim(), work: [] });
        if (row.basis === 'perDumbbell' && selected.equipment !== 'dumbbell') throw new Error('Choose a dumbbell exercise for per-dumbbell load.');
        if (row.measurement === 'setting' && !row.equipmentLabel) throw new Error('Enter the machine name for a machine setting.');
        historyEdit.exercises.push({ row, notes: '', sets: [newHistorySet(state.unit)] });
        return openHistoryEditor(trigger);
      }
      case 'history-save': {
        const editing = Boolean(historyEdit.sessionID);
        state.planRecords = routineStore.saveHistory(historyEdit);
        const session = editing ? personalSession(historyEdit.sessionID) : state.planRecords.sessions.at(-1);
        view.day = dayOf(session);
        view.month = view.day;
        closeDialog();
        render();
        return announce(editing ? 'Workout corrections saved.' : 'Missed workout added.');
      }
      case 'history-compare': {
        const selected = personalSession(value);
        const prior = priorComparable(selected, state.planRecords.sessions);
        historyComparison = { id: value, other: prior?.other.id, scope: prior?.exerciseID };
        return openHistoryComparison(focus);
      }
      case 'history-view-finished': {
        const selected = personalSession(value);
        view.day = dayOf(selected);
        view.month = view.day;
        view.filters = {};
        state.history = 'sessions';
        dialogTrigger = null;
        closeDialog();
        return selectTab('history', true);
      }
    }
  } catch (error) {
    const inline = dialog.querySelector('#history-error');
    if (inline) { inline.textContent = error.message; inline.scrollIntoView({ block: 'nearest' }); }
    else planError(error, focus);
  }
}

function historyEditInput(target) {
  const read = target.type === 'checkbox' ? target.checked : target.value;
  const draftField = target.dataset.historyDraft;
  if (draftField && draftField !== 'versionID') historyEdit[draftField] = read;
  const exercise = historyEdit.exercises.find(item => item.row.id === target.closest('[data-history-exercise]')?.dataset.historyExercise);
  if (!exercise) return;
  if (target.hasAttribute('data-history-exercise-note')) exercise.notes = read;
  const setID = target.closest('[data-history-set]')?.dataset.historySet;
  const set = exercise.sets.find(item => item.id === setID);
  if (!set) return;
  if (target.dataset.historyInput) set.input[target.dataset.historyInput] = read;
  if (target.dataset.historySetField) set[target.dataset.historySetField] = read;
}

function openSchedule(trigger, section = '') {
  showDialog('schedule-planner', 'Training schedule', renderSchedulePlanner(state.planRecords, today(), state.date, rotationDraft, section), trigger);
}

function openProgram(id, index, trigger) {
  const block = state.planRecords.programBlocks.find(item => item.id === id);
  if (!block) return;
  showDialog('schedule-program', escapeHTML(block.name), renderProgramWeek(state.planRecords, block, index), trigger);
}

function handleScheduleAction(action, value, target, focus) {
  const get = id => dialog.querySelector('#' + id)?.value ?? '';
  const change = entry => { state.planRecords = routineStore.changeSchedule(entry, today()); };
  const sourceDate = target.closest('[data-schedule-date]')?.dataset.scheduleDate;
  const program = dialog.querySelector('.schedule-program');
  const trigger = dialogTrigger ?? focus;
  const saved = message => {
    closeDialog();
    render();
    announce(message);
  };
  try {
    switch (action) {
      case 'schedule-calendar': {
        state.calendarAnchor = value === '0' ? null : offsetDay(state.calendarAnchor ?? today(), Number(value));
        state.date = state.calendarAnchor ?? today();
        return render({ focus });
      }
      case 'schedule-open':
        rotationDraft = [...(state.planRecords.rotations?.find(entry => !entry.endBefore)?.versions ?? [])];
        return openSchedule(focus);
      case 'schedule-open-blocks': return openSchedule(trigger, 'blocks');
      case 'schedule-save-settings':
        change({ action: 'settings', weekStart: Number(get('schedule-week-start')), mode: get('schedule-view') });
        state.calendarAnchor = null;
        state.date = today();
        return saved('Calendar view saved.');
      case 'schedule-save-weekday':
        change({ action: 'weekday', weekday: Number(get('schedule-weekday')), versionID: get('schedule-weekday-version'), start: get('schedule-weekday-start') });
        render();
        return openSchedule(trigger, 'weekday');
      case 'schedule-end-weekday':
        change({ action: 'stopWeekday', id: value });
        render();
        return openSchedule(trigger, 'weekday');
      case 'schedule-step-add': {
        const selected = get('schedule-rotation-version');
        if (!selected) throw new Error('Choose a routine version for the next step.');
        rotationDraft.push(selected);
        dialog.querySelector('#schedule-rotation-version').value = '';
        break;
      }
      case 'schedule-step-up':
      case 'schedule-step-down': {
        const from = Number(value);
        const to = from + (action === 'schedule-step-up' ? -1 : 1);
        [rotationDraft[from], rotationDraft[to]] = [rotationDraft[to], rotationDraft[from]];
        break;
      }
      case 'schedule-step-remove': rotationDraft.splice(Number(value), 1); break;
      case 'schedule-save-rotation':
        change({ action: 'rotation', versions: rotationDraft, start: get('schedule-rotation-start'), interval: Number(get('schedule-rotation-interval')) });
        return saved('Rotation saved.');
      case 'schedule-end-rotation':
        change({ action: 'stopRotation', id: value });
        rotationDraft = [];
        render();
        return openSchedule(trigger, 'rotation');
      case 'schedule-save-block':
        change({ action: 'block', name: get('schedule-block-name'), start: get('schedule-block-start'), count: Number(get('schedule-block-count')) });
        return openProgram(state.planRecords.programBlocks.at(-1).id, 0, trigger);
      case 'schedule-open-block': return openProgram(value, 0, trigger);
      case 'schedule-save-week':
        change({ action: 'blockWeek', id: program.dataset.blockId, date: program.dataset.weekStart, kind: get('schedule-week-kind'), notes: get('schedule-week-notes') });
        return openProgram(program.dataset.blockId, Number(value), trigger);
      case 'schedule-add-block-session': {
        const date = get('schedule-program-date');
        const { blockId, weekStart, weekEnd } = program.dataset;
        if (date < weekStart || date > weekEnd) throw new Error('Choose a date within this program week.');
        const kind = get('schedule-week-kind');
        const notes = get('schedule-week-notes');
        change({ action: 'blockSession', id: blockId, date, versionID: get('schedule-program-version') });
        render();
        openProgram(blockId, Number(value), trigger);
        dialog.querySelector('#schedule-week-kind').value = kind;
        dialog.querySelector('#schedule-week-notes').value = notes;
        return;
      }
      case 'schedule-move': {
        const entry = scheduledFor(sourceDate).find(item => item.key === value);
        return showDialog('schedule-move', 'Move scheduled session', renderMove(entry, today()), focus);
      }
      case 'schedule-save-move':
        change({ action: 'move', key: value, date: sourceDate, destination: get('schedule-move-date') });
        return saved('Session rescheduled.');
      case 'schedule-skip': {
        const entry = scheduledFor(sourceDate).find(item => item.key === value);
        const hint = entry.rotationID ? 'This advances the rotation by one step.' : 'This marks the planned session as skipped.';
        return showDialog('schedule-skip', 'Skip scheduled session?', `<div class="stack" data-schedule-date="${sourceDate}"><p>${hint}</p>
          <button type="button" class="primary" data-action="schedule-confirm-skip" data-value="${escapeHTML(value)}">Confirm skip</button>
          <p id="schedule-error" class="entry-error" role="alert"></p></div>`, focus);
      }
      case 'schedule-confirm-skip':
        change({ action: 'skip', key: value, date: sourceDate });
        return saved('Session skipped.');
      case 'schedule-readiness':
        return showDialog('schedule-readiness', 'Readiness, ' + shortDate(value),
          renderReadiness(value, state.planRecords.readiness?.find(item => item.date === value)), focus);
      case 'schedule-save-readiness':
        change({ action: 'readiness', date: value, ...Object.fromEntries(Object.keys(readinessFields).map(key => [key, Number(get('readiness-' + key))])) });
        return saved('Readiness check-in saved.');
    }
    if (action.startsWith('schedule-step-')) {
      dialog.querySelector('#schedule-sequence').innerHTML = rotationSteps(state.planRecords, rotationDraft);
      dialog.querySelector('#schedule-error').textContent = '';
    }
  } catch (error) {
    const inline = dialog.querySelector('#schedule-error');
    if (inline) { inline.textContent = error.message; inline.scrollIntoView({ block: 'nearest' }); }
    else planError(error, focus);
  }
}

function showExerciseEditor(source, editing, trigger) {
  const draft = editing ? source : { ...source, id: crypto.randomUUID(), name: source ? `${source.name} variation` : '' };
  exerciseDraft = { draft, editing };
  showDialog('exercise', editing ? 'Edit exercise' : 'New custom exercise', exerciseEditor(draft, editing), trigger);
}

function showSession(trigger) {
  let session = activePersonal();
  if (session) {
    try {
      if (!session.log) {
        state.planRecords = routineStore.prepare(session.id);
        session = activePersonal();
      }
      showDialog('personal-workout', escapeHTML(sessionPlan(session).name), workoutMarkup(session), trigger);
      paintWorkout(session);
      rememberScreen(true);
    } catch (error) { planError(error, trigger); }
    return;
  }
  showDialog('idle', 'Workout log', '<p class="dialog-description">Open or create a saved routine to start a workout.</p><div class="builder-actions"><button class="primary" type="button" data-action="choose-routine">Browse routines</button><button class="secondary" type="button" data-action="log-start-empty">Start empty workout</button></div>', trigger);
}

function workoutMarkup(session) {
  const version = personalRoutine(session.snapshot.routineID)?.versions.find(item => item.id === session.snapshot.id);
  const trends = new Map(strengthSeries(state.planRecords).map(lift => [lift.id, lift.points.slice(-8).map(point => point.value)]));
  const steady = programContext(state.planRecords, session).kind !== 'deload';
  return renderWorkout(session, state.planRecords, catalog, state.exercises, state.unit, (row, exercise) =>
    steady && matchingRow(version, row) ? renderSuggestion({ data: state.planRecords, version, session, row, exercise, trend: trends.get(row.exercise.id), unit: state.unit }) : '', workoutView);
}

const matchingRow = (version, row) => version?.exercises.find(entry => entry.id === row.id && variantKey(entry) === variantKey(row));

// Fills the suggested targets into the sets still to do. The routine keeps its own targets.
function applySuggestion(exerciseID) {
  const session = activePersonal();
  const version = personalRoutine(session.snapshot.routineID)?.versions.find(item => item.id === session.snapshot.id);
  const row = matchingRow(version, sessionPlan(session).exercises.find(item => item.id === exerciseID));
  if (!row) return;
  const targets = suggestedSets(row, suggestProgression(state.planRecords, version, row));
  const change = details => applyLoggerChange({ exerciseID, ...details }, { refresh: false });
  const working = () => activePersonal().log.exercises.find(item => item.id === exerciseID).sets.filter(set => set.purpose === 'working');
  const planned = row.work.reduce((sum, block) => sum + block.sets, 0);
  if (targets.length > planned && working().length === planned) change({ action: 'addSet', purpose: 'working' });
  if (targets.length < planned && working().length === planned && working().at(-1).status === 'pending') change({ action: 'removeSet', setID: working().at(-1).id });
  working().forEach((set, index) => {
    if (set.status !== 'pending' || !targets[index]) return;
    const input = suggestedInput(targets[index], state.unit);
    change({ action: 'editSet', setID: set.id, field: 'unit', value: state.unit });
    for (const field of ['amount', 'reps']) if (input[field]) change({ action: 'editSet', setID: set.id, field, value: input[field] });
  });
  refreshWorkout();
  announce('Suggested targets filled in.');
}

function paintWorkoutClocks() {
  const session = activePersonal();
  if (!session) return;
  const now = new Date().toISOString();
  const timing = workoutTimes(session, now);
  timing.rest = restRemaining(session, now);
  const status = dock.querySelector('[data-workout-status]');
  const text = session.log?.clock?.pausedAt ? 'Workout paused' : timing.rest == null ? 'Active workout' :
    timing.rest === 0 ? 'Rest ready' : 'Rest ' + clockText(timing.rest);
  if (status && status.textContent !== text) status.textContent = text;
  if (dialogAction !== 'personal-workout') return;
  const dial = dialog.querySelector('[data-rest-dial]');
  if (dial) dial.style.strokeDashoffset = 1 - Math.min(1, (timing.rest ?? 0) / Math.max(1, Number(dial.dataset.total)));
  for (const node of dialog.querySelectorAll('[data-clock]')) {
    const value = timing[node.dataset.clock];
    const label = value === 0 && node.dataset.clock === 'rest' ? 'Ready' : clockText(value);
    if (node.textContent !== label) node.textContent = label;
  }
}

function paintWorkout(session) {
  paintWorkoutClocks();
  for (const node of dialog.querySelectorAll('[data-log-set]:has(.log-typo)')) paintWorkoutRow(node, session);
}

function paintWorkoutRow(node, session) {
  const id = node.closest('[data-log-exercise]').dataset.logExercise;
  const exercise = session.log.exercises.find(item => item.id === id);
  const set = exercise.sets.find(item => item.id === node.dataset.logSet);
  const row = sessionPlan(session).exercises.find(item => item.id === id);
  updateWorkoutFields(node, session, state.planRecords.sessions, row, set, exercise, state.unit);
}

setInterval(paintWorkoutClocks, 250);
document.addEventListener('visibilitychange', paintWorkoutClocks);
setInterval(refreshLocalCalendar, 60_000);
document.addEventListener('visibilitychange', refreshLocalCalendar);

function refreshWorkout() {
  const previous = dialog.querySelector('.workout-editor');
  const focused = previous.contains(document.activeElement) ? document.activeElement : null;
  const { action: pressed, value } = focused?.dataset ?? {};
  const shown = previous.querySelector('[data-log-exercise]')?.dataset.logExercise;
  const expanded = new Set([...previous.querySelectorAll('details[open]')].map(item => item.dataset.logDisclosure));
  const scroll = dialog.scrollTop;
  const session = activePersonal();
  previous.outerHTML = workoutMarkup(session);
  for (const item of dialog.querySelectorAll('details[data-log-disclosure]')) item.open = expanded.has(item.dataset.logDisclosure);
  dialog.scrollTop = dialog.querySelector('[data-log-exercise]')?.dataset.logExercise === shown ? scroll : 0;
  if (focused) ([...dialog.querySelectorAll(`[data-action="${pressed}"]`)].find(node => node.dataset.value === value) ?? dialog.querySelector('.log-controls .primary') ?? dialog.querySelector('.log-controls button'))?.focus({ preventScroll: true });
  paintWorkout(session);
}

function finishLogger(id, early) {
  state.planRecords = routineStore.finish(id, early);
  Object.assign(workoutView, { exerciseID: null, setID: null });
  rememberScreen(false);
  render();
  showFinishedWorkout(personalSession(id));
  announce(early ? 'Workout saved as ended early.' : 'Workout finished.');
}

function showFinishedWorkout(session) {
  if (!session) return;
  const trained = sessionPlan(session).exercises.filter(row => session.results.some(set => set.exerciseID === row.id));
  const records = recordTimeline(state.planRecords).filter(record => record.date === dayOf(session) && trained.some(row => row.exercise.id === record.exerciseID));
  const party = records.length ? `<section class="record-party"><span class="burst" aria-hidden="true">${Array.from({ length: 14 }, (_, index) => `<i style="--i:${index}"></i>`).join('')}</span>
    <h3>${records.length === 1 ? 'New record' : records.length + ' new records'}</h3>${recordList(records, state.unit, shortDate, 5)}</section>` : '';
  showDialog('history-finish', 'Workout summary', renderFinishSummary(session, state.planRecords.sessions, state.unit, state.user.entries, state.planRecords.scoreWeights,
    party, miniMap(anatomy, involvementOf({ exercises: trained }))) +
    `<div class="builder-actions"><button type="button" class="secondary" data-action="data-summary" data-value="${session.id}">Share workout summary</button><button type="button" class="secondary" data-action="photos-manage" data-value="${session.id}">Add progress photos</button></div>`, '.active-bar');
}

function openEnergyEditor(id, focus) {
  const session = personalSession(id);
  if (!session?.completedAt || !session.results.length) return;
  energyContext = { id, finish: dialogAction === 'history-finish' };
  showDialog('energy', 'Workout calories', renderEnergyEditor(session, state.user.entries, dateLabel), energyContext.finish ? dialogTrigger : focus);
}

function saveEnergyInput(input) {
  if (!energyContext) return;
  const { id, finish } = energyContext;
  try {
    state.planRecords = routineStore.saveWorkoutEnergy(id, input);
    if (finish) showFinishedWorkout(personalSession(id));
    else closeDialog();
    render();
    announce(input ? 'Calorie inputs saved.' : 'Calorie inputs cleared.');
  } catch (error) { dialog.querySelector('#energy-error').textContent = error.message; }
}

function confirmLog(message, label, action, value = '') {
  const target = dialog.querySelector('#log-confirmation');
  target.innerHTML = `<div class="log-panel"><p>${message}</p><div class="builder-actions">
    <button type="button" class="primary" data-action="${action}" data-value="${value}">${label}</button>
    <button type="button" class="secondary" data-action="log-cancel-confirmation">Cancel</button></div></div>`;
  target.scrollIntoView({ block: 'nearest' });
  target.querySelector('button').focus({ preventScroll: true });
}

function confirmEndEarly() {
  confirmLog('Save completed results and leave pending sets unfinished?', 'End early and save', 'log-confirm-end');
}

function completeWorkoutSet(exerciseID, setID) {
  const row = dialog.querySelector(`[data-log-set="${setID}"]`);
  const hint = row.querySelector('.log-typo')?.textContent;
  applyLoggerChange({ action: 'complete', exerciseID, setID }, { refresh: false });
  // Stay on this exercise while it has sets left. Supersets and finished exercises follow the plan.
  const { log } = activePersonal(), plan = sessionPlan(activePersonal());
  const stay = log.exercises.find(item => item.id === exerciseID).sets.some(set => set.status === 'pending') && !plan.groups.some(group => group.members.includes(exerciseID));
  showInLogger(stay ? exerciseID : null);
  dialog.querySelector('.log-controls .primary')?.focus({ preventScroll: true });
  if (hint) announce(hint.replace('You can still log this set.', 'Set logged.'));
}

function showInLogger(exerciseID, setID = null) {
  Object.assign(workoutView, { exerciseID, setID });
  rememberScreen(true);
  refreshWorkout();
}

function applyLoggerChange(change, { refresh = true } = {}) {
  state.planRecords = routineStore.logChange(activePersonal().id, change, state.unit);
  if (refresh) refreshWorkout();
}

function handleLogAction(action, value, target, focus) {
  const session = activePersonal();
  const exerciseID = target.closest('[data-log-exercise]')?.dataset.logExercise;
  const exercise = session?.log?.exercises.find(item => item.id === (exerciseID ?? value));
  const set = exercise?.sets.find(item => item.id === value);
  const change = { exerciseID, setID: value };
  try {
    switch (action) {
      case 'log-workout-pause': return applyLoggerChange({ action: 'pause' });
      case 'log-workout-resume': return applyLoggerChange({ action: 'resume' });
      case 'log-timer-extend': return applyLoggerChange({ action: 'extendRest' });
      case 'log-timer-restart': return applyLoggerChange({ action: 'restartRest' });
      case 'log-timer-skip': return applyLoggerChange({ action: 'skipRest' });
      case 'log-undo-last': {
        const before = new Set(session.results.map(result => result.id));
        applyLoggerChange({ action: 'undoLast' }, { refresh: false });
        const now = activePersonal(), reopened = now.log.exercises.find(item => item.sets.some(entry => before.has(entry.id) && !now.results.some(result => result.id === entry.id)));
        return showInLogger(reopened?.id ?? workoutView.exerciseID);
      }
      case 'log-view-exercise': return showInLogger(value);
      case 'log-view-set': return showInLogger(exerciseID, value);
      case 'log-view-next': return showInLogger(null);
      case 'log-complete-next': {
        const [exerciseID, setID] = value.split('/');
        return completeWorkoutSet(exerciseID, setID);
      }
      case 'log-sides': return applyLoggerChange({ ...change, action: 'editSet', field: 'separateSides', value: !set.input?.separateSides });
      case 'log-step': {
        const [field, direction] = value.split('/');
        const node = target.closest('[data-log-set]');
        const row = sessionPlan(session).exercises.find(item => item.id === exerciseID);
        const loggingSet = exercise.sets.find(item => item.id === node.dataset.logSet);
        const next = workoutStep(session, row, loggingSet, field, Number(direction), state.unit);
        if (next != null) applyLoggerChange({ action: 'editSet', exerciseID, setID: loggingSet.id, field, value: next });
        else announce('No available load in that direction.');
        return;
      }
      case 'log-save-equipment': {
        const node = target.closest('[data-log-set]');
        const row = sessionPlan(session).exercises.find(item => item.id === exerciseID);
        const profile = session.log.loadProfiles?.[loadKey(row)];
        const values = Object.fromEntries([...node.querySelectorAll('[data-log-gear]')].map(field => [field.dataset.logGear, field.value]));
        return applyLoggerChange({ action: 'loadProfile', exerciseID, unit: profile?.unit ?? set.input?.unit ?? state.unit, ...values });
      }
      case 'log-start-empty':
      case 'log-start-scheduled':
        if (!session) state.planRecords = action === 'log-start-empty' ? routineStore.startEmpty() : routineStore.startScheduled(value, target.closest('[data-schedule-date]')?.dataset.scheduleDate);
        render();
        return showSession('.active-bar');
      case 'log-save-schedule':
        state.planRecords = routineStore.schedule(value, dialog.querySelector('#schedule-date').value);
        closeDialog();
        render();
        return announce('Workout scheduled.');
      case 'log-add-exercise': {
        const chosen = libraryExercise(dialog.querySelector('#log-exercise-choice').value);
        if (!chosen) throw new Error('Choose an exercise to add.');
        const entry = draftExercise(chosen);
        entry.measurement = dialog.querySelector('#log-measurement').value;
        entry.counting = dialog.querySelector('#log-counting').value;
        entry.basis = dialog.querySelector('#log-basis').value;
        entry.equipmentLabel = dialog.querySelector('#log-equipment').value.trim();
        if (entry.basis === 'perDumbbell' && chosen.equipment !== 'dumbbell') throw new Error('Select a dumbbell exercise for per-dumbbell load.');
        if (entry.measurement === 'setting' && !entry.equipmentLabel) throw new Error('Enter a machine name for a machine setting.');
        entry.work = [];
        applyLoggerChange({ action: 'addExercise', entry }, { refresh: false });
        return showInLogger(activePersonal().log.exercises.at(-1).id);
      }
      case 'log-suggest': return applySuggestion(value);
      case 'log-complete': return completeWorkoutSet(exerciseID, value);
      case 'log-undo': return applyLoggerChange({ ...change, action: 'undo' });
      case 'log-skip-set': return applyLoggerChange({ ...change, action: 'skipSet' });
      case 'log-restore-set': return applyLoggerChange({ ...change, action: 'restoreSet' });
      case 'log-add-set':
      case 'log-add-warm': return applyLoggerChange({ action: 'addSet', exerciseID: value, purpose: action === 'log-add-warm' ? 'warm-up' : 'working' });
      case 'log-set-up':
      case 'log-set-down': return applyLoggerChange({ ...change, action: 'moveSet', direction: action === 'log-set-up' ? -1 : 1 });
      case 'log-delete-set':
        if (set.status === 'completed') return confirmLog('Delete this completed set?', 'Delete recorded set', 'log-confirm-delete-set', `${exerciseID}/${value}`);
        return applyLoggerChange({ ...change, action: 'removeSet' });
      case 'log-confirm-delete-set': {
        const [exerciseID, setID] = value.split('/');
        return applyLoggerChange({ exerciseID, setID, action: 'removeSet' });
      }
      case 'log-queue':
      case 'log-resume': return applyLoggerChange({ action: 'queue', exerciseID: value, value: action === 'log-queue' });
      case 'log-skip-exercise':
      case 'log-restore-exercise': return applyLoggerChange({ action: action === 'log-skip-exercise' ? 'skipExercise' : 'restoreExercise', exerciseID: value });
      case 'log-exercise-up':
      case 'log-exercise-down': return applyLoggerChange({ action: 'moveExercise', exerciseID: value, direction: action === 'log-exercise-up' ? -1 : 1 });
      case 'log-delete-exercise':
        if (exercise.sets.some(row => row.status === 'completed')) return confirmLog('Delete this exercise and its completed sets?', 'Delete recorded exercise', 'log-confirm-delete-exercise', value);
        return applyLoggerChange({ action: 'removeExercise', exerciseID: value });
      case 'log-confirm-delete-exercise': return applyLoggerChange({ action: 'removeExercise', exerciseID: value });
      case 'log-update-routine': return confirmLog('Use this exercise order, set rows and edited targets for future workouts?', 'Save new routine version', 'log-confirm-routine');
      case 'log-confirm-routine':
        state.planRecords = routineStore.updateRoutine(session.id);
        refreshWorkout();
        dialog.querySelector('#log-confirmation').innerHTML = '<p role="status">Routine saved for future workouts.</p>';
        return;
      case 'log-end-early': return confirmEndEarly();
      case 'log-confirm-end': return finishLogger(session.id, true);
      case 'log-cancel-confirmation': dialog.querySelector('#log-confirmation').replaceChildren(); break;
    }
  } catch (error) { planError(error, focus); }
}

function selectTab(tab, focus = false) {
  if (!tabs.some(([id]) => id === tab)) return;
  state.tab = tab;
  if (tab === 'today') state.date = today();
  state.builder = null;
  state.libraryOpen = false;
  state.exerciseDetail = null;
  state.substituteFor = null;
  if (location.hash !== `#${tab}`) history.pushState(null, '', `#${tab}`);
  render({ scroll: true, focus: focus ? '#main' : null });
}

function openBuilder(version, sessionID = null, rowID = null, progression = null) {
  state.builder = { draft: makeDraft(version, state.unit), expanded: new Set(rowID ? [rowID] : []), search: '', sessionID, progression,
    canUpdate: progression && newest(personalRoutine(progression.routineID)).id === version.id };
  render({ scroll: true, focus: rowID ? null : '#main' });
  if (rowID) main.querySelector(`[data-builder-expand="${rowID}"] > summary`)?.focus();
}

function closeBuilder() {
  const workout = state.builder.sessionID;
  state.builder = null;
  render({ scroll: true, focus: '#main' });
  if (workout) showSession('.active-bar');
}

function planError(error, trigger) {
  const inline = document.querySelector('#plan-error, #plan-session-error');
  if (inline) {
    inline.textContent = error.message;
    if (trigger) inline.scrollIntoView({ block: 'nearest' });
  }
  else showDialog('error', 'Routine', `<p class="dialog-description">${escapeHTML(error.message)}</p>`, trigger);
}

function handlePlanAction(action, value, focus) {
  const builder = state.builder;
  const draft = builder?.draft;
  let redraw = true;
  try {
    switch (action) {
      case 'plan-new': return openBuilder();
      case 'plan-edit': return openBuilder(newest(personalRoutine(value)));
      case 'plan-cancel': return closeBuilder();
      case 'plan-duplicate':
        state.planRecords = routineStore.duplicate(value);
        announce('Routine duplicated.');
        break;
      case 'plan-versions': {
        const routine = personalRoutine(value);
        return showDialog('routine-versions', 'Version history', renderVersions(routine, state.unit), focus);
      }
      case 'plan-start':
        if (!activePersonal()) {
          state.planRecords = routineStore.start(value);
          render();
        }
        return showSession(focus);
      case 'plan-schedule': {
        const version = newest(personalRoutine(value));
        return showDialog('schedule', `Schedule ${escapeHTML(version.name)}`, `<div class="builder-fields">
          <label>Workout date<input type="date" id="schedule-date" value="${localDayKey()}"></label>
          <button type="button" class="primary" data-action="log-save-schedule" data-value="${value}">Schedule</button></div>
          <p class="entry-error" role="alert" id="plan-session-error"></p>`, focus);
      }
      case 'plan-repeat':
        state.planRecords = routineStore.repeat(value);
        render();
        return showSession('.active-bar');
      case 'plan-finish':
        if (activePersonal().log.exercises.some(exercise => exercise.sets.some(set => set.status === 'pending'))) return confirmEndEarly();
        return finishLogger(value, false);
      case 'plan-session-edit': {
        const session = personalSession(value);
        dialogTrigger = null;
        closeDialog();
        selectTab('routines');
        return openBuilder(sessionPlan(session), session.id);
      }
      case 'plan-save':
        if (builder.progression) {
          const { routineID, version, row, suggestion } = builder.progression;
          state.planRecords = routineStore.acceptProgression(routineID, version.id, row.id, suggestion, value, draft, state.unit);
          closeBuilder();
          return announce(value === 'once' ? 'Edited recommendation queued for the next matching workout.' : 'Edited recommendation saved as a new routine version.');
        }
        state.planRecords = builder.sessionID ? routineStore.editSession(builder.sessionID, draft, state.unit) : routineStore.saveRoutine(draft, state.unit);
        if (!builder.sessionID && state.routineCategory) state.routineCategory = draft.categoryID;
        closeBuilder();
        return announce(builder.sessionID ? 'Workout updated.' : 'Routine saved.');
      case 'plan-category': {
        const category = { id: crypto.randomUUID(), name: document.querySelector('#new-routine-category').value.trim() };
        state.planRecords = routineStore.addCategory(category);
        draft.categoryID = category.id;
        break;
      }
      case 'plan-add-exercise': {
        const exercise = libraryExercise(document.querySelector('#routine-exercise-choice').value);
        if (!exercise) throw new Error('Choose an exercise to add.');
        const row = draftExercise(exercise);
        draft.exercises.push(row);
        builder.expanded.add(row.id);
        builder.search = '';
        break;
      }
      case 'plan-remove-row':
        draft.exercises = draft.exercises.filter(row => row.id !== value);
        draft.groups = draft.groups.map(group => ({ ...group, members: group.members.filter(id => id !== value) }))
          .filter(group => group.members.length >= 2);
        break;
      case 'plan-up':
      case 'plan-down': {
        const index = draft.exercises.findIndex(row => row.id === value);
        const adjacent = draft.exercises[index + (action === 'plan-up' ? -1 : 1)];
        if (adjacent) reorder(draft.exercises, value, adjacent.id);
        break;
      }
      case 'plan-add-work':
      case 'plan-add-warm': {
        const row = draft.exercises.find(item => item.id === value);
        (action === 'plan-add-work' ? row.work : row.warm).push(blankSet());
        break;
      }
      case 'plan-remove-set':
        for (const row of draft.exercises) {
          if (row.work.length > 1) row.work = row.work.filter(block => block.id !== value);
          row.warm = row.warm.filter(block => block.id !== value);
        }
        break;
      case 'plan-group': {
        const group = newGroup(value);
        draft.groups.push(group);
        builder.expanded.add(group.id);
        break;
      }
      case 'plan-remove-group': draft.groups = draft.groups.filter(group => group.id !== value); break;
      default: redraw = false;
    }
    if (redraw) render({ focus });
  } catch (error) { planError(error, focus); }
}

if (keeper.wasOn() && catalog.length) setSampleMode(true);
render({ animate: !boot });
if (!boot) restoreScreen();
wirePlots(main);
if (boot) {
  // The intro plays once per browser tab. A tap or key press skips it.
  let seen = calmMotion.matches;
  try { seen ||= sessionStorage.getItem('setline-intro') === '1'; sessionStorage.setItem('setline-intro', '1'); } catch { /* Play it. */ }
  const leave = () => {
    if (boot.classList.contains('done')) return;
    boot.classList.add('done');
    main.removeAttribute('inert');
    playEntrance();
    restoreScreen();
    setTimeout(() => boot.remove(), calmMotion.matches ? 0 : 450);
  };
  boot.addEventListener('pointerdown', leave);
  document.addEventListener('keydown', leave, { once: true });
  setTimeout(leave, seen ? 0 : Math.max(0, 1500 - performance.now()));
}

systemDark.addEventListener('change', () => { applyAppearance(); renderHeader(); });
window.addEventListener('hashchange', () => {
  if (dialog.open && dialogAction === 'personal-workout') closeDialog();
  selectTab(location.hash.slice(1) || 'today');
});
main.addEventListener('toggle', event => {
  const expanded = event.target.dataset.builderExpand;
  if (expanded && state.builder && event.target.isConnected) {
    if (event.target.open) state.builder.expanded.add(expanded);
    else state.builder.expanded.delete(expanded);
    return;
  }
}, true);

// Steps the body map through the weeks until it reaches the latest one or the screen changes.
let replayTimer = 0;
function playReplay(button) {
  const section = button.closest('[data-replay]'), slider = section.querySelector('[data-replay-week]'), last = Number(slider.max);
  const stop = () => { clearInterval(replayTimer); replayTimer = 0; button.textContent = 'Play'; };
  if (replayTimer) { const own = button.textContent === 'Pause'; stop(); if (own) return; }
  let week = Number(slider.value) >= last ? 0 : Number(slider.value);
  showReplayWeek(section, week);
  button.textContent = 'Pause';
  replayTimer = setInterval(() => {
    if (!section.isConnected) return stop();
    showReplayWeek(section, ++week);
    if (week >= last) stop();
  }, 450);
}

main.addEventListener('input', event => {
  const target = event.target;
  if (target.hasAttribute('data-replay-week')) {
    const button = target.closest('[data-replay]').querySelector('[data-action="replay"]');
    if (button.textContent === 'Pause') playReplay(button);
    return showReplayWeek(target.closest('[data-replay]'), Number(target.value));
  }
  if (target.dataset.tool) {
    state.tools[target.dataset.tool] = target.value;
    if (['load', 'reps'].includes(target.dataset.tool)) main.querySelector('#tool-max').innerHTML = repMaxResult(state.tools, state.unit);
    else main.querySelector('#tool-bar').innerHTML = barResult(state.tools, state.unit);
    return;
  }
  if (state.builder && target.id === 'routine-exercise-search') {
    state.builder.search = target.value;
    document.querySelector('#routine-exercise-choice').innerHTML = exerciseOptions(catalog, state.exercises, target.value);
    return;
  }
  if (state.builder && target.dataset.planField && target.tagName === 'INPUT' && target.type !== 'checkbox') {
    planField(target)[target.dataset.planField] = target.value;
    return;
  }
  if (event.target.id !== 'exercise-search') return;
  state.exerciseQuery.name = event.target.value;
  document.querySelector('#exercise-results').innerHTML = renderSearchResults(catalog, state.exercises, state.exerciseQuery);
});

main.addEventListener('change', event => {
  const target = event.target;
  if (target.hasAttribute('data-tool-lift')) {
    if (!target.value) return;
    state.tools.working = target.value;
    main.querySelector('[data-tool="working"]').value = target.value;
    main.querySelector('#tool-bar').innerHTML = barResult(state.tools, state.unit);
    return;
  }
  if (target.hasAttribute('data-lift-choice') || target.hasAttribute('data-lift-setup')) {
    const chooser = target.hasAttribute('data-lift-choice') ? 'choice' : 'setup';
    Object.assign(state.analyticsView, chooser === 'choice' ? { exercise: target.value, setup: null } : { setup: target.value });
    return render({ focus: `[data-lift-${chooser}]`, animate: true });
  }
  if (target.hasAttribute('data-history-filter')) {
    state.historyView.filters[target.dataset.historyFilter] = target.value;
    return render({ focus: `[data-history-filter="${target.dataset.historyFilter}"]` });
  }
  if (target.id === 'routine-category-filter') {
    state.routineCategory = target.value;
    render({ focus: '#routine-category-filter' });
  } else if (state.builder && target.dataset.planMember) {
    const group = planField(target);
    if (target.checked) group.members.push(target.dataset.planMember);
    else group.members = group.members.filter(id => id !== target.dataset.planMember);
    render({ focus: `[data-plan-group="${group.id}"] [data-plan-member="${target.dataset.planMember}"]` });
  } else if (state.builder && target.dataset.planField) {
    const field = target.dataset.planField;
    const record = planField(target);
    record[field] = target.type === 'checkbox' ? target.checked : target.value;
    if (field === 'measurement' || field === 'basis') {
      for (const block of [...record.work, ...record.warm]) {
        block.target = '';
        block.originalTarget = null;
        block.originalText = '';
      }
      render({ focus: `[data-plan-row="${record.id}"] [data-plan-field="${field}"]` });
    } else if (field === 'effort') {
      record.effortValue = '';
      render({ focus: `[data-plan-set="${record.id}"] [data-plan-field="effort"]` });
    }
  } else if (target.hasAttribute('data-exercise-filter')) {
    state.exerciseQuery[target.dataset.exerciseFilter] = target.value;
    document.querySelector('#exercise-results').innerHTML = renderSearchResults(catalog, state.exercises, state.exerciseQuery);
  } else if (target.hasAttribute('data-available-equipment')) {
    if (target.checked) state.availableEquipment.add(target.value);
    else state.availableEquipment.delete(target.value);
    document.querySelector('#substitution-results').innerHTML = renderSubstitutionResults(libraryExercise(state.substituteFor), libraryItems(),
      state.availableEquipment, state.exercises.preferences);
  }
});

function planField(target) {
  const draft = state.builder.draft;
  const groupID = target.closest('[data-plan-group]')?.dataset.planGroup;
  if (groupID) return draft.groups.find(group => group.id === groupID);
  const rowID = target.closest('[data-plan-row]')?.dataset.planRow;
  if (!rowID) return draft;
  const row = draft.exercises.find(entry => entry.id === rowID);
  const blockID = target.closest('[data-plan-set]')?.dataset.planSet;
  return blockID ? [...row.warm, ...row.work].find(block => block.id === blockID) : row;
}

let drag = null;
main.addEventListener('pointerdown', event => {
  const handle = event.target.closest('[data-drag-row]');
  if (!handle || event.button !== 0 || !state.builder) return;
  handle.setPointerCapture(event.pointerId);
  drag = { id: handle.dataset.dragRow, pointer: event.pointerId };
});

main.addEventListener('pointermove', event => {
  if (!drag || event.pointerId !== drag.pointer) return;
  main.querySelector('.drop-target')?.classList.remove('drop-target');
  document.elementFromPoint(event.clientX, event.clientY)?.closest('[data-plan-row]')?.classList.add('drop-target');
});

main.addEventListener('pointerup', event => {
  if (!drag || event.pointerId !== drag.pointer) return;
  const target = document.elementFromPoint(event.clientX, event.clientY)?.closest('[data-plan-row]');
  const from = drag.id;
  drag = null;
  main.querySelector('.drop-target')?.classList.remove('drop-target');
  if (!target || !state.builder || from === target.dataset.planRow) return;
  reorder(state.builder.draft.exercises, from, target.dataset.planRow);
  render({ focus: `[data-drag-row="${from}"]` });
  announce('Exercise moved.');
});

main.addEventListener('pointercancel', () => {
  drag = null;
  main.querySelector('.drop-target')?.classList.remove('drop-target');
});

function selectMuscle(target) {
  const { muscleRegion, muscleSide } = target.dataset;
  state.muscleRegion = state.muscleRegion === muscleRegion ? '' : muscleRegion;
  render({ focus: `[data-muscle-region="${muscleRegion}"][data-muscle-side="${muscleSide === 'list' && state.muscleRegion ? 'front' : muscleSide}"]` });
}

main.addEventListener('keydown', event => {
  const target = event.target.closest('[data-muscle-region]');
  if (target && target.tagName !== 'BUTTON' && (event.key === 'Enter' || event.key === ' ')) {
    event.preventDefault();
    selectMuscle(target);
  }
});

main.addEventListener('error', event => {
  if (!event.target.matches?.('[data-demonstration]')) return;
  const placeholder = document.createElement('p');
  placeholder.className = 'media-placeholder';
  placeholder.textContent = 'No demonstration media available';
  event.target.replaceWith(placeholder);
}, true);

document.addEventListener('click', event => {
  const region = event.target.closest('[data-muscle-region]');
  if (region) {
    selectMuscle(region);
    return;
  }
  const link = event.target.closest('a[href]');
  const tab = link?.getAttribute('href').slice(1);
  if (tabs.some(([id]) => id === tab) && !event.metaKey && !event.ctrlKey && !event.shiftKey && !event.altKey) {
    event.preventDefault();
    selectTab(tab, true);
    return;
  }

  const target = event.target.closest('button[data-action]');
  if (!target) return;
  const { action, value } = target.dataset;
  const focus = `[data-action="${action}"]${value === undefined ? '' : `[data-value="${value}"]`}`;
  if (state.sampleMode && (action.startsWith('data-') || action.startsWith('photos-'))) {
    showDialog('error', 'Sample data', '<p class="dialog-description">Exports, accounts and photos work with your own log. Leave sample data to use them.</p>', dialog.open ? dialogTrigger : focus);
    return;
  }
  if (action.startsWith('data-')) { void portability.action(action.slice(5), value, dialog.open ? dialogTrigger ?? focus : focus); return; }
  if (action.startsWith('plan-')) {
    handlePlanAction(action, value, focus);
    return;
  }
  if (action.startsWith('log-')) {
    handleLogAction(action, value, target, focus);
    return;
  }
  if (action.startsWith('schedule-')) {
    handleScheduleAction(action, value, target, focus);
    return;
  }
  if (action.startsWith('history-')) {
    handleHistoryAction(action, value, target, focus);
    return;
  }
  if (action.startsWith('photos-')) {
    void handlePhotoAction(action, value, focus);
    return;
  }
  if (action.startsWith('progression-')) {
    handleProgressionAction(action, value, focus);
    return;
  }
  if (action.startsWith('analytics-')) {
    const view = state.analyticsView;
    if (action === 'analytics-save') {
      try {
        state.planRecords = routineStore.saveAnalytics(readAnalyticsSettings(main.querySelector('#analytics-options'), state.planRecords.analyticsSettings));
        view.settingsOpen = true;
        render({ focus });
        announce('Chart settings saved.');
      } catch (error) {
        main.querySelector('#analytics-error').textContent = error.message;
      }
    } else {
      if (action === 'analytics-purpose') view.purpose = value;
      if (action === 'analytics-range') view.range = Number(value);
      if (action === 'analytics-lift') { view.exercise = value; view.setup = null; }
      view.settingsOpen = main.querySelector('.analytics-options')?.open ?? false;
      render({ focus, animate: true });
    }
    return;
  }
  switch (action) {
    case 'replay': playReplay(target); break;
    case 'energy-edit': openEnergyEditor(value, focus); break;
    case 'energy-clear': saveEnergyInput(null); break;
    case 'recap-week': {
      const direction = Number(value);
      const day = offsetDay(state.recapWeek ?? today(), direction);
      state.recapWeek = day >= today() ? null : day;
      render({ focus: direction > 0 && !state.recapWeek ? '[data-action="recap-week"][data-value="-7"]' : focus });
      break;
    }
    case 'theme': state.appearance = theme() === 'dark' ? 'light' : 'dark'; savePreferences(); render({ focus }); break;
    case 'appearance': state.appearance = value; savePreferences(); render({ focus }); break;
    case 'transparency': state.opaque = !state.opaque; savePreferences(); render({ focus }); break;
    case 'unit': state.unit = value; state.tools = null; savePreferences(); render({ focus }); break;
    case 'date': state.date = value; render({ focus }); break;
    case 'muscle-context': state.muscleView = value; render({ focus }); break;
    case 'muscle-clear': state.muscleRegion = ''; render({ focus: '[data-action="muscle-context"][aria-pressed="true"]' }); break;
    case 'routine-view': state.routineView = value; state.date = today(); state.calendarAnchor = null; render({ focus, animate: true }); break;
    case 'insight-range': state.insightWeeks = Number(value); render({ focus, animate: true }); break;
    case 'records-more': state.recordLimit += 20; render({ focus: '.record-list' }); break;
    case 'goal-add': showGoal(null, focus); break;
    case 'goal-edit': showGoal(state.planRecords.goals.find(goal => goal.id === value), focus); break;
    case 'goal-remove': {
      const goal = state.planRecords.goals.find(item => item.id === value);
      showDialog('goal-remove', 'Remove this goal?', `<p class="dialog-description">${escapeHTML(goal.name ?? (goal.kind === 'weekly' ? 'Workouts per week' : 'Bodyweight'))}. Your logged training stays.</p><div class="builder-actions"><button type="button" class="primary" data-action="goal-confirm-remove" data-value="${goal.id}">Remove goal</button><button type="button" class="secondary" data-action="close">Keep it</button></div>`, focus);
      break;
    }
    case 'goal-confirm-remove': state.planRecords = routineStore.removeGoal(value); dialogTrigger = '[data-action="goal-add"]'; closeDialog(); render(); announce('Goal removed.'); break;
    case 'exercise-library':
      selectTab('routines');
      state.libraryOpen = true;
      state.exerciseQuery = newExerciseQuery(value);
      render({ scroll: true, focus: '#main' });
      break;
    case 'library-back': state.libraryOpen = false; render({ scroll: true, focus: '#main' }); break;
    case 'exercise-detail': state.exerciseDetail = value; render({ scroll: true, focus: '#main' }); break;
    case 'exercise-back': state.exerciseDetail = state.substituteFor; render({ scroll: true, focus: '#main' }); break;
    case 'exercise-substitute':
      state.substituteFor = value;
      state.availableEquipment = new Set();
      render({ scroll: true, focus: '#main' });
      break;
    case 'substitution-back': state.substituteFor = null; render({ scroll: true, focus: '#main' }); break;
    case 'exercise-favorite':
    case 'exercise-exclude':
      try {
        state.exercises = exerciseStore.togglePreference(value, action === 'exercise-favorite' ? 'favorite' : 'excluded');
        render({ focus });
      } catch {
        showDialog('error', 'Exercise preference', '<p class="dialog-description">The preference could not be saved in this browser.</p>', focus);
      }
      break;
    case 'exercise-add': showExerciseEditor(null, false, focus); break;
    case 'exercise-edit': showExerciseEditor(libraryExercise(value), true, focus); break;
    case 'exercise-variation': showExerciseEditor(libraryExercise(value), false, focus); break;
    case 'sample-mode':
      setSampleMode(!state.sampleMode);
      render({ scroll: true, focus });
      break;
    case 'history':
      if (value === 'sessions' && state.history !== 'sessions') {
        // Open on the latest workout instead of an empty day.
        const view = state.historyView, latest = sessionsByDate(state.planRecords.sessions.filter(item => item.completedAt))[0];
        if (latest && view.day === today() && !state.planRecords.sessions.some(item => dayOf(item) === view.day)) { view.day = dayOf(latest); view.month = view.day; }
      }
      state.history = value;
      if (state.tab !== 'history') { selectTab('history', true); break; }
      render({ focus, animate: true });
      break;
    case 'weight': showWeight(focus, value || state.date); break;
    case 'weight-history': {
      const date = main.querySelector('#history-weight-date');
      if (date.value && date.reportValidity()) showWeight(focus, date.value);
      break;
    }
    case 'weight-target': showDialog('weight-target', 'Bodyweight target', renderWeightTarget(state.user.targetKgPerWeek, state.unit), focus); break;
    case 'active': showSession(focus); break;
    case 'close': closeDialog(); break;
    case 'choose-routine': dialogTrigger = null; if (dialog.open) closeDialog(); state.routineView = 'plans'; selectTab('routines', true); break;
  }
});

function clearDialog() {
  portability.closed();
  dialogAction = null;
  dialogTrigger = null;
  exerciseDraft = null;
  historyEdit = null;
  historyComparison = null;
  photoContext = null;
  photoComparison = null;
  progressionReview = null;
  energyContext = null;
  returnToWorkout = false;
  cancelPhotoPreviews(dialog);
}
// A review opened from the logger goes straight back to it, so the dialog never closes in between.
function closeDialog() {
  if (!returnToWorkout || !activePersonal()) {
    // Saved here because browsers may deliver the close event late.
    if (dialogAction === 'personal-workout') rememberScreen(false);
    return dialog.close();
  }
  clearDialog();
  showSession('.active-bar');
}
dialog.addEventListener('cancel', event => {
  if (event.target !== dialog) return;
  event.preventDefault();
  closeDialog();
});
dialog.addEventListener('close', () => {
  if (dialog.open) return;
  const trigger = dialogTrigger;
  const wasWorkout = dialogAction === 'personal-workout';
  clearDialog();
  if (wasWorkout) rememberScreen(false);
  if (wasWorkout && activePersonal() && state.tab === 'today') render();
  if (trigger) document.querySelector(trigger)?.focus({ preventScroll: true });
});
dialog.addEventListener('change', event => {
  if (dialogAction === 'goal' && event.target.name === 'kind') {
    const kind = event.target.value;
    dialog.querySelector('[data-goal-lift]').hidden = kind !== 'strength';
    dialog.querySelector('[data-goal-unit]').textContent = kind === 'weekly' ? 'Workouts per week' : `Target (${state.unit})`;
    return;
  }
  if (dialogAction === 'portability') { void portability.change(event); return; }
  const field = event.target;
  if (dialogAction === 'progression-detail' && field.form?.id === 'progression-form') {
    updateProgressionFields(field.form);
    return;
  }
  if (dialogAction === 'photos-compare') {
    const side = field.dataset.photoDate;
    const selection = field.dataset.photoChoice;
    if (side && isDay(field.value)) { photoComparison[side] = field.value; photoComparison[side + 'ID'] = null; }
    else if (selection) photoComparison[selection + 'ID'] = field.value;
    else return;
    showPhotoComparison(dialogTrigger);
    dialog.querySelector(side ? `[data-photo-date="${side}"]` : `[data-photo-choice="${selection}"]`)?.focus();
    return;
  }
  if (dialogAction === 'history-edit') {
    if (field.dataset.historyDraft === 'versionID') {
      const base = historyDraft(null, personalVersion(field.value), historyEdit.day, state.unit);
      historyEdit = { ...historyEdit, versionID: field.value, exercises: base.exercises };
      openHistoryEditor(dialogTrigger);
    } else if (field.dataset.historySetField === 'status' || field.dataset.historyInput === 'separateSides') {
      historyEditInput(field);
      const id = field.closest('[data-history-set]').dataset.historySet;
      openHistoryEditor(dialogTrigger);
      const row = [...dialog.querySelectorAll('[data-history-set]')].find(item => item.dataset.historySet === id);
      row?.querySelector(field.dataset.historySetField ? '[data-history-set-field]' : '[data-history-input="separateSides"]')?.focus({ preventScroll: true });
    } else if (field.id === 'history-exercise-choice') {
      const selected = libraryExercise(field.value);
      if (selected) dialog.querySelector('#history-measurement').value = selected.equipment ? 'weight' : 'bodyweight';
    }
    return;
  }
  if (dialogAction === 'history-compare') {
    if (field.id === 'history-other') { historyComparison.other = field.value; historyComparison.scope = ''; }
    if (field.id === 'history-scope') historyComparison.scope = field.value;
    openHistoryComparison(dialogTrigger);
    dialog.querySelector('#' + field.id)?.focus();
    return;
  }
  if (dialogAction === 'schedule-program' && field.id === 'schedule-block-week') {
    openProgram(field.closest('.schedule-program').dataset.blockId, Number(field.value), dialogTrigger);
    dialog.querySelector('#schedule-block-week').focus();
    return;
  }
  if (dialogAction === 'personal-workout' && field.hasAttribute('data-log-rest-edit')) {
    try { applyLoggerChange({ action: 'editRest', setID: field.closest('[data-log-set]').dataset.logSet, value: field.value }); }
    catch (error) { planError(error); }
    return;
  }
  if (dialogAction === 'personal-workout' && field.id === 'log-exercise-choice') {
    const chosen = libraryExercise(field.value);
    if (chosen) dialog.querySelector('#log-measurement').value = chosen.equipment ? 'weight' : 'bodyweight';
    return;
  }
  if (dialogAction !== 'exercise' || !field.checked || !['primary', 'secondary'].includes(field.name)) return;
  const other = field.name === 'primary' ? 'secondary' : 'primary';
  for (const input of field.form.elements) {
    if (input.name === other && input.value === field.value) input.checked = false;
  }
});

dialog.addEventListener('input', event => {
  if (dialogAction === 'history-edit' && historyEdit) {
    historyEditInput(event.target);
    return;
  }
  if (dialogAction !== 'personal-workout') return;
  const target = event.target;
  if (target.id === 'log-exercise-search') {
    dialog.querySelector('#log-exercise-choice').innerHTML = exerciseOptions(catalog, state.exercises, target.value);
    return;
  }
  const field = target.dataset.logField;
  if (!field) return;
  const exerciseID = target.closest('[data-log-exercise]')?.dataset.logExercise;
  const row = target.closest('[data-log-set]');
  const action = row ? 'editSet' : field;
  try {
    applyLoggerChange({ action, exerciseID, setID: row?.dataset.logSet, field,
      value: target.type === 'checkbox' ? target.checked : target.value }, { refresh: false });
    if (row) {
      row.classList.replace('planned', 'edited');
      row.querySelector('.log-badge').textContent = 'Edited';
      paintWorkoutRow(row, activePersonal());
    }
    dialog.querySelector('#plan-session-error').textContent = '';
  } catch (error) { planError(error); }
});
main.addEventListener('submit', event => {
  if (event.target.id !== 'score-weights') return;
  event.preventDefault();
  const output = event.target.querySelector('#score-weights-error');
  try {
    const values = new FormData(event.target);
    const weights = Object.fromEntries(Object.keys(defaultScoreWeights).map(key => [key, Number(values.get(key))]));
    state.planRecords = routineStore.saveScoreWeights(weights);
    output.textContent = 'Score weights saved.';
  } catch (error) { output.textContent = error.message; }
});
dialog.addEventListener('submit', event => {
  event.preventDefault();
  if (dialogAction === 'portability') { void portability.submit(event); return; }
  if (dialogAction === 'goal') {
    try { saveGoal(event.target); }
    catch (error) { dialog.querySelector('#goal-error').textContent = error.message; }
    return;
  }
  if (dialogAction === 'energy' && event.target.id === 'energy-form') {
    const values = new FormData(event.target);
    saveEnergyInput({ activity: values.get('activity'), minutes: Number(values.get('minutes').trim().replace(',', '.')) });
    return;
  }
  if (dialogAction === 'progression-detail' && event.target.id === 'progression-form' && progressionReview) {
    const { routineID, version, row } = progressionReview;
    try {
      const rule = readProgressionRule(event.target, state.unit, progressionRule(state.planRecords, row));
      state.planRecords = routineStore.saveProgressionRule(routineID, version.id, row.id, rule);
      showProgressionReview(routineID, row.id, dialogTrigger, true, version.id);
      dialog.querySelector('#progression-form button')?.focus();
      announce('Progression rule saved.');
    } catch (error) { dialog.querySelector('#progression-rule-error').textContent = error.message; }
    return;
  }
  if (dialogAction === 'weight-target') {
    const input = dialog.querySelector('#weight-target-input');
    if (!input.reportValidity()) return;
    try {
      const unchanged = input.value === event.target.dataset.original;
      const value = unchanged ? state.user.targetKgPerWeek : input.value ? input.valueAsNumber * kilogramsPerUnit() : null;
      state.user = store.saveWeightTarget(value);
      closeDialog();
      render();
      announce('Target rate saved.');
    } catch (error) { dialog.querySelector('#weight-target-error').textContent = error.message; }
    return;
  }
  if (dialogAction === 'exercise' && exerciseDraft) {
    const { draft, editing } = exerciseDraft;
    try {
      const exercise = readExerciseForm(event.target, draft, editing);
      state.exercises = exerciseStore.saveExercise(exercise, editing);
      state.exerciseDetail = exercise.id;
      state.substituteFor = null;
      dialogTrigger = null;
      closeDialog();
      render({ scroll: true, focus: '#main' });
      announce('Exercise saved.');
    } catch (error) {
      dialog.querySelector('.entry-error').textContent = error.message || 'The exercise could not be saved.';
    }
    return;
  }
  if (dialogAction !== 'weight') return;
  const input = dialog.querySelector('#weight-input');
  if (!input.reportValidity()) return;
  const value = input.valueAsNumber;
  if (!Number.isFinite(value) || value <= 0) return;
  const date = event.target.dataset.day;
  const existing = state.user.entries[date]?.kilograms;
  const kilograms = existing && Math.round(existing / kilogramsPerUnit() * 10) / 10 === value
    ? existing : value * kilogramsPerUnit();
  try {
    state.user = store.saveWeight(date, kilograms);
    closeDialog();
    render();
    announce('Bodyweight saved.');
  } catch {
    dialog.querySelector('#weight-error').textContent = 'Your entry could not be saved in this browser.';
  }
});

document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') return;
  paintPhotoPreviews(main, state.photoLinks);
  if (dialog.open) paintPhotoPreviews(dialog, state.photoLinks);
});
