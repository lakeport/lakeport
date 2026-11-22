#!/usr/bin/env node
// Compare box metrics from Apple and Android oracle result JSON (no font assumptions).
const fs = require('node:fs');
const [applePath, androidPath, outputPath] = process.argv.slice(2);
if (!outputPath) throw new Error('Usage: compare_layout_oracles.cjs apple.json android.json report.json');
const apple = JSON.parse(fs.readFileSync(applePath)).results;
const android = JSON.parse(fs.readFileSync(androidPath)).results;
const differences = [];
let metrics = 0, maxDelta = 0;
for (const [id, result] of Object.entries(apple)) {
  for (const [node, box] of Object.entries(result.nodes)) {
    for (const metric of ['x', 'y', 'width', 'height']) {
      metrics++;
      const other = android[id]?.nodes[node]?.[metric];
      const delta = other === undefined ? null : Math.abs(box[metric] - other);
      if (delta === null || delta > 0.001) {
        maxDelta = Math.max(maxDelta, delta ?? 0);
        differences.push({id, node, metric, apple: box[metric], android: other ?? null, delta});
      }
    }
  }
}
const report = {cases: Object.keys(apple).length, metrics, maxDelta, differences};
fs.writeFileSync(outputPath, JSON.stringify(report, null, 2) + '\n');
console.log(JSON.stringify({cases: report.cases, metrics, maxDelta, differences: differences.length}));
