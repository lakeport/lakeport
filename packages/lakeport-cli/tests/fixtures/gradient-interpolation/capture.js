(function installGradientReference(input) {
  const fixture=input.fixture||input,dpr=devicePixelRatio;
  if(input.expectedDpr!==undefined&&input.expectedDpr!==dpr)throw new Error('Actual browser DPR differs; do not relabel or synthesize it');
  if(input.caseIds&&input.caseIds.some(id=>!fixture.cases.some(c=>c.id===id)))throw new Error('Unknown case selection');
  const selected=input.caseIds?fixture.cases.filter(c=>input.caseIds.includes(c.id)):fixture.cases;
  if(!selected.length)throw new Error('Empty capture batch');
  const frame=fixture.frame,columns=input.frameColumns??frame.columns;
  if(!Number.isInteger(columns)||columns<1||columns>frame.columns)throw new Error('Invalid packing column count');
  document.documentElement.style.cssText='margin:0;padding:0;background:white;';document.body.replaceChildren();
  document.body.style.cssText='margin:0;padding:0;background:white;position:relative;';
  const sheet=document.createElement('style');document.body.append(sheet);
  const root=document.createElement('div'),width=columns*frame.cellWidth,height=Math.ceil(selected.length/columns)*frame.cellHeight;
  root.style.cssText=`position:relative;width:${width}px;height:${height}px;background:white;`;document.body.append(root);
  const manifest={schema:'lakeport.gradient-interpolation-browser-capture/1',scope:'Actual DOM gradient paint sampled from original browser PNG; no Canvas colour conversion or native expected-value derivation',userAgent:navigator.userAgent,dpr,scroll:{x:0,y:0},frame:{x:0,y:0,width,height},cases:[],declarationQueries:fixture.declarationQueries.map(q=>({id:q.id,property:'background-image',value:q.value,supported:CSS.supports('background-image',q.value)}))};
  const variables=v=>Object.entries(v).map(([name,value])=>`${name}:${value};`).join('');
  for(let i=0;i<selected.length;i++) {
    const c=selected[i],cell=document.createElement('div'),label=document.createElement('div'),box=document.createElement('div');
    const cx=i%columns*frame.cellWidth,cy=Math.floor(i/columns)*frame.cellHeight,fraction=c.originFraction||[0,0];
    cell.style.cssText=`position:absolute;left:${cx}px;top:${cy}px;width:${frame.cellWidth}px;height:${frame.cellHeight}px;`;
    label.textContent=c.id;label.style.cssText='position:absolute;left:8px;top:8px;font:12px sans-serif;color:#334155;';cell.append(label);
    box.id='gradient-reference-'+i;
    box.style.cssText=`position:absolute;box-sizing:border-box;left:${frame.boxX+fraction[0]}px;top:${frame.boxY+fraction[1]}px;width:${c.width}px;height:${c.height}px;padding:0;border:0;border-radius:0;color:${c.ownerColor};background-color:${c.background};background-image:${c.gradient};`;
    if(!CSS.supports('background-image',c.gradient))throw new Error('Browser rejects required gradient case: '+c.id);
    sheet.sheet.insertRule(`#${box.id}{${variables(c.variables)}}`,sheet.sheet.cssRules.length);
    for(const enhancement of c.enhancements||[])sheet.sheet.insertRule(`@supports ${enhancement.condition}{#${box.id}{${variables(enhancement.variables)}}}`,sheet.sheet.cssRules.length);
    cell.append(box);root.append(cell);
    const rect=box.getBoundingClientRect(),style=getComputedStyle(box);
    if(style.backgroundImage==='none')throw new Error('Required gradient invalid at computed value: '+c.id);
    const names=new Set([...Object.keys(c.variables),...(c.enhancements||[]).flatMap(e=>Object.keys(e.variables))]);
    manifest.cases.push({id:c.id,authoredGradient:c.gradient,box:{x:rect.x,y:rect.y,width:rect.width,height:rect.height},computed:{backgroundImage:style.backgroundImage,backgroundColor:style.backgroundColor,color:style.color,variables:Object.fromEntries([...names].map(n=>[n,style.getPropertyValue(n).trim()]))},enhancements:(c.enhancements||[]).map(e=>({condition:e.condition,supported:CSS.supports(e.condition)})),samples:fixture.probes.map(p=>{const x=Math.floor((rect.x+p.x)*dpr),y=Math.floor((rect.y+p.y)*dpr);return {id:p.id,device:{x,y},cssCenter:{x:(x+.5)/dpr,y:(y+.5)/dpr}};})});
  }
  scrollTo(0,0);return manifest;
})
