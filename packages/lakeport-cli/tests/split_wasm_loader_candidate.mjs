/** Historical research API; execution now uses the shipped loader implementation.
 * Compatibility names keep the original controlled/actual transcript gates usable.
 */
import {createSplitWasmHook} from '../web-runtime/split-wasm-loader.mjs';
export {admitSplitManifest as admitCandidateSplitManifest,
  parsePlaceholderMap as parseCandidatePlaceholderMap} from '../web-runtime/split-wasm-loader.mjs';
export function createCandidateSplitHook(...args) {
  const hook = createSplitWasmHook(...args);
  Object.defineProperty(hook, 'candidateMode', {value: 'verified-eager-split-research'});
  return hook;
}
