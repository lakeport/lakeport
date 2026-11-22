/**
 * Canonical web motion runtime re-export.
 * Single source of truth lives in `packages/lakeport-virtual/native/web/motion.js`
 * so `lakeport build web` (which copies `native/web/` verbatim) and `lakeport-web`
 * stay deduplicated and always in sync.
 */
export * from '../../lakeport-virtual/native/web/motion.js';
