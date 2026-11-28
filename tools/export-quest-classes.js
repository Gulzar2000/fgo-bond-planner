/* SPDX-License-Identifier: AGPL-3.0-or-later */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

const project = path.resolve(__dirname, '..');
const game = path.resolve(process.argv[2] ?? path.join(project, '../chaldea/.build/test-data/game'));
const directory = path.join(project, 'class-icons');
const files = fs.readdirSync(game);
const load = (name) => JSON.parse(fs.readFileSync(path.join(game, name), 'utf8'));
const chunks = (stem) => files.filter((name) => new RegExp(`^${stem}\\.\\d+\\.json$`).test(name)).flatMap(load);
const phases = {};
const classes = load('constData.json').classInfo;
const grandClasses = new Set(load('grandGraphs.json').flatMap(({details}) => details.map((detail) => detail.grandClassId)));
const labels = Object.assign({}, ...chunks('mappingData').map((data) => data.enums?.svt_class), load('mappingPatch.json').enums?.svt_class);
const base = 'https://static.atlasacademy.io/';
const pngSignature = Buffer.from('89504e470d0a1a0a', 'hex');
const standardNames = ['剑士', '弓兵', '枪兵', '骑兵', '魔术师', '暗匿者', '狂战士', '盾兵', '裁定者', 'Alter Ego', '复仇者'];

function classLabel(id) {
  if (id >= 10001 && id <= 10007) return `冠位${standardNames[id - 10001]}`;
  const name = standardNames[id - 1] ?? labels[id]?.CN ?? classes[id]?.name;
  return !name || name === 'UNKNOWN' || name === '？' ? '未知职阶' : name;
}

function addPhase(id, phase, classIds) {
  const ids = [...new Set((classIds ?? []).filter((value) => Number.isSafeInteger(value) && value > 0))];
  if (ids.length) phases[`${id}/${phase}`] = ids;
}

for (const entry of chunks('questPhaseDetails')) addPhase(entry.questId, entry.phase, entry.classIds);
for (const entry of chunks('questPhases')) addPhase(entry.id, entry.phase, entry.classIds);

function classIconPath(id) {
  if (id >= 10001 && id <= 10007 && !grandClasses.has(id)) {
    return `file/aa-fgo-extract-jp/GrandServantList/DownloadGrandServantListAtlas1/icon_class_off${String(id - 10000).padStart(3, '0')}.png`;
  }
  let icon = classes[id]?.iconImageId ?? 12;
  if ([13, 14, 15, 16, 18, 19].includes(id)) icon = 12;
  // Chaldea's quest list passes rarity 3 for the silver class icon.
  return `JP/ClassIcons/class${icon === 17 ? 3 : 2}_${icon}.png`;
}

async function download(asset) {
  const response = await fetch(new URL(asset, base), {redirect: 'error', signal: AbortSignal.timeout(15000)});
  if (!response.ok) throw Error(`${asset}: HTTP ${response.status}`);
  const bytes = Buffer.from(await response.arrayBuffer());
  if (!bytes.subarray(0, 8).equals(pngSignature)) throw Error(`${asset}: invalid PNG`);
  return bytes;
}

async function main() {
  const ids = [...new Set(Object.values(phases).flat())].sort((a, b) => a - b);
  const icons = {};
  const cache = new Map();
  fs.mkdirSync(directory, {recursive: true});
  let current = 0;
  async function worker() {
    while (current < ids.length) {
      const id = ids[current++];
      const file = `class-${id}.png`;
      const destination = path.join(directory, file);
      const asset = classIconPath(id);
      icons[id] = {file, label: classLabel(id)};
      if (fs.existsSync(destination) && fs.readFileSync(destination).subarray(0, 8).equals(pngSignature)) continue;
      if (!cache.has(asset)) cache.set(asset, download(asset));
      fs.writeFileSync(destination, await cache.get(asset));
    }
  }
  await Promise.all(Array.from({length: 6}, worker));
  fs.writeFileSync(path.join(project, 'quest-classes.js'), `globalThis.BOND_QUEST_CLASSES = ${JSON.stringify({phases, icons})};\n`);
  console.log(`Exported ${Object.keys(phases).length} phase class lists and ${ids.length} class icons.`);
}

main().catch((error) => { console.error(error.message); process.exitCode = 1; });
