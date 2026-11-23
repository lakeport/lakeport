// Read-only preflight for the initializer post-build wave. No build invocation.
import {readFileSync} from 'node:fs';
import {computeSourceInputsSnapshot, computeRuntimeAssetsSnapshot, inspectBinarySnapshot,
  sha256File, validateCliBuildReceipt} from '../../../tools/benchmarks/lib/provenance.mjs';

export function verify(repo, cli, receiptPath, manifest, retainedBuildManifestPath = null) {
  if (retainedBuildManifestPath !== null &&
      (typeof retainedBuildManifestPath !== 'string' || !retainedBuildManifestPath.trim()))
    throw new Error('retained build manifest path must be nonempty when supplied');
  const receipt = JSON.parse(readFileSync(receiptPath, 'utf8'));
  const inputPaths = ['packages/lakeport-cli/build.sh', 'packages/lakeport-cli/c', 'packages/lakeport-cli/src'];
  const assetPaths = ['packages/lakeport-cli/web-runtime', 'packages/lakeport-web/host'];
  const source = computeSourceInputsSnapshot({sourceRoot: repo, includedPaths: inputPaths});
  const assets = computeRuntimeAssetsSnapshot({sourceRoot: repo, includedPaths: assetPaths, required: true});
  const binary = inspectBinarySnapshot(cli);
  if (!binary.isFile || source.closureDirty || assets.closureDirty)
    throw new Error('missing CLI or dirty implementation/runtime inputs');
  const result = validateCliBuildReceipt(receipt, {
    expectedCliSha256: binary.sha256, expectedCliSizeBytes: binary.sizeBytes,
    expectedSourceSha: source.gitHead, expectedInputClosureSha256: source.inputTreeSha256,
    expectedInputClosurePaths: inputPaths, expectedRuntimeAssetsSha256: assets.treeSha256,
    expectedRuntimeAssetsPaths: assetPaths, expectedToolchainManifestSha256: sha256File(manifest),
    allowInputClosureReuse: true, requireObservedCapture: true, requireFinal: true, verifyLogFiles: true,
    expectedRetainedBuildManifestPath: retainedBuildManifestPath,
  });
  if (!result.ok) throw new Error(result.errors.join('\n'));
  return {...result, cliSha256: binary.sha256, sourceSha: source.gitHead,
    inputClosureSha256: source.inputTreeSha256, receiptSha256: sha256File(receiptPath)};
}

if (process.argv[1]?.endsWith('check_initializer_cli_receipt.mjs')) {
  try {
    if (![6, 7].includes(process.argv.length)) throw new Error('expected REPO CLI OBSERVED_RECEIPT TOOLCHAIN_MANIFEST [RETAINED_BUILD_MANIFEST]');
    process.stdout.write(JSON.stringify(verify(...process.argv.slice(2))) + '\n');
  } catch (error) {
    console.error('UNRUN: initializer CLI preflight refused: ' + error.message);
    process.exitCode = 2;
  }
}
