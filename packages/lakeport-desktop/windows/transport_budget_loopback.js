const http=require('http'),cp=require('child_process');
const body=Buffer.alloc(131072,120);body[1]=0;Buffer.from('😀').copy(body,body.length-4);
const server=http.createServer((req,res)=>{res.writeHead(200,{'Content-Length':body.length});res.end(body)});
server.listen(0,'127.0.0.1',()=>{const child=cp.spawn(process.argv[2],['http://127.0.0.1:'+server.address().port+'/'],{stdio:'inherit'});child.on('exit',code=>{server.closeAllConnections();server.close();process.exit(code??1)});});
setTimeout(()=>process.exit(99),30000).unref();
