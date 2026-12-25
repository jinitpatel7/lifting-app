import { escapeHTML } from './exercises.js';

export function muscleInvolvement(exercises) {
  const primary = new Set(exercises.flatMap(exercise => exercise.primary ?? []));
  const secondary = new Set(exercises.flatMap(exercise => exercise.secondary ?? []).filter(group => !primary.has(group)));
  return { primary, secondary };
}

function polygons(part) {
  const points = mirror => part.points.map(([x, y]) => `${mirror ? 120 - x : x},${y}`).join(' ');
  const polygon = mirror => `<polygon points="${points(mirror)}"/>`;
  return polygon(false) + (part.mirror ? polygon(true) : '');
}

const figure = (anatomy, side, label, describe, selected) => `<figure class="atlas-figure">
    <svg viewBox="4 2 112 232" role="group" aria-label="${label} muscle diagram">
      <g class="atlas-neutral" aria-hidden="true">${anatomy.neutral.map(polygons).join('')}</g>
      ${anatomy[side].map(part => {
        const { emphasis, detail } = describe(part.group);
        return `<g class="atlas-region ${emphasis}" tabindex="0" role="button" aria-pressed="${part.group === selected}"
          aria-label="${escapeHTML(`${label}: ${anatomy.regions[part.group]?.name}${detail ? ', ' + detail : ''}`)}"
          data-muscle-region="${part.group}" data-muscle-side="${side}">${polygons(part)}</g>`;
      }).join('')}
    </svg><figcaption>${label}</figcaption></figure>`;

// Small static figure for cards and exercise pages.
export function miniMap(anatomy, { primary, secondary }) {
  if (!anatomy) return '';
  const names = groups => [...groups].map(group => anatomy.regions[group]?.name).filter(Boolean).join(', ');
  const side = key => `<svg viewBox="4 2 112 232" aria-hidden="true"><g class="atlas-neutral">${anatomy.neutral.map(polygons).join('')}</g>${anatomy[key].map(part =>
    `<g class="mini-region ${primary.has(part.group) ? 'primary' : secondary.has(part.group) ? 'secondary' : ''}">${polygons(part)}</g>`).join('')}</svg>`;
  return `<span class="mini-map" role="img" aria-label="${escapeHTML('Primary: ' + (names(primary) || 'none') + '. Secondary: ' + (names(secondary) || 'none'))}">${side('front')}${side('back')}</span>`;
}

export const setLevel = sets => !sets ? 0 : sets < 5 ? 1 : sets < 10 ? 2 : sets < 15 ? 3 : 4;
// Plays weekly training over the body. Weeks travel with the markup so the player needs no other state.
export function renderReplay(anatomy, weeks, label) {
  if (!anatomy || weeks.length < 2) return '';
  const data = weeks.map(week => ({ label: label(week.start), sets: week.sets })), last = data.length - 1;
  const side = key => `<svg viewBox="4 2 112 232" aria-hidden="true"><g class="atlas-neutral">${anatomy.neutral.map(polygons).join('')}</g>${anatomy[key].map(part =>
    `<g class="mini-region level-${setLevel(data[last].sets[part.group])}" data-replay-muscle="${part.group}">${polygons(part)}</g>`).join('')}</svg>`;
  return `<section class="replay" data-replay="${escapeHTML(JSON.stringify(data))}"><div class="plot-head"><h2>Body replay</h2><p class="plot-readout" role="status">${escapeHTML(data[last].label)}</p></div>
    <div class="replay-stage">${side('front')}${side('back')}</div>
    <div class="replay-controls"><button type="button" class="secondary" data-action="replay">Play</button><input type="range" min="0" max="${last}" value="${last}" aria-label="Week" aria-valuetext="${escapeHTML(data[last].label)}" data-replay-week></div>
    <p class="heat-key" aria-hidden="true">Sets a week: 0 <i class="level-0"></i><i class="level-1"></i><i class="level-2"></i><i class="level-3"></i><i class="level-4"></i> 15+</p></section>`;
}

