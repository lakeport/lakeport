// Browser-owned expected values from the actual generated CSS. No native colour math.
window.collectPlaceholderReferences = function () {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 1;
  const ctx = canvas.getContext('2d', {colorSpace:'srgb',willReadFrequently:true});
  if (!ctx) throw new Error('sRGB Canvas2D unavailable');
  const rows = [];
  for (const tag of ['input','textarea']) {
    for (const candidate of window.placeholderCandidates) {
      const element = document.createElement(tag);
      element.className = candidate;
      element.placeholder = 'Placeholder sample';
      element.style.color = 'rgb(18, 52, 86)';
      document.body.append(element);
      const pseudo = getComputedStyle(element,'::placeholder');
      const owner = getComputedStyle(element);
      ctx.clearRect(0,0,1,1);
      ctx.globalAlpha = 1;
      ctx.fillStyle = '#ff00ff';
      ctx.fillStyle = pseudo.color;
      ctx.fillRect(0,0,1,1);
      const rgba = [...ctx.getImageData(0,0,1,1,{colorSpace:'srgb'}).data];
      const opacity = Number(pseudo.opacity);
      ctx.clearRect(0,0,1,1);
      ctx.globalAlpha = opacity;
      ctx.fillRect(0,0,1,1);
      const effectiveRgba = [...ctx.getImageData(0,0,1,1,{colorSpace:'srgb'}).data];
      rows.push({candidate,tag,computedColor:pseudo.color,pseudoOpacity:pseudo.opacity,
        ownerColor:owner.color,canvasFillStyle:ctx.fillStyle,rgba,effectiveRgba,
        cssColorSupported:CSS.supports('color',pseudo.color)});
      element.remove();
    }
  }
  return {schema:'lakeport.browser-placeholder-colours.v1',
    scope:'Computed placeholder colour and 1px Canvas2D sRGB conversion, not glyph/native rendered parity.',
    userAgent:navigator.userAgent,devicePixelRatio,viewport:{width:innerWidth,height:innerHeight},
    colorScheme:matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light',
    gamut:{srgb:matchMedia('(color-gamut: srgb)').matches,p3:matchMedia('(color-gamut: p3)').matches,rec2020:matchMedia('(color-gamut: rec2020)').matches},
    canvasContextAttributes:ctx.getContextAttributes?.() ?? null,
    ownerControlColor:'rgb(18, 52, 86)',rows};
};
