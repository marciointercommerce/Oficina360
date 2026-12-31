// Servidor estático mínimo que imita o Cloudflare Pages: aplica web/_headers e
// devolve index.html para rotas do aplicativo.
import http from 'node:http';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../app/build/web');
const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf' };

export async function serve(port = 8080) {
  const headers = Object.fromEntries((await readFile(path.join(root, '_headers'), 'utf8')).split('\n')
    .filter(l => l.startsWith('  ')).map(l => { const i = l.indexOf(':'); return [l.slice(0, i).trim(), l.slice(i + 1).trim()]; }));
  // Única diferença do ambiente publicado: o Supabase local.
  headers['Content-Security-Policy'] = headers['Content-Security-Policy'].replace("connect-src 'self'", "connect-src 'self' http://127.0.0.1:54321");
  delete headers['Strict-Transport-Security'];
  const server = http.createServer(async (req, res) => {
    const p = path.join(root, path.normalize(decodeURIComponent(new URL(req.url, 'http://x').pathname)));
    const send = (b, ext) => { res.writeHead(200, { ...headers, 'content-type': types[ext] ?? 'application/octet-stream' }); res.end(b); };
    try {
      if (!p.startsWith(root) || p === root + '/') throw 0;
      send(await readFile(p), path.extname(p));
    } catch { send(await readFile(path.join(root, 'index.html')), '.html'); }
  });
  await new Promise(r => server.listen(port, '127.0.0.1', r));
  return server;
}
