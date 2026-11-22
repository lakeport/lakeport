// Zero-dependency loopback RFC6455 peer for the WinHTTP backend test.
const net = require('net'), crypto = require('crypto'), cp = require('child_process');
const server = net.createServer(socket => {
  let pending = Buffer.alloc(0), upgraded = false, sent = false, binary = false, pong = false;
  socket.on('error', () => {});
  socket.on('data', chunk => {
    pending = Buffer.concat([pending, chunk]);
    if (!upgraded) {
      const end = pending.indexOf('\r\n\r\n'); if (end < 0) return;
      const key = /sec-websocket-key:\s*([^\r]+)/i.exec(pending.subarray(0,end).toString())[1];
      const accept = crypto.createHash('sha1').update(key+'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
      socket.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+accept+'\r\n\r\n');
      function frame(op,b) { const h=Buffer.alloc(b.length>65535?10:4);h[0]=op;h[1]=b.length>65535?127:126;if(b.length>65535)h.writeBigUInt64BE(BigInt(b.length),2);else h.writeUInt16BE(b.length,2);socket.write(Buffer.concat([h,b])); }
      const text=Buffer.alloc(131072,120);text[1]=0;Buffer.from('😀').copy(text,text.length-4);
      frame(1,text.subarray(0,100001));frame(128,text.subarray(100001));
      const bin=Buffer.alloc(131072,255);bin[0]=0;
      frame(2,bin.subarray(0,100001));frame(128,bin.subarray(100001));
      socket.write(Buffer.from([137,1,120]));
      pending = pending.subarray(end+4); upgraded = true;
    }
    while(pending.length >= 6) {
      const op = pending[0]&15, n = pending[1]&127;
      if(!(pending[1]&128)) throw Error('unmasked client');
      if(pending.length < 6+n) return;
      const text = Buffer.from(pending.subarray(6,6+n));
      for(let i=0;i<n;i++) text[i]^=pending[2+i%4];
      pending = pending.subarray(6+n);
      if(op===1) { if(text.toString()!=='SUB') throw Error('send'); sent=true; }
      if(op===2) { if(!text.equals(Buffer.from([0,255,66,127]))) throw Error('binary send'); binary=true; }
      if(op===10) { if(text.toString()!=='x') throw Error('pong'); pong=true; }
      if(op===8) socket.end();
      if(sent && binary && pong) { sent=binary=pong=false; socket.write(Buffer.from([136,2,3,232])); }
    }
  });
});
server.listen(0,'127.0.0.1',()=>{
  const child=cp.spawn(process.argv[2] || '.\\native_ws_test.exe',['ws://127.0.0.1:'+server.address().port+'/'],{stdio:'inherit'});
  child.on('exit', code=>{server.close(); process.exit(code ?? 1)});
});

setTimeout(() => { console.error("WebSocket test timed out"); process.exit(1); }, 15000).unref();
