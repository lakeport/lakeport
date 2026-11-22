(async function diagnoseMidpoint() {
  // Diagnostic only: never replace any frozen gradient reference with this.
  // Each gradient point and flat color-mix use the same normalized progress.
  const t=128.75/256;
  const cases=[
    {id:'oklch',a:'oklch(.65 .000003 30)',b:'oklch(.65 .05 120)'},
    {id:'lch',a:'lch(65 .001 20)',b:'lch(65 20 140)'}
  ];
  document.documentElement.style.cssText='margin:0;padding:0;background:white';
  document.body.replaceChildren();document.body.style.cssText='margin:0;padding:0;background:white';
  const report={scope:'Same-browser gradient versus equivalent color-mix at exact sampled progress; diagnostic, not replacement goldens',t,dpr:devicePixelRatio,viewport:[innerWidth,innerHeight],userAgent:navigator.userAgent,cases:[]};
  for(let i=0;i<cases.length;i++){
    const c=cases[i],row={id:c.id,a:c.a,b:c.b,observations:[]};
    const values=[`linear-gradient(to right in ${c.id},${c.a},${c.b})`,
      `color-mix(in ${c.id},${c.a} ${(1-t)*100}%,${c.b} ${t*100}%)`];
    for(let j=0;j<2;j++){
      const e=document.createElement('div'),x=32+j*320,y=48+i*128;
      e.style.cssText=`position:absolute;left:${x}px;top:${y}px;width:256px;height:64px;background:white;`;
      const property=j?'backgroundColor':'backgroundImage';e.style[property]=values[j];document.body.append(e);
      const computed=getComputedStyle(e),rect=e.getBoundingClientRect();
      row.observations.push({kind:j?'mix':'gradient',authored:values[j],computed:computed[property],
        device:{x:Math.floor((rect.x+128.75)*devicePixelRatio),y:Math.floor((rect.y+32.75)*devicePixelRatio)}});
    }
    report.cases.push(row);
  }
  await new Promise(requestAnimationFrame);await new Promise(requestAnimationFrame);return report;
})()
