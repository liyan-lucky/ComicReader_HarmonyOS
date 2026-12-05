/* Replay every exact query through the same CatalogTitleIndex used by the App. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const catalogPath = process.argv[2];
if (!catalogPath) throw new Error('Usage: node scripts/verify_catalog_title_search.cjs <app-catalog.json>');
const sdkTools = process.env.DEVECO_TOOLS_ROOT || process.env.DEVECO_TOOLS_HOME ||
  'C:/Program Files/Huawei/DevEco Studio/tools';
let ts;
try { ts = require('typescript'); }
catch { ts = require(path.join(sdkTools, 'hvigor/hvigor-ohos-plugin/node_modules/typescript')); }

const indexPath = path.join(__dirname, '../entry/src/main/ets/common/CatalogTitleIndex.ets');
const program = ts.transpileModule(fs.readFileSync(indexPath, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 },
}).outputText;
const m = { exports: {} };
new Function('exports', 'module', program)(m.exports, m);
const categories = Object.values(JSON.parse(fs.readFileSync(catalogPath, 'utf8')).categories);
const index = new m.exports.CatalogTitleIndex();
index.rebuild(categories);
const rows = categories.flatMap(category => category.items);
assert.ok(rows.length >= 30_000);

for (const row of rows) {
  assert.equal(index.find(row.title, 1)[0]?.item.id, row.id, `Exact lookup failed for ${row.title}`);
  assert.equal(index.lookupRoute(m.exports.CATALOG_TITLE_ROUTE + row.id)?.id, row.id);
}
assert.equal(index.find('', 40).length, 0);
assert.equal(index.find('QZ-no-such-title-8547', 40).length, 0);
console.log(`Replayed ${rows.length} exact App title searches without an external search engine.`);
