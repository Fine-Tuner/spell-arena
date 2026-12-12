// 터치 떼기(touchend)가 게임에 전달되는지 확인: 끌고 → 떼고 → 1초 동안 캐릭터가 계속 가는지, 조이스틱 고리가 남는지
import { chromium } from 'playwright-core'
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import http from 'node:http'
const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..')
const OUT = process.argv[2]
fs.mkdirSync(OUT, { recursive: true })
const CHROME = fs.readdirSync(path.join(os.homedir(), 'Library/Caches/ms-playwright')).filter((d) => d.startsWith('chromium-')).sort().reverse()
  .map((d) => path.join(os.homedir(), 'Library/Caches/ms-playwright', d, 'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing')).find((p) => fs.existsSync(p))
const dir = path.join(ROOT, 'build/web')
const server = http.createServer((req, res) => { const f = path.join(dir, new URL(req.url, 'http://x').pathname); if (!fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end() } res.writeHead(200, { 'Content-Type': f.endsWith('.wasm') ? 'application/wasm' : f.endsWith('.js') ? 'text/javascript' : f.endsWith('.html') ? 'text/html' : 'application/octet-stream' }); fs.createReadStream(f).pipe(res) })
await new Promise((ok) => server.listen(0, '127.0.0.1', ok))
const browser = await chromium.launch({ executablePath: CHROME, args: ['--use-angle=metal', '--enable-gpu'] })
const ctx = await browser.newContext({ viewport: { width: 844, height: 390 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true, userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1' })
const page = await ctx.newPage()
const cdp = await ctx.newCDPSession(page)
const logs = []
page.on('console', (m) => logs.push(m.text()))
await page.addInitScript(() => {
  window.__ev = []
  for (const t of ['touchstart', 'touchmove', 'touchend', 'touchcancel', 'pointerdown', 'pointerup', 'mousedown', 'mouseup'])
    window.addEventListener(t, (e) => window.__ev.push(t + (e.changedTouches ? ':' + e.changedTouches.length + '/' + e.touches.length : '')), true)
})
await page.goto(`http://127.0.0.1:${server.address().port}/index.html?args=--offline`)
await new Promise((r) => setTimeout(r, 10000))
const shot = (n) => page.screenshot({ path: path.join(OUT, n), scale: 'css' })
const T = (type, pts) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts })
await shot('0_before.png')
await T('touchStart', [{ x: 100, y: 290, id: 0 }])
await new Promise((r) => setTimeout(r, 50))
await T('touchMove', [{ x: 140, y: 290, id: 0 }])
await new Promise((r) => setTimeout(r, 600))
await shot('1_dragging.png')
await T('touchEnd', [])
await new Promise((r) => setTimeout(r, 100))
await shot('2_after_release_0.1s.png')
await new Promise((r) => setTimeout(r, 1000))
await shot('3_after_release_1.1s.png')
console.log('브라우저 이벤트:', (await page.evaluate(() => window.__ev)).join(' '))
await browser.close(); server.close()
