(function installShadowReference(input) {
  const fixture=input.fixture||input;
  const selected=input.caseIds?fixture.cases.filter(c=>input.caseIds.includes(c.id)):fixture.cases;
  const dpr=devicePixelRatio;
  if(input.expectedDpr!==undefined && input.expectedDpr!==dpr)throw new Error('Actual browser DPR differs; do not synthesize or relabel a DPR reference');
  if(!selected.length)throw new Error('No selected cases');
  document.documentElement.style.cssText='margin:0;padding:0;background:white;';
  document.body.replaceChildren();document.body.style.cssText='margin:0;padding:0;background:white;position:relative;';
  const frame=fixture.frame,columns=input.frameColumns??frame.columns;
  if(!Number.isInteger(columns)||columns<1||columns>frame.columns)throw new Error('Invalid capture packing column count');
  const width=columns*frame.cellWidth,height=Math.ceil(selected.length/columns)*frame.cellHeight;
  const rgba=c=>`rgb(${c[0]} ${c[1]} ${c[2]} / ${c[3]})`;
  const manifest={schema:'lakeport.box-shadow-browser-capture/1',scope:'Actual DOM paint; pixel values must be sampled from the original browser PNG, not Canvas colour conversion',userAgent:navigator.userAgent,dpr,scroll:{x:0,y:0},frame:{x:0,y:0,width,height},cases:[]};
  const root=document.createElement('div');root.style.cssText=`position:relative;width:${width}px;height:${height}px;background:${rgba(frame.pageColor)};overflow:visible;`;document.body.append(root);
  for(let i=0;i<selected.length;i++) {
    const c=selected[i],cell=document.createElement('div'),box=document.createElement('div'),label=document.createElement('div');
    const cx=(i%columns)*frame.cellWidth,cy=Math.floor(i/columns)*frame.cellHeight;
    cell.style.cssText=`position:absolute;left:${cx}px;top:${cy}px;width:${frame.cellWidth}px;height:${frame.cellHeight}px;overflow:visible;`;
    label.textContent=c.id;label.style.cssText='position:absolute;left:8px;top:5px;font:12px sans-serif;color:#334155;';cell.append(label);
    const fraction=c.originFraction||[0,0];
    box.style.cssText=`position:absolute;box-sizing:border-box;left:${frame.boxX+fraction[0]}px;top:${frame.boxY+fraction[1]}px;width:${c.width}px;height:${c.height}px;padding:0;border-style:solid;border-color:${rgba(c.borderColor)};border-width:${c.border.map(v=>v+'px').join(' ')};border-radius:${c.radiusX.map(v=>v+'px').join(' ')} / ${c.radiusY.map(v=>v+'px').join(' ')};background:${rgba(c.background)};`;
    const shadow=c.shadows.map(s=>`${s.inset?'inset ':''}${s.x}px ${s.y}px ${s.blur}px ${s.spread}px ${rgba(s.color)}`).join(', ');
    if(!CSS.supports('box-shadow',shadow))throw new Error('Unexpected browser syntax rejection: '+c.id);
    box.style.boxShadow=shadow;cell.append(box);root.append(cell);
    const rect=box.getBoundingClientRect(),style=getComputedStyle(box);
    manifest.cases.push({id:c.id,box:{x:rect.x,y:rect.y,width:rect.width,height:rect.height},computed:{boxShadow:style.boxShadow,borderRadius:style.borderRadius,borderWidths:[style.borderTopWidth,style.borderRightWidth,style.borderBottomWidth,style.borderLeftWidth],backgroundColor:style.backgroundColor},samples:fixture.probes.map(p=>{const x=Math.floor((rect.x+p.x)*dpr),y=Math.floor((rect.y+p.y)*dpr);return {id:p.id,device:{x,y},cssCenter:{x:(x+.5)/dpr,y:(y+.5)/dpr}};})});
  }
  scrollTo(0,0);
  return manifest;
})
