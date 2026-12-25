'use strict';
const assert = require('node:assert/strict');
const {plan} = require(process.argv[2] || '../engine.js')();
require('../catalog.js');
const base = {mode: 'runs', level: 10, quest: {bond: 1000, ap: 40}, maxCost: 118,
  runLimit: 1, teaCount: 0, multiplier: 2, finishLanterns: true, frontBonus: false,
  eventBonus: true, exact: false, onlyCnSupport: true, grandMax: 0, supplementedCEs: [], excludedServants: []};
function account(servants, ces) {
  return {servants: servants.map(({id, growth}) => ({id, rank: 9, points: growth[8], maxRank: 10, ascension: 4})),
    inventory: ces.map(({id}) => ({id, levels: [1]}))};
}
let seed = 502;
const random = (n) => ((seed = (Math.imul(1664525, seed) + 1013904223) >>> 0) % n);
let matches = 0, cases = 0, lost = 0, optimal = 0;
for (let trial = 0; trial < 40; trial++) {
  const servants = Array.from({length: 5}, (_, i) => ({id: i + 1, name: String(i),
    growth: Array.from({length: 16}, (_, j) => (j + 1) * 4000),
    variants: {4: {cost: 1 + random(5), traits: [1, 2, 3].filter(() => random(7) < 4)}}}));
  const ces = [1, 2, 3].map((id) => ({id: 10 + id, cost: 1 + random(3), cn: true,
    variants: [null, {own: [{team: true, rate: 200, flat: 0, target: [id]}], support: []}]}));
  const data = {servants, ces, rateCap: 5000};
  const player = account(servants, ces);
  if (trial % 2) for (const p of player.servants) p.points += random(3700);
  const config = {...base, slots: [{}, {}], maxCost: 6 + random(6), runLimit: 1 + trial % 2};
  const result = plan(data, player, config);
  const oracle = plan(data, player, {...config, exact: true});
  if (!oracle.proven) continue;
  assert.ok(result.total <= oracle.total);
  cases++;
  if (result.total === oracle.total) matches++;
  lost += oracle.total - result.total;
  optimal += oracle.total;
}
console.log({cases, matches, lost, optimal});
const data = globalThis.BOND_CATALOG;
const servants = data.servants.filter(p => p.variants[4] && p.growth[9] > p.growth[8]);
const ces = data.ces.filter(c => c.variants[1]?.own.some(e => e.rate === 200)).slice(0, 10);
const player = account(servants, ces);
for (const runs of [1, 1000]) {
  const config = {...base, runLimit: runs, slots: [{servant: 100100}, {servant: 100900}, {support: true, ce: '-1:0'}, {}, {}, {}]};
  const start = performance.now();
  const result = plan(data, player, config);
  assert.ok(result.steps.every(row => row.cost <= config.maxCost));
  console.log({people: servants.length, runs, total: result.total, switches: result.switches, ms: Math.round(performance.now() - start)});
}
