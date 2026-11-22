const http = require('http'), cp = require('child_process');
const server = http.createServer((req, res) => {
  if (req.url === '/echo') {
    let body = ''; req.on('data', x => body += x);
    req.on('end', () => {
      res.writeHead(201, {'Content-Type':'application/json', 'X-Resp':'r|1'});
      res.end(JSON.stringify({hdr:req.headers['x-test'] === 'pipe|slash\\ok', echo:JSON.parse(body)}));
    });
  } else if (req.url === '/sse') {
    res.writeHead(200, {'Content-Type':'text/event-stream'});
    res.write('event: delta\r\ndata: hello\r\n\r\n');
    setTimeout(() => res.write('data: world|2\n\n'), 10);
    setTimeout(() => res.end('data: done\n\n'), 20);
  } else if (req.url === '/hang') {
    res.writeHead(200, {'Content-Type':'text/event-stream'});
    res.write('data: ready\n\n');
  } else { res.writeHead(404); res.end(); }
});
server.listen(0, '127.0.0.1', () => {
  const child = cp.spawn(process.argv[2], ['http://127.0.0.1:' + server.address().port], {stdio:'inherit'});
  child.on('error', error => {console.error(error); process.exit(1)});
  child.on('exit', code => {server.closeAllConnections(); server.close(); process.exit(code ?? 1)});
});
setTimeout(() => {console.error('HTTP test timed out'); process.exit(1)}, 20000).unref();
