import { escapeHTML as html } from './exercises.js';
import { barbell } from './charts.js';
import { repMax, repTable, standardGear, warmupSets } from './lifting-tools.js';
import { parsePlates, plateOptions } from './workout-tools.js';

const show = value => String(Number(value.toFixed(2)));
const parse = text => String(text).trim() ? Number(String(text).trim().replace(',', '.')) : NaN;
const input = (label, name, value, mode = 'decimal') => `<label>${label}<input data-tool="${name}" aria-label="${label}" inputmode="${mode}" autocomplete="off" value="${html(value)}"></label>`;

// The most recent bar and plates saved in the workout logger, for the unit in use.
export function savedGear(sessions, unit) {
  for (const session of [...sessions].sort((a, b) => b.startedAt.localeCompare(a.startedAt))) {
    const profile = Object.values(session.log?.loadProfiles ?? {}).find(item => item.unit === unit && item.plates?.length && item.bar != null);
    if (profile) return { bar: String(profile.bar), plates: profile.plates.map(plate => plate.weight + 'x' + plate.count).join(', '), saved: true };
  }
  return standardGear[unit];
}
export const defaultTools = (sessions, unit) => ({ load: unit === 'lb' ? '225' : '100', reps: '5', working: unit === 'lb' ? '225' : '100', ...savedGear(sessions, unit) });

export function repMaxResult(tools, unit) {
  const max = repMax(parse(tools.load), parse(tools.reps));
  if (!max) return '<p class="builder-hint">Enter a weight and 1 to 10 reps.</p>';
  return `<p class="hero-number"><b>${show(Math.round(max * 10) / 10)}</b> ${unit} estimated 1RM</p>
    <ol class="rep-table">${repTable(max).map(row => `<li><span>${row.reps} ${row.reps === 1 ? 'rep' : 'reps'}</span><i aria-hidden="true"><b style="width:${row.percent}%;--i:${row.reps}"></b></i><strong>${show(Math.round(row.load * 10) / 10)} ${unit}</strong><small>${Math.round(row.percent)}%</small></li>`).join('')}</ol>`;
}

export function barResult(tools, unit) {
  const working = parse(tools.working), bar = parse(tools.bar);
  if (!(working > 0) || !(bar >= 0)) return '<p class="builder-hint">Enter a working weight and bar weight.</p>';
  try {
    const plates = parsePlates(tools.plates);
    const options = plateOptions(bar, plates, working);
    if (!options) return '<p class="builder-hint">Enter a smaller weight.</p>';
    const near = [options.lower, options.upper].filter(value => value != null);
    const top = options.exact ? `${barbell(options.plates, bar, unit)}<p class="bar-caption"><strong>${show(working)} ${unit}</strong> ${options.plates.length ? `Load ${options.plates.map(show).join(' + ')} on each side` : 'Empty bar'}</p>` :
      `<p class="builder-hint">These plates can’t make ${show(working)} ${unit}. Closest: ${near.map(value => `${show(value)} ${unit}`).join(' or ') || 'none'}.</p>`;
    const sets = warmupSets(working, bar, plates);
    return `${top}<h3>Warm-up</h3>${sets.length ? `<ol class="warmup-list">${sets.map(set => `<li><strong>${show(set.load)} ${unit} × ${set.reps}</strong>${barbell(set.plates, bar, unit)}</li>`).join('')}</ol>
      <p class="builder-hint">Ramps from the bar through about 40, 55, 70 and 85% of your working weight, rounded to plates you have.</p>` : '<p class="builder-hint">This weight is light enough to start without a ramp.</p>'}`;
  } catch (error) { return `<p class="entry-error" role="alert">${html(error.message)}</p>`; }
}

export function renderTools(tools, unit, lifts) {
  return `<div class="page-heading"><h1>Tools</h1></div><div class="tool-grid">
    <section class="surface settings-card"><h2>Load the bar</h2><div class="builder-fields">
      ${lifts.length ? `<label>Fill from a lift<select data-tool-lift aria-label="Fill from a lift"><option value="">Choose a recent lift</option>${lifts.map(lift => `<option value="${html(lift.load)}">${html(`${lift.name}, ${lift.load} ${unit}`)}</option>`).join('')}</select></label>` : ''}
      ${input(`Working weight (${unit})`, 'working', tools.working)}${input(`Bar weight (${unit})`, 'bar', tools.bar)}${input('Plates you have, weight × pairs', 'plates', tools.plates, 'text')}</div>
      <p class="builder-hint">${tools.saved ? 'Using the bar and plates saved in your workout log.' : 'Using a standard plate set. Edit it to match your gym.'}</p>
      <div id="tool-bar" aria-live="polite">${barResult(tools, unit)}</div></section>
    <section class="surface settings-card"><h2>Rep max</h2><div class="builder-fields">${input(`Weight lifted (${unit})`, 'load', tools.load)}${input('Reps', 'reps', tools.reps, 'numeric')}</div>
      <div id="tool-max" aria-live="polite">${repMaxResult(tools, unit)}</div><p class="builder-hint">Epley formula, the same one Analytics uses. It assumes a hard set, and gets less reliable as reps climb.</p></section></div>`;
}
