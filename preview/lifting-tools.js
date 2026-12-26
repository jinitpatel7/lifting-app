import { plateOptions } from './workout-tools.js';

export const standardGear = { kg: { bar: 20, plates: '25x4, 20x2, 15x2, 10x2, 5x2, 2.5x2, 1.25x2' }, lb: { bar: 45, plates: '45x4, 35x2, 25x2, 10x2, 5x2, 2.5x2' } };

// Epley, matching the estimate used in Progress. A single is its own maximum.
export function repMax(load, reps) {
  if (!(load > 0) || !Number.isInteger(reps) || reps < 1 || reps > 10) return null;
  return reps === 1 ? load : load * (1 + reps / 30);
}
export const loadForReps = (max, reps) => reps === 1 ? max : max / (1 + reps / 30);
export const repTable = max => Array.from({ length: 10 }, (_, index) => ({ reps: index + 1, load: loadForReps(max, index + 1), percent: 100 * loadForReps(max, index + 1) / max }));

const ramp = [[0.4, 8], [0.55, 5], [0.7, 3], [0.85, 2]];
export function warmupSets(working, bar, plates) {
  if (!(working > 0) || !(bar >= 0)) return [];
  const sets = [];
  if (bar > 0 && bar < working) sets.push({ load: bar, reps: 10, plates: [] });
  for (const [share, reps] of ramp) {
    const wanted = Math.round(working * share * 100) / 100;
    const options = plateOptions(bar, plates, wanted);
    if (!options) return [];
    const load = options.exact ? wanted : [options.lower, options.upper].filter(value => value != null)
      .sort((a, b) => Math.abs(a - wanted) - Math.abs(b - wanted))[0];
    if (load == null || load >= working || load <= (sets.at(-1)?.load ?? 0)) continue;
    sets.push({ load, reps, plates: plateOptions(bar, plates, load).plates });
  }
  return sets;
}
