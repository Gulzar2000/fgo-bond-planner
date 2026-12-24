/* SPDX-License-Identifier: AGPL-3.0-or-later */
'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  compileTeam, compileQuests, questEventEffects,
  packResultConfig, normalizeStages, packResultRecord, isValidResultRecord, hashFingerprint,
} = require('./data-update');

test('converts split Chaldea team data with signed traits, support suppression and timed CN costumes', () => {
  const servants = Array.from({length: 300}, (_, i) => ({
    id: i + 1, collectionNo: i + 1, name: '从者', classId: 1, rarity: 0, traits: [{id: 2780}], cost: 1,
  }));
  servants[0].profile = {costume: {10130: {id: 11, costumeCollectionNo: 1, name: '衣装'}}};
  servants[0].traitAdd = [{eventId: 7, limitCount: 11, trait: [{id: 202}]}];
  servants[0].extraPassive = [{id: 42, extraPassive: [{num: 1, priority: 1, eventId: 7, startedAt: 1, endedAt: 30}]}];
  const ces = Array.from({length: 30}, (_, i) => ({
    id: 9400000 + i, collectionNo: i + 1, name: '礼装', cost: 12, skills: [{id: 42, num: 1}],
  }));
  const data = {
    servants: [servants], craftEssences: [ces],
    mappingData: [{costume_names: {'衣装': {CN: '灵衣'}}, entity_release: {CN: [9400000]}}], mappingPatch: [{}],
    constData: [{constants: {MAX_FRIEND_SHIP_UP_RATIO: 5000}, userLevel: {1: {maxCost: 118}}}],
    baseSkills: [[{id: 42, functions: [{funcId: 5, svals: [{RateCount: 200, ApplySupportSvt: 0}]}]}]],
    baseFunctions: [[{funcId: 5, funcType: 'servantFriendshipUp', funcTargetType: 'ptFull',
      functvals: [{id: 202, negative: true}], funcquestTvals: [{id: 9}]}]],
  };
  const cnCostumes = [{svtId: 800100, id: 11, openedAt: 1}, {svtId: 1, id: 11, openedAt: 307}];
  const pack = compileTeam(data, cnCostumes, '2026-12-04');
  const effect = {team: true, rate: 200, flat: 0, target: [-202], field: [9]};
  assert.equal(pack.servants[0].rarity, 0);
  assert.deepEqual(pack.servants[0].variants[10130], {cost: 1, traits: [2780], costumeId: 11, name: '灵衣', cnOpensAt: 307});
  assert.deepEqual(pack.ces[0].variants[1], {own: [effect], support: []});
  assert.deepEqual(questEventEffects({event: 7, openedAt: 10, closedAt: 20}, pack.servants), {1: [effect]});
  assert.deepEqual(questEventEffects({event: 8, openedAt: 10, closedAt: 20}, pack.servants), {});
});

test('updates repeatable phases while retaining complete bundled rules when only summaries are available', () => {
  const quests = Array.from({length: 5000}, (_, i) => ({
    id: i + 1, name: `关卡 ${i + 1}`, afterClear: i < 300 ? 'repeatLast' : 'close',
    type: 'free', consume: 20, phases: [1, 2],
  }));
  const pack = compileQuests({
    wars: [[{id: 101, name: '章节', spots: [{quests}]}]],
    questPhases: [[]],
    questPhaseDetails: [[{questId: 1, phase: 2, bond: 1234, classIds: [1], actConsume: 30}]],
    mappingData: [{}], mappingPatch: [{}],
  }, '2026-12-04', {wars: {}, quests: []}, [{id: 1, phase: 2, bond: 1111, field: [9], summaryOnly: true}]);
  assert.deepEqual(pack.phases[0].field, [9]);
  assert.equal(pack.phases[0].bond, 1234);
  assert.equal(pack.phases[0].ap, 30);
  assert.deepEqual(pack.classes['1/2'], [1]);
});

test('packs, validates and normalizes cached result records', () => {
  const config = packResultConfig({
    quest: {id: 100, name: '测试关卡', classLabel: 'Caster', extra: 'ignored'},
    mode: 'runs',
    level: 12,
    lanternTarget: null,
    mustFinishAuto: 1,
    forceGrouping: true,
    memoryMode: 'low',
    formations: [[], []],
  });
  assert.deepEqual(config, {
    quest: {name: '测试关卡', classLabel: 'Caster'},
    mode: 'runs',
    level: 12,
    lanternTarget: null,
    mustFinishAuto: true,
    forceGrouping: true,
    memoryMode: 'low',
    formationCount: 2,
  });

  assert.deepEqual(normalizeStages({
    baseline: 0,
    baselineGrouped: 3,
    fewer: -1,
    fewerGrouped: 1.5,
    unknown: 2,
  }), {baseline: 0, baselineGrouped: 3});

  const record = packResultRecord({
    result: {steps: []},
    config,
    showingFewer: true,
    stages: {baseline: 2, bad: 9},
    fingerprint: 'deadbeef01234567',
    savedAt: 123456,
  });
  assert.equal(record.version, 1);
  assert.equal(record.savedAt, 123456);
  assert.equal(record.showingFewer, true);
  assert.deepEqual(record.stages, {baseline: 2});
  assert.equal(record.fingerprint, 'deadbeef01234567');
  assert.equal(isValidResultRecord(record), true);
  assert.equal(isValidResultRecord({result: {}, config}), false);
  assert.equal(isValidResultRecord(null), false);
});

test('hashFingerprint is deterministic, sensitive to changes and handles non-serializable input', () => {
  const a = hashFingerprint({questKey: '1/2', level: 10, arr: [1, 2]});
  const b = hashFingerprint({questKey: '1/2', level: 10, arr: [1, 2]});
  const c = hashFingerprint({questKey: '1/2', level: 11, arr: [1, 2]});
  assert.match(a, /^[0-9a-f]{16}$/);
  assert.equal(a, b);
  assert.notEqual(a, c);
  const circular = {};
  circular.self = circular;
  assert.equal(hashFingerprint(circular), '');
});