export function showReplayWeek(section, index) {
  const week = JSON.parse(section.dataset.replay)[index], slider = section.querySelector('[data-replay-week]');
  slider.value = index;
  slider.setAttribute('aria-valuetext', week.label);
  section.querySelector('.plot-readout').textContent = week.label;
  for (const region of section.querySelectorAll('[data-replay-muscle]')) region.setAttribute('class', `mini-region level-${setLevel(week.sets[region.dataset.replayMuscle])}`);
}

const ago = days => days === 0 ? 'Today' : days === 1 ? '1 day' : days + ' days';

export function renderMuscleMap(anatomy, involvement, selected, { recent = {}, view = 'planned' } = {}) {
  if (!anatomy) return '<section class="surface muscle-card"><h2>Muscle map</h2><p>Muscle diagram unavailable</p></section>';
  const { primary, secondary } = involvement;
  const recovery = view === 'recent';
  const band = days => days == null ? '' : days <= 2 ? 'primary' : days <= 6 ? 'secondary' : 'past-training';
  const describe = group => {
    if (!recovery) {
      const role = primary.has(group) ? 'primary' : secondary.has(group) ? 'secondary' : '';
      return { emphasis: role, detail: role };
    }
    const days = recent[group]?.days;
    return { emphasis: band(days), detail: days == null ? 'no logged sets' : days === 0 ? 'trained today' : `trained ${ago(days)} ago` };
  };
  const groups = Object.keys(anatomy.regions);
  const item = (group, text) => `<li><button type="button" data-muscle-region="${group}" data-muscle-side="list" aria-pressed="${group === selected}"><i class="${describe(group).emphasis}"></i><span>${escapeHTML(anatomy.regions[group].name)}</span><small>${text}</small></button></li>`;
  const listed = recovery ? groups.filter(group => recent[group]).sort((a, b) => recent[b].days - recent[a].days).map(group => item(group, ago(recent[group].days))) :
    [...primary].map(group => item(group, 'Primary')).concat([...secondary].map(group => item(group, 'Secondary')));
  const region = anatomy.regions[selected];
  const key = recovery ? [['primary', '0–2 days'], ['secondary', '3–6 days'], ['past-training', '7+ days'], ['', 'Not trained']] : [['primary', 'Primary'], ['secondary', 'Secondary']];
  return `<section class="surface muscle-stage" aria-labelledby="muscle-title">
    <div class="section-top"><h2 id="muscle-title">${recovery ? 'Days since trained' : 'Today’s targets'}</h2>
      <div class="segmented" role="group" aria-label="Muscle map view">${[['recent', 'Recovery'], ['planned', 'Today']].map(([value, label]) =>
        `<button type="button" aria-pressed="${view === value}" data-action="muscle-context" data-value="${value}">${label}</button>`).join('')}</div></div>
    <div class="stage"><div class="anatomy-atlas">${figure(anatomy, 'front', 'Front', describe, selected)}${figure(anatomy, 'back', 'Back', describe, selected)}<span class="scan" aria-hidden="true"></span></div>
      ${region ? `<div class="map-selection" aria-live="polite"><h3>${escapeHTML(region.name)}</h3><p>${escapeHTML(region.muscles.join(', '))}</p>
        <p><strong>${escapeHTML((text => text ? text[0].toUpperCase() + text.slice(1) : 'Not targeted today')(describe(selected).detail))}</strong></p>
        <button type="button" class="secondary" data-action="exercise-library" data-value="${selected}">Browse ${escapeHTML(region.name.toLowerCase())} exercises</button>
        <button type="button" class="secondary" data-action="muscle-clear">Show all muscles</button></div>` :
        listed.length ? `<ul class="callouts">${listed.join('')}</ul>` : `<p class="map-empty">${recovery ? 'Finish a workout and the muscles you trained light up here.' : 'No planned muscles today.'}</p>`}</div>
    <p class="map-key">${key.map(([name, label]) => `<span><i class="${name}"></i>${label}</span>`).join('')}</p></section>`;
}
