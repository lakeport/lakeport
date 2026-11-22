// usage: node render.js in.svg out.png width
const {Resvg}=require('@resvg/resvg-js');const fs=require('fs');
const [,,i,o,w]=process.argv;const V=(process.env.LAKEPORT_FONT_SRC||__dirname+'/../fonts/source')+'/';
const r=new Resvg(fs.readFileSync(i),{fitTo:{mode:'width',value:+w},font:{fontFiles:fs.readdirSync(V).filter(f=>f.endsWith('.ttf')).map(f=>V+f),loadSystemFonts:false,defaultFontFamily:'Schibsted Grotesk'}});
fs.writeFileSync(o,r.render().asPng());
