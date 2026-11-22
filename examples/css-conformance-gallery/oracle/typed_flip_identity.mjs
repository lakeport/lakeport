// These functions also run inside the browser through page/locator.evaluate.
// Read committed semantic identity and resolve its actual renderer element.
export function readTypedFlipIdentity(element, session = globalThis.__LAKEPORT__) {
  for (const node of session?.mirror?.nodes?.values() ?? []) {
    if (node.props?.flip && session.renderer.element(node.id) === element) {
      if (typeof node.props.flip.identity !== 'string') throw new Error('Invalid accepted typed FLIP identity');
      return node.props.flip.identity;
    }
  }
  throw new Error('Dragged element has no accepted typed FLIP identity');
}

export function typedFlipReachedLane({identity, lane}, session = globalThis.__LAKEPORT__) {
  if (typeof identity !== 'string' || typeof lane !== 'string') throw new Error('FLIP move requires typed identity and target lane');
  let match = null;
  for (const node of session?.mirror?.nodes?.values() ?? []) {
    if (!node.props?.flip || node.props.flip.identity !== identity) continue;
    if (match) throw new Error(`Ambiguous accepted FLIP identity: ${identity}`);
    match = node;
  }
  if (!match) return false;
  const element = session.renderer.element(match.id);
  return Boolean(element?.isConnected && element.getAttribute('data-lane') === lane);
}
