/* SPDX-License-Identifier: AGPL-3.0-or-later */
'use strict';

const fs = require('node:fs/promises');
const path = require('node:path');
const catalogPath = path.resolve(__dirname, '..', 'catalog.js');
const source = 'https://api.atlasacademy.io/repo/CN/master/mstSvtCostume.json';

async function readCostumes(file) {
  if (file) return JSON.parse(await fs.readFile(file, 'utf8'));
  const response = await fetch(source, {signal: AbortSignal.timeout(30000)});
  if (!response.ok) throw new Error(`国服灵衣资料 HTTP ${response.status}`);
  return response.json();
}

async function main() {
  const costumes = await readCostumes(process.argv[2]);
  if (!Array.isArray(costumes) || !costumes.some((row) => row.svtId === 800100 && row.id === 11)) {
    throw new Error('国服灵衣资料缺失或格式不符。');
  }
  const opensAt = new Map(costumes.map((row) => {
    if (![row.svtId, row.id, row.openedAt].every(Number.isSafeInteger)) throw new Error('国服灵衣资料包含无效的开放时间或 ID。');
    return [`${row.svtId}/${row.id}`, row.openedAt];
  }));
  require(catalogPath);
  const catalog = globalThis.BOND_CATALOG;
  let matched = 0;
  for (const person of catalog.servants) {
    for (const variant of Object.values(person.variants)) {
      if (!variant.costumeId) continue;
      variant.cnOpensAt = opensAt.get(`${person.id}/${variant.costumeId}`) ?? null;
      if (variant.cnOpensAt != null) matched++;
    }
  }
  await fs.writeFile(catalogPath, `globalThis.BOND_CATALOG = ${JSON.stringify(catalog)};\n`, 'utf8');
  console.log(`已更新 ${matched} 套收录于国服的灵衣及其开放时间。`);
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
