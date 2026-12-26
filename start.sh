#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
export PORT
DIST_DIR="$PROJECT_DIR/dist"

run_timed() {
  /usr/bin/time -p "$@"
}

run_timed mkdir -p "$DIST_DIR"

if [[ -f "$PROJECT_DIR/package.json" ]]; then
  if [[ ! -d "$PROJECT_DIR/node_modules" ]]; then
    if [[ -f "$PROJECT_DIR/package-lock.json" ]]; then
      run_timed npm ci --no-audit --no-fund
    else
      run_timed npm install --no-audit --no-fund
    fi
  fi
  if run_timed node -e 'const p=require(process.argv[1]); process.exit(p.scripts?.build ? 0 : 1)' "$PROJECT_DIR/package.json"; then
    run_timed npm run build
  fi
  if [[ -f "$DIST_DIR/index.html" ]]; then
    :
  elif [[ -f "$PROJECT_DIR/index.html" ]]; then
    run_timed node --input-type=module - "$PROJECT_DIR" "$DIST_DIR" <<'NODE'
import { cp, mkdir } from 'node:fs/promises'
import { join } from 'node:path'
const [source, output] = process.argv.slice(2)
await mkdir(output, { recursive: true })
for (const name of await (await import('node:fs/promises')).readdir(source)) {
  if (['.git', 'node_modules', 'dist'].includes(name)) continue
  if (name === 'index.html' || !name.startsWith('.')) {
    await cp(join(source, name), join(output, name), { recursive: true, force: true })
  }
}
NODE
  else
    echo "Build did not produce $DIST_DIR/index.html, and no root index.html exists." >&2
    exit 1
  fi
elif [[ -f "$PROJECT_DIR/index.html" ]]; then
  run_timed node --input-type=module - "$PROJECT_DIR" "$DIST_DIR" <<'NODE'
import { cp, mkdir, readdir } from 'node:fs/promises'
import { join } from 'node:path'
const [source, output] = process.argv.slice(2)
await mkdir(output, { recursive: true })
for (const name of await readdir(source)) {
  if (['.git', 'node_modules', 'dist'].includes(name) || name.startsWith('.')) continue
  await cp(join(source, name), join(output, name), { recursive: true, force: true })
}
NODE
else
  echo 'No package.json or index.html found; creating a diagnostic static page so the preview can report the missing app source.' >&2
  run_timed tee "$DIST_DIR/index.html" >/dev/null <<'HTML'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <meta name="theme-color" content="#11130f">
  <title>PlayGround · Build entry point missing</title>
  <style>
    :root{color-scheme:dark;font-family:Inter,ui-sans-serif,system-ui,-apple-system,"Segoe UI",sans-serif;background:#11130f;color:#f2f0e8}*{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;padding:28px;background:radial-gradient(ellipse at 50% 0%,#353222 0,transparent 53%),#11130f}.card{width:min(760px,100%);padding:clamp(28px,7vw,64px);border:1px solid #5b5034;border-radius:24px;background:linear-gradient(145deg,#1c1e18,#151611);box-shadow:0 28px 90px #0008}.eyebrow{color:#d7b66b;text-transform:uppercase;letter-spacing:.2em;font-size:.72rem;font-weight:750}.mark{font-size:clamp(2.5rem,9vw,5.2rem);line-height:.98;letter-spacing:-.07em;margin:22px 0}.mark span{color:#d7b66b}.rule{height:1px;background:#ffffff1a;margin:28px 0}.message{max-width:48ch;color:#c4c2b8;line-height:1.7}.status{display:inline-flex;align-items:center;gap:10px;margin-top:18px;padding:10px 14px;border:1px solid #735b31;border-radius:999px;color:#e6ca8a;font-size:.84rem}.dot{width:8px;height:8px;border-radius:50%;background:#d5a843;box-shadow:0 0 15px #d5a843}.foot{margin-top:30px;color:#77786e;font-size:.78rem;letter-spacing:.04em}
  </style>
</head>
<body><main class="card"><div class="eyebrow">PlayGround · Preview</div><h1 class="mark">The next adventure<br><span>starts here.</span></h1><div class="rule"></div><p class="message">The preview server is running, but this project has no app entry point yet. Add an <code>index.html</code> or a supported <code>package.json</code> build to replace this diagnostic screen.</p><div class="status"><span class="dot"></span>Static preview available</div><div class="foot">BUILD STATUS · SOURCE ENTRY POINT NOT FOUND</div></main></body>
</html>
HTML
fi

if [[ ! -f "$DIST_DIR/index.html" ]]; then
  echo "Static output is missing $DIST_DIR/index.html" >&2
  exit 1
fi

run_timed mkdir -p /home/runner/work/_temp/omgithub-web
run_timed node --input-type=module - "$PROJECT_DIR" "$DIST_DIR" /home/runner/work/_temp/omgithub-web/deployment-output.json <<'NODE'
import { mkdir, writeFile } from 'node:fs/promises'
import { dirname, resolve } from 'node:path'
const [project, directory, metadata] = process.argv.slice(2)
await mkdir(dirname(metadata), { recursive: true })
await writeFile(metadata, JSON.stringify({ project: resolve(project), directory: resolve(directory) }) + '\n')
NODE

echo "Serving $DIST_DIR on 0.0.0.0:$PORT"
run_timed node --input-type=module - "$DIST_DIR" "$PORT" <<'NODE'
import { createReadStream, statSync } from 'node:fs'
import { createServer } from 'node:http'
import { extname, resolve, sep } from 'node:path'
const root = resolve(process.argv[2])
const port = Number(process.argv[3])
const types = { '.html':'text/html; charset=utf-8', '.css':'text/css; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.mjs':'text/javascript; charset=utf-8', '.json':'application/json; charset=utf-8', '.svg':'image/svg+xml', '.png':'image/png', '.jpg':'image/jpeg', '.jpeg':'image/jpeg', '.webp':'image/webp', '.ico':'image/x-icon', '.woff2':'font/woff2' }
const server = createServer((req, res) => {
  let pathname
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname) } catch { res.writeHead(400).end('Bad request'); return }
  const candidate = resolve(root, `.${pathname}`)
  if (candidate !== root && !candidate.startsWith(root + sep)) { res.writeHead(403).end('Forbidden'); return }
  let file = candidate
  try { if (statSync(file).isDirectory()) file = resolve(file, 'index.html') } catch { file = resolve(root, 'index.html') }
  try {
    const info = statSync(file)
    if (!info.isFile()) throw new Error('Not a file')
    res.writeHead(200, { 'Content-Type': types[extname(file).toLowerCase()] || 'application/octet-stream', 'Content-Length': info.size, 'Cache-Control': 'no-cache' })
    createReadStream(file).pipe(res)
  } catch { res.writeHead(404, { 'Content-Type':'text/plain; charset=utf-8' }).end('Not found') }
})
server.listen(port, '0.0.0.0')
for (const signal of ['SIGINT','SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)))
NODE
