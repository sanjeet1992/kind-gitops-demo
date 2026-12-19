// Backend "app" — zero-dependency Node.js API
const http = require('http');
const os = require('os');

const PORT = process.env.PORT || 8080;
const VERSION = process.env.APP_VERSION || 'dev';

const server = http.createServer((req, res) => {
  if (req.url === '/healthz') {
    res.writeHead(200, { 'Content-Type': 'text/plain' });
    return res.end('ok');
  }
  if (req.url.startsWith('/api/hello')) {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    return res.end(JSON.stringify({
      message: 'Namaste from kind backend!',
      version: VERSION,
      pod: os.hostname(),
      time: new Date().toISOString()
    }));
  }
  res.writeHead(404, { 'Content-Type': 'text/plain' });
  res.end('not found');
});

server.listen(PORT, () => console.log(`app listening on :${PORT} (version=${VERSION})`));

// Graceful shutdown — rolling update me request drop na ho
process.on('SIGTERM', () => server.close(() => process.exit(0)));
