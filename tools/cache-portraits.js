/* SPDX-License-Identifier: AGPL-3.0-or-later */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

const project = path.resolve(__dirname, '..');
const gameData = path.resolve(process.argv[2] ?? path.join(project, '../chaldea/.build/test-data/game'));
const directory = path.join(project, 'portraits');
const pngHeader = Buffer.from('89504e470d0a1a0a', 'hex');
require(path.join(project, 'catalog.js'));
const catalog = globalThis.BOND_CATALOG;

function records(prefix) {
  const files = fs.readdirSync(gameData).filter((name) => new RegExp(`^${prefix}\\.\\d+\\.json$`).test(name));
  return new Map(files.flatMap((name) => JSON.parse(fs.readFileSync(path.join(gameData, name), 'utf8')))
    .map((card) => [card.id, card.extraAssets]));
}

const servants = records('servants');
const essences = records('craftEssences');
const portraits = [
  ...catalog.servants.map(({id}) => {
    const faces = servants.get(id)?.faces?.ascension ?? {};
    return {name: `svt-${id}.png`, url: faces[1] ?? Object.values(faces)[0]};
  }),
  ...catalog.ces.map(({id}) => {
    const assets = essences.get(id);
    return {name: `ce-${id}.png`, url: assets?.faces?.equip?.[id] ?? assets?.equipFace?.equip?.[id]};
  }),
];

async function cache({name, url}) {
  const destination = path.join(directory, name);
  if (fs.existsSync(destination) && fs.readFileSync(destination).subarray(0, 8).equals(pngHeader)) return;
  if (!url || !/^https:\/\/static\.atlasacademy\.io\/JP\/(?:Faces|EquipFaces)\/[\w@.-]+\.png$/.test(url)) {
    throw new Error('missing public portrait URL');
  }
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      const response = await fetch(url, {redirect: 'error', signal: AbortSignal.timeout(12000)});
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const bytes = Buffer.from(await response.arrayBuffer());
      if (!bytes.subarray(0, 8).equals(pngHeader)) throw new Error('response is not PNG');
      fs.writeFileSync(destination, bytes);
      return;
    } catch (error) {
      if (attempt === 2 || error.message === 'HTTP 404') throw error;
      await new Promise((resolve) => setTimeout(resolve, 500 * (attempt + 1)));
    }
  }
}

async function main() {
  fs.mkdirSync(directory, {recursive: true});
  let index = 0;
  let completed = 0;
  const failures = [];
  async function drain() {
    while (index < portraits.length) {
      const portrait = portraits[index++];
      try {
        await cache(portrait);
        completed++;
      } catch (error) {
        failures.push(`${portrait.name}: ${error.message}`);
      }
    }
  }
  await Promise.all(Array.from({length: 10}, drain));
  console.log(`Cached ${completed}/${portraits.length} portraits.`);
  if (failures.length) {
    console.error(failures.join('\n'));
    process.exitCode = 1;
  }
}

main().catch((error) => { console.error(error.message); process.exitCode = 1; });
