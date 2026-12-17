// 웹 빌드를 "폰처럼" 띄워서 실제로 그려진 화면 픽셀로 조작을 검사하는 QA.
//
//   아이폰 가로 화면(844×390, 픽셀 배율 3, 터치)으로 build/web 을 열고 → 혼자 연습(--offline)으로 들어가서
//   1) 제자리: 아무것도 안 할 때 내 캐릭터가 화면에서 떨리는가
//   2) 이동: 조이스틱을 8방향으로 끌면 화면에서 그 방향으로 가는가, 프레임마다 고르게 가는가
//   3) 조준: 화염구 버튼을 8방향으로 끌어 쏘면 화면에서 그 방향으로 날아가는가
//
// 위치는 "그려진 픽셀"로 찾는다: 내 마법사 로브 색 픽셀들의 무게중심, 화염구는 밝은 주황 픽셀의 무게중심.
// 사용법: node tools/web_qa/qa.mjs [저장폴더] [--url=http://...] [--only=idle,move,aim,tap] [--portrait]  (tap = 걷다가 멈춘 뒤 탭 → 바라보는 방향으로 나가나)
//   build/web 을 직접 띄운다 (먼저 godot로 웹 내보내기). --url 을 주면 그 주소(예: 배포된 사이트)를 연다.
import { chromium } from 'playwright-core'
import { PNG } from 'pngjs'
import fs from 'node:fs'
import path from 'node:path'
import http from 'node:http'
import os from 'node:os'

const args = process.argv.slice(2)
const OUT = args.find((a) => !a.startsWith('--')) || path.join(os.tmpdir(), 'spell-web-qa')
const opt = (k) => (args.find((a) => a.startsWith(`--${k}=`)) || '').split('=').slice(1).join('=')
const ONLY = (opt('only') || 'idle,move,aim,tap').split(',')
fs.mkdirSync(OUT, { recursive: true })
const PORTRAIT = args.includes('--portrait')       // 세로로 들고 할 때
const THROTTLE = Number(opt('throttle') || 1)      // CPU 느리게 (폰 성능 흉내, 예: 4)

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..')
const CHROME = fs.readdirSync(path.join(os.homedir(), 'Library/Caches/ms-playwright'))
  .filter((d) => d.startsWith('chromium-')).sort().reverse()
  .map((d) => path.join(os.homedir(), 'Library/Caches/ms-playwright', d,
    'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing'))
  .find((p) => fs.existsSync(p))

// ───────── build/web 정적 서버 ─────────
function serve(dir) {
  const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png' }
  const server = http.createServer((req, res) => {
    const file = path.join(dir, decodeURIComponent(new URL(req.url, 'http://x').pathname))
    if (!file.startsWith(dir) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) {
      res.writeHead(404); res.end(); return
    }
    res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' })
    fs.createReadStream(file).pipe(res)
  })
  return new Promise((ok) => server.listen(0, '127.0.0.1', () => ok(server)))
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

// ───────── 화면 분석 ─────────
// 캔버스(물리 픽셀) 한 장 = {w, h, data(RGBA)}
function centroid(frame, match, box) {
  let sx = 0, sy = 0, n = 0
  const [x0, y0, x1, y1] = box || [0, 0, frame.w, frame.h]
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) {
      const i = (y * frame.w + x) * 4
      if (match(frame.data[i], frame.data[i + 1], frame.data[i + 2])) { sx += x; sy += y; n++ }
    }
  }
  return n ? { x: sx / n, y: sy / n, n } : null
}

// 내 마법사(1번 자리 = 파란 로브) 색. 처음 한 장에서 캐릭터 주변을 샘플링해 실제 색으로 맞춘다
const isRobe = (r, g, b) => b > 150 && b > r + 60 && b > g + 25 && g > 60
// 화염구: 아주 밝은 주황~노랑 (용암보다 밝다)
// (단, HUD의 노란 버튼 색 #ffd84d 는 뺀다: 대기실 "경기 시작" 버튼을 화염구로 착각하지 않게)
const isAccent = (r, g, b) => r > 250 && Math.abs(g - 216) <= 8 && Math.abs(b - 77) <= 8
const isFire = (r, g, b) => r > 245 && g > 140 && b < 120 && g < 235 && !isAccent(r, g, b)

// 내 캐릭터 추적: 처음엔 HUD(오른쪽 아래 버튼·위아래 글자)를 뺀 영역에서, 그 뒤로는 직전 위치 주변에서만 찾는다
function track(frames, match = isRobe, radius = 75) {
  const out = []
  let prev = null
  for (const f of frames) {
    const box = prev
      ? [Math.max(0, Math.round(prev.x - radius)), Math.max(0, Math.round(prev.y - radius)), Math.min(f.w, Math.round(prev.x + radius)), Math.min(f.h, Math.round(prev.y + radius))]
      : PORTRAIT   // 세로 화면은 조작 버튼이 아래에 있어서 위쪽 절반에서만 처음 찾는다 (반사막 아이콘의 파랑을 로브로 착각하지 않게)
        ? [Math.round(f.w * 0.12), Math.round(f.h * 0.08), Math.round(f.w * 0.88), Math.round(f.h * 0.55)]
        : [Math.round(f.w * 0.12), Math.round(f.h * 0.08), Math.round(f.w * 0.7), Math.round(f.h * 0.8)]
    const c = centroid(f, match, box)
    out.push(c)
    if (c) prev = c
  }
  return out
}

function savePng(frame, file, box) {
  const [x0, y0, x1, y1] = box || [0, 0, frame.w, frame.h]
  const png = new PNG({ width: x1 - x0, height: y1 - y0 })
  for (let y = y0; y < y1; y++) {
    frame.data.copy(png.data, ((y - y0) * (x1 - x0)) * 4, (y * frame.w + x0) * 4, (y * frame.w + x1) * 4)
  }
  fs.writeFileSync(file, PNG.sync.write(png))
}

// ───────── 실행 ─────────
const server = opt('url') ? null : await serve(opt('web') || path.join(ROOT, 'build/web'))
const base = opt('url') || `http://127.0.0.1:${server.address().port}/index.html`
const browser = await chromium.launch({ executablePath: CHROME, headless: !args.includes('--headed'),
  args: ['--use-angle=metal', '--enable-gpu', '--ignore-gpu-blocklist'] })
const context = await browser.newContext({
  viewport: PORTRAIT ? { width: 390, height: 844 } : { width: 844, height: 390 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true,
  userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
})
const page = await context.newPage()
const cdp = await context.newCDPSession(page)
const logs = []
page.on('console', (m) => logs.push(m.text()))

// 화면을 읽을 수 있게: WebGL 그리기 버퍼를 지우지 않게 하고, 매 프레임(그린 직후) 필요한 영역만 복사해 둔다
await page.addInitScript(() => {
  const orig = HTMLCanvasElement.prototype.getContext
  HTMLCanvasElement.prototype.getContext = function (type, attrs) {
    if (type === 'webgl2' || type === 'webgl') attrs = Object.assign({}, attrs, { preserveDrawingBuffer: true })
    return orig.call(this, type, attrs)
  }
  window.__qa = { frames: [], recording: false, times: [] }
  const grab = () => {
    const q = window.__qa
    if (q.recording) {
      const c = document.querySelector('canvas')
      const off = q.off || (q.off = document.createElement('canvas'))
      const W = Math.round(c.width / 2), H = Math.round(c.height / 2)   // 절반 크기로 (캡처 부담 줄이기)
      off.width = W; off.height = H
      const g = off.getContext('2d', { willReadFrequently: true })
      g.imageSmoothingEnabled = false
      g.drawImage(c, 0, 0, W, H)
      q.frames.push(g.getImageData(0, 0, W, H).data)
      q.times.push(performance.now())
      q.size = [Math.round(c.width / 2), Math.round(c.height / 2)]
      if (q.frames.length >= q.limit) q.recording = false
    }
    requestAnimationFrame(grab)
  }
  // Godot보다 늦게 등록되게 조금 기다렸다 시작 (같은 프레임에서 게임이 먼저 그리고 우리가 읽는다)
  setTimeout(() => requestAnimationFrame(grab), 3000)
})

async function record(count, started = false) {
  if (!started) await page.evaluate((n) => { window.__qa.frames = []; window.__qa.times = []; window.__qa.limit = n; window.__qa.recording = true }, count)
  await page.waitForFunction(() => !window.__qa.recording, null, { timeout: 60000 })
  // 프레임을 하나씩 꺼낸다 (한 번에 넘기면 너무 크다)
  const [w, h] = await page.evaluate(() => window.__qa.size)
  const times = await page.evaluate(() => window.__qa.times)
  const frames = []
  for (let i = 0; i < count; i++) {
    const b64 = await page.evaluate((k) => {
      const d = window.__qa.frames[k]
      let s = ''
      for (let j = 0; j < d.length; j += 0x8000) s += String.fromCharCode.apply(null, d.subarray(j, j + 0x8000))
      return btoa(s)
    }, i)
    frames.push({ w, h, data: Buffer.from(b64, 'base64') })
  }
  return { frames, times }
}

// CSS 좌표로 터치 (캔버스 = 화면 전체)
async function touch(type, points) {
  await cdp.send('Input.dispatchTouchEvent', { type, touchPoints: points.map(([x, y, id]) => ({ x, y, id })) })
}

if (THROTTLE > 1) await cdp.send('Emulation.setCPUThrottlingRate', { rate: THROTTLE })

// 게임 논리 좌표 → CSS 좌표. 폰은 짧은 쪽 288 기준 (settings.gd TOUCH_SHORT_SIDE, 가로 512×288 / 세로 288×512, 긴 쪽은 화면 비율만큼 늘어남)
const VW = PORTRAIT ? 390 : 844, VH = PORTRAIT ? 844 : 390
const [BW, BH] = PORTRAIT ? [288, 512] : [512, 288]
const cssPerLogical = Math.min(VW / BW, VH / BH)
const LW = VW / cssPerLogical, LH = VH / cssPerLogical
const css = (lx, ly) => [lx * cssPerLogical, ly * cssPerLogical]
const STICK = PORTRAIT ? [70, LH - 86] : [86, LH - 86]   // 고정 조이스틱 중심 (touch_controls.gd stick_center)
const FIRE_BTN = PORTRAIT ? [LW - 46, LH - 52] : [LW - 58, LH - 58]   // 화염구 버튼 (touch_controls.gd buttons)
const DIRS = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1], [-1, 1], [1, -1]].map(([x, y]) => { const l = Math.hypot(x, y); return [x / l, y / l] })
const deg = (a) => a * 180 / Math.PI
const angDiff = (a, b) => { let d = Math.abs(a - b) % (2 * Math.PI); return deg(d > Math.PI ? 2 * Math.PI - d : d) }

// 두 프레임 사이 바닥(월드)이 화면에서 얼마나 움직였나: 작은 범위에서 밝기 차이가 가장 적은 이동을 찾는다
function worldShift(a, b, box, range = 8) {
  const gray = (f, x, y) => { const i = (y * f.w + x) * 4; return f.data[i] * 0.3 + f.data[i + 1] * 0.59 + f.data[i + 2] * 0.11 }
  let best = [0, 0], bestErr = Infinity
  const [x0, y0, x1, y1] = box
  for (let dy = -range; dy <= range; dy++) {
    for (let dx = -range; dx <= range; dx++) {
      let err = 0, n = 0
      for (let y = y0; y < y1; y += 2) {
        for (let x = x0; x < x1; x += 2) {
          const xb = x + dx, yb = y + dy
          if (xb < 0 || yb < 0 || xb >= b.w || yb >= b.h) continue
          err += Math.abs(gray(a, x, y) - gray(b, xb, yb)); n++
        }
      }
      err /= Math.max(n, 1)
      if (err < bestErr) { bestErr = err; best = [dx, dy] }
    }
  }
  return { dx: best[0], dy: best[1], err: bestErr }
}

// 캐릭터 옆의 바닥 영역 (캐릭터·HUD를 피해서)
function floorBox(f, c) {
  const w = 130, h = 70
  const cands = [[c.x - 210, c.y - 20], [c.x + 80, c.y - 20], [c.x - 65, c.y + 80], [c.x - 65, c.y - 165]]
  for (const [x, y] of cands) {
    const box = [Math.round(x), Math.round(y), Math.round(x + w), Math.round(y + h)]
    if (box[0] > f.w * 0.1 && box[2] < f.w * 0.72 && box[1] > f.h * 0.1 && box[3] < f.h * 0.8) return box
  }
  return [Math.round(f.w * 0.3), Math.round(f.h * 0.15), Math.round(f.w * 0.3) + w, Math.round(f.h * 0.15) + h]
}

// 녹화를 시작해 두고 그동안 터치를 넣는다
async function recordWhile(count, act) {
  await page.evaluate((n) => { window.__qa.frames = []; window.__qa.times = []; window.__qa.limit = n; window.__qa.recording = true }, count)
  await act()
  return record(count, true)
}

console.log(`[QA] 열기 ${base}`)
await page.goto(`${base}?args=--offline,--pos-log`)
await page.waitForFunction(() => document.querySelector('canvas') && window.__qa, null, { timeout: 60000 })
await sleep(9000)   // 엔진 로딩 + 대기실 입장

const report = []
const say = (s) => { console.log(s); report.push(s) }

// 1) 제자리
if (ONLY.includes('idle')) {
  const { frames, times } = await record(90)
  savePng(frames[0], path.join(OUT, 'idle_first.png'))
  const cs = track(frames)
  const ok = cs.filter(Boolean)
  if (ok.length < frames.length * 0.8) {
    say(`[QA idle] 내 캐릭터 색을 못 찾음 (${ok.length}/${frames.length}) → idle_first.png 확인 필요`)
  } else {
    const xs = ok.map((c) => c.x), ys = ok.map((c) => c.y)
    const range = (a) => Math.max(...a) - Math.min(...a)
    let flips = 0
    for (let i = 1; i < ok.length; i++) if (Math.hypot(ok[i].x - ok[i - 1].x, ok[i].y - ok[i - 1].y) > 1.0) flips++
    const fps = (times.length - 1) / ((times.at(-1) - times[0]) / 1000)
    say(`[QA idle] 제자리 ${ok.length}프레임 (${fps.toFixed(0)}fps): 캐릭터 화면 위치 흔들림 가로 ${range(xs).toFixed(1)}px 세로 ${range(ys).toFixed(1)}px (물리 픽셀), 1px 넘게 움직인 프레임 ${flips}`)
    fs.writeFileSync(path.join(OUT, 'idle_track.txt'), ok.map((c, i) => `${i} ${c.x.toFixed(2)} ${c.y.toFixed(2)} ${c.n}`).join('\n'))
    // 크롭 몇 장 저장 (눈으로 확인)
    const c0 = ok[0]
    const box = [Math.max(0, Math.round(c0.x) - 120), Math.max(0, Math.round(c0.y) - 140), Math.round(c0.x) + 120, Math.round(c0.y) + 100]
    for (const k of [0, 1, 2, 3, 30, 60]) savePng(frames[k], path.join(OUT, `idle_crop_${k}.png`), box)
  }
}

// 1-2) 조이스틱에 손가락만 올려 두고 가만히 (실제 손가락은 1~2px씩 계속 흔들린다)
if (ONLY.includes('idle')) {
  const [sx, sy] = css(...STICK)
  const { frames } = await recordWhile(90, async () => {
    await touch('touchStart', [[sx, sy, 0]])
    for (let i = 0; i < 70; i++) {
      await touch('touchMove', [[sx + (Math.random() * 3 - 1.5), sy + (Math.random() * 3 - 1.5), 0]])
      await sleep(16)
    }
  })
  await touch('touchEnd', [])
  const ok = track(frames).filter(Boolean)
  let big = 0
  for (let i = 1; i < ok.length; i++) if (Math.hypot(ok[i].x - ok[i - 1].x, ok[i].y - ok[i - 1].y) > 1.0) big++
  const xs = ok.map((c) => c.x), ys = ok.map((c) => c.y)
  say(`[QA idle-finger] 손가락만 올려 둠: 흔들림 가로 ${(Math.max(...xs) - Math.min(...xs)).toFixed(1)}px 세로 ${(Math.max(...ys) - Math.min(...ys)).toFixed(1)}px, 1px 넘게 움직인 프레임 ${big}/${ok.length - 1}`)
  const c0 = ok[0]
  const box = [Math.max(0, Math.round(c0.x) - 120), Math.max(0, Math.round(c0.y) - 140), Math.round(c0.x) + 120, Math.round(c0.y) + 100]
  for (const k of [0, 10, 20, 30, 40, 50]) savePng(frames[k], path.join(OUT, `finger_crop_${k}.png`), box)
  await sleep(500)
}

// ───────── 게임이 출력한 실제 위치 ([POS] / [PROJ]) ─────────
const SIN_PITCH = Math.sin(42 * Math.PI / 180)
const toScreenDir = (wx, wy) => [wx, wy * SIN_PITCH]   // 월드 방향 → 화면 방향 (직교 카메라 42°)
const posLines = (from, to) => logs.slice(from, to).filter((l) => l.startsWith('[POS]')).map((l) => {
  const v = l.split(' ').slice(1).map(Number)
  return { t: v[0], x: v[1], y: v[2], sx: v[3], sy: v[4], fl: v[5], ph: v[6], mx: v[7], my: v[8] }
})
const projLines = (from, to) => logs.slice(from, to).filter((l) => l.startsWith('[PROJ]')).map((l) => {
  const v = l.split(' ').slice(1).map(Number)
  return { t: v[0], id: v[1], x: v[2], y: v[3], sx: v[4], sy: v[5], a: v[6] }
})
const lastPos = () => { const p = posLines(Math.max(0, logs.length - 400), logs.length); return p.at(-1) }

// 아레나 가운데로 걸어서 돌아간다 (테스트끼리 서로 영향 없게)
async function goCenter() {
  const [sx, sy] = css(...STICK)
  let down = false
  for (let k = 0; k < 120; k++) {
    const p = lastPos()
    if (!p) { await sleep(50); continue }
    const dx = 280 - p.x, dy = 210 - p.y
    if (Math.hypot(dx, dy) < 6) break
    const [vx, vy] = toScreenDir(dx, dy)
    const l = Math.hypot(vx, vy)
    const [ex, ey] = css(STICK[0] + vx / l * 30, STICK[1] + vy / l * 30)
    await touch(down ? 'touchMove' : 'touchStart', [[down ? ex : sx, down ? ey : sy, 0]])
    if (!down) { down = true; await sleep(30); await touch('touchMove', [[ex, ey, 0]]) }
    await sleep(40)
  }
  if (down) await touch('touchEnd', [])
  await sleep(500)
}

// 2) 이동: 가운데서 8방향으로 조이스틱을 끌고 0.65초
const moveErr = [], moveBack = [], pixErr = [], shake = [], barShake = []
if (ONLY.includes('move')) {
  for (const [dx, dy] of DIRS) {
    await goCenter()
    const [sx, sy] = css(...STICK)
    const [ex, ey] = css(STICK[0] + dx * 30, STICK[1] + dy * 30)
    const from = logs.length
    const { frames } = await recordWhile(40, async () => {
      await touch('touchStart', [[sx, sy, 0]])
      await sleep(30)
      await touch('touchMove', [[(sx + ex) / 2, (sy + ey) / 2, 0]])
      await sleep(30)
      await touch('touchMove', [[ex, ey, 0]])
    })
    await touch('touchEnd', [])
    const all = posLines(from, logs.length).filter((p) => Math.abs(p.mx) + Math.abs(p.my) > 0.01)
    const ref = all.at(-1)   // 이 테스트의 조이스틱 입력 (앞쪽엔 가운데로 돌아가던 기록이 섞일 수 있다)
    const ps = all.filter((p) => Math.abs(p.mx - ref.mx) < 0.02 && Math.abs(p.my - ref.my) < 0.02)
    // (가) 게임 속 실제 이동: 방향(화면 기준으로 환산) + 프레임마다 고른가
    const a = ps[Math.min(5, ps.length - 1)], b = ps.at(-1)
    const [vx, vy] = toScreenDir(b.x - a.x, b.y - a.y)
    const err = angDiff(Math.atan2(dy, dx), Math.atan2(vy, vx))
    const steps = []
    for (let i = Math.min(6, ps.length - 1); i < ps.length; i++) {
      const [sx2, sy2] = toScreenDir(ps[i].x - ps[i - 1].x, ps[i].y - ps[i - 1].y)
      steps.push((sx2 * dx + sy2 * dy) / Math.max(ps[i].t - ps[i - 1].t, 1))   // 화면 방향 진행 속도 (월드단위/ms)
    }
    const mean = steps.reduce((p, v) => p + v, 0) / Math.max(steps.length, 1)
    const back = steps.filter((v) => v < -0.005).length
    const uneven = steps.filter((v) => Math.abs(v - mean) > mean * 0.5).length
    moveErr.push(err); moveBack.push(back + uneven)
    // (나) 화면 픽셀: 바닥 기준 캐릭터 이동 방향
    const cs = track(frames)
    let tot = [0, 0], scroll = []
    for (let i = 10; i < frames.length; i++) {
      const p = cs[i - 1], q = cs[i]
      if (!p || !q) continue
      const ws = worldShift(frames[i - 1], frames[i], floorBox(frames[i - 1], p))
      tot[0] += (q.x - p.x) - ws.dx; tot[1] += (q.y - p.y) - ws.dy
      scroll.push(Math.hypot(ws.dx, ws.dy))
    }
    const perr = angDiff(Math.atan2(dy, dx), Math.atan2(tot[1], tot[0]))
    // 화면에서 캐릭터가 떨리나: 화면 위치(물리 픽셀, 절반 캡처라 ×2)가 5프레임 이동평균에서 얼마나 벗어나나
    const sc = cs.slice(10).filter(Boolean).map((c) => [c.x * 2, c.y * 2])
    const dev = []
    for (let i = 2; i < sc.length - 2; i++) {
      const ax = (sc[i - 2][0] + sc[i - 1][0] + sc[i][0] + sc[i + 1][0] + sc[i + 2][0]) / 5
      const ay = (sc[i - 2][1] + sc[i - 1][1] + sc[i][1] + sc[i + 1][1] + sc[i + 2][1]) / 5
      dev.push(Math.hypot(sc[i][0] - ax, sc[i][1] - ay))
    }
    // 흔들리면 안 되는 부분: 머리 위 체력바(초록). 캐릭터 몸통 기준 위쪽에서 찾는다
    const barDev = (() => {
      const pts = []
      for (let i = 10; i < frames.length; i++) {
        const c = cs[i]
        if (!c) continue
        const f = frames[i]
        const box = [Math.max(0, Math.round(c.x - 40)), Math.max(0, Math.round(c.y - 75)), Math.round(c.x + 40), Math.round(c.y - 10)]
        const g = centroid(f, (r, gg, b) => gg > 170 && r < 140 && b < 140, box)
        if (g) pts.push([g.x * 2, g.y * 2])
      }
      const d = []
      for (let i = 2; i < pts.length - 2; i++) {
        const ax = (pts[i - 2][0] + pts[i - 1][0] + pts[i][0] + pts[i + 1][0] + pts[i + 2][0]) / 5
        const ay = (pts[i - 2][1] + pts[i - 1][1] + pts[i][1] + pts[i + 1][1] + pts[i + 2][1]) / 5
        d.push(Math.hypot(pts[i][0] - ax, pts[i][1] - ay))
      }
      return d.length ? d.reduce((p, v) => p + v, 0) / d.length : NaN
    })()
    barShake.push(barDev)
    const jit = dev.length ? dev.reduce((p, v) => p + v, 0) / dev.length : NaN
    const jitMax = dev.length ? Math.max(...dev) : NaN
    shake.push(jit)
    // 연속 12프레임을 캐릭터 중심으로 잘라 한 줄로 (눈으로 떨림 확인). 화면 고정 위치로 자른다 = 화면에서 보이는 그대로
    if (dx === 1 && dy === 0) {
      const c = cs[20] || cs.find(Boolean)
      const bw = 60, bh = 80, x0 = Math.round(c.x - bw / 2), y0 = Math.round(c.y - bh * 0.55)
      const strip = new PNG({ width: bw * 12 * 2, height: bh * 2 })
      for (let k = 0; k < 12; k++) {
        const f = frames[20 + k]
        for (let y = 0; y < bh * 2; y++) for (let x = 0; x < bw * 2; x++) {
          const si = ((y0 + Math.floor(y / 2)) * f.w + x0 + Math.floor(x / 2)) * 4
          const di = (y * strip.width + k * bw * 2 + x) * 4
          f.data.copy(strip.data, di, si, si + 4)
        }
      }
      fs.writeFileSync(path.join(OUT, 'walk_strip.png'), PNG.sync.write(strip))
    }
    pixErr.push(perr)
    say(`[QA move] 끈 (${dx.toFixed(2)},${dy.toFixed(2)}) → 게임 속 이동(화면 환산) 오차 ${err.toFixed(1)}°, 뒤로 ${back}·고르지 않은 프레임 ${uneven}/${steps.length} | 화면 픽셀(바닥 기준) 오차 ${perr.toFixed(1)}°, 몸 떨림 ${jit.toFixed(2)}px(최대 ${jitMax.toFixed(1)}) 체력바 떨림 ${barDev.toFixed(2)}px (물리 픽셀)`)
  }
}

// 3) 조준: 가운데 서서(또는 걸으면서) 화염구 버튼 가장자리를 누르고 8방향으로 끌어 놓는다
const aimErr = [], aimPixErr = []
async function aimTest(k, walkDir) {
  const [dx, dy] = DIRS[k]
  const presses = [[-12, 8], [10, -10], [0, 0], [14, 6]]
  const [ox, oy] = presses[k % presses.length]
  const p0 = [FIRE_BTN[0] + ox, FIRE_BTN[1] + oy]
  const [bx, by] = css(...p0)
  const [mx2, my2] = css(p0[0] + dx * 22, p0[1] + dy * 22)
  const [ex, ey] = css(p0[0] + dx * 45, p0[1] + dy * 45)
  const stick = walkDir ? css(STICK[0] + walkDir[0] * 30, STICK[1] + walkDir[1] * 30) : null
  const held = (pt) => (stick ? [[...stick, 0], pt] : [pt])
  if (stick) {
    await touch('touchStart', [[...css(...STICK), 0]])
    await sleep(30)
    await touch('touchMove', [[...stick, 0]])
    await sleep(300)
  }
  await touch('touchStart', held([bx, by, 1]))
  await sleep(40)
  await touch('touchMove', held([mx2, my2, 1]))
  await sleep(40)
  await touch('touchMove', held([ex, ey, 1]))
  await sleep(80)
  const from = logs.length
  const { frames } = await recordWhile(20, async () => { await touch('touchEnd', []) })
  const pr = projLines(from, logs.length)
  const ids = [...new Set(pr.map((p) => p.id))]
  if (!ids.length) { say(`[QA aim] 끈 (${dx.toFixed(2)},${dy.toFixed(2)}) → 화염구가 안 나감`); return }
  const mine = pr.filter((p) => p.id === ids[0])
  const [vx, vy] = toScreenDir(Math.cos(mine[0].a), Math.sin(mine[0].a))
  const err = angDiff(Math.atan2(dy, dx), Math.atan2(vy, vx))
  aimErr.push(err)
  // 화면 픽셀: 게임이 알려준 화면 위치 근처의 밝은 덩어리를 프레임마다 찾아 날아간 방향
  const scale = 3 * cssPerLogical / 2   // 캡처는 절반 크기
  // 프레임별로 가장 밝은 주황 덩어리: 직전 위치 근처에서 추적 (첫 위치는 게임 로그의 화면 좌표)
  // 화염구 몸통 색 (255,122,23). 밝은 용암(250,107,17)과 거의 같아서 범위를 좁게 + 내 캐릭터 근처에서 시작해 따라간다
  const isBall = (r, g, b) => r >= 253 && g >= 114 && g <= 132 && b <= 32
  // 캐릭터 몸(부츠도 비슷한 주황)은 빼고 찾는다: 몸 영역 밖으로 나온 뒤부터 따라간다
  const bodies = track(frames)
  let prev = null, miss = 0
  const track2 = []
  for (let fi = 0; fi < frames.length; fi++) {
    const f = frames[fi], me = bodies[fi]
    if (!me) continue
    const out = (x, y) => Math.abs(x - me.x) > 22 || y < me.y - 40 || y > me.y + 30
    const c0 = prev || me
    const r = prev ? 30 + miss * 15 : 80
    const box = [Math.max(0, Math.round(c0.x - r)), Math.max(0, Math.round(c0.y - r)), Math.min(f.w, Math.round(c0.x + r)), Math.min(f.h, Math.round(c0.y + r))]
    let sx = 0, sy = 0, n = 0
    for (let y = box[1]; y < box[3]; y++) for (let x = box[0]; x < box[2]; x++) {
      const i = (y * f.w + x) * 4
      if (isBall(f.data[i], f.data[i + 1], f.data[i + 2]) && out(x, y)) { sx += x; sy += y; n++ }
    }
    if (n > 6) { prev = { x: sx / n, y: sy / n }; track2.push(prev); miss = 0 } else if (track2.length && ++miss > 3) break   // 이름표 뒤로 지나갈 때 잠깐 안 보인다
  }
  // 확인용 합성: 첫 프레임 위에 매 프레임 화염구 픽셀을 겹쳐 찍고, 추적점을 흰 점으로
  {
    const comp = { w: frames[0].w, h: frames[0].h, data: Buffer.from(frames[0].data) }
    for (const f of frames) for (let i = 0; i < f.data.length; i += 4) {
      if (isBall(f.data[i], f.data[i + 1], f.data[i + 2])) { comp.data[i] = 255; comp.data[i + 1] = 0; comp.data[i + 2] = 255 }
    }
    for (const p of track2) {
      for (let dy = -2; dy <= 2; dy++) for (let dx = -2; dx <= 2; dx++) {
        const i = ((Math.round(p.y) + dy) * comp.w + Math.round(p.x) + dx) * 4
        comp.data[i] = comp.data[i + 1] = comp.data[i + 2] = 255
      }
    }
    savePng(comp, path.join(OUT, `aim_comp_${k}${walkDir ? '_walk' : ''}.png`))
  }
  let perr = NaN
  if (track2.length >= 6) {
    // 앞쪽 10프레임만 (멀리 가면 아레나 테두리의 같은 주황색에 끌려간다)
    // 프레임별 이동의 중앙값 방향 (가끔 바닥의 꼬리 점선을 한 번 잡아도 흔들리지 않게)
    const med = (v) => { const t = [...v].sort((p, q) => p - q); return t[Math.floor(t.length / 2)] }
    const steps = track2.slice(1).map((p, i) => [p.x - track2[i].x, p.y - track2[i].y])
    const vx = med(steps.map((v) => v[0])), vy = med(steps.map((v) => v[1]))
    perr = angDiff(Math.atan2(dy, dx), Math.atan2(vy, vx))
    aimPixErr.push(perr)
  } else savePng(frames[3], path.join(OUT, `aim_miss_${k}${walkDir ? '_walk' : ''}.png`))
  say(`[QA aim${walkDir ? '+걷기' : ''}] 끈 (${dx.toFixed(2)},${dy.toFixed(2)}) [가운데서 (${ox},${oy}) 눌러서] → 게임 속 발사(화면 환산) 오차 ${err.toFixed(1)}° | 화면 픽셀 오차 ${isNaN(perr) ? '추적 실패' : perr.toFixed(1) + '°'} (${track2.length}프레임)`)
}
// 탭 발사: 한 방향으로 걷다가 멈춘 뒤 공격 버튼을 "탭"만 → 바라보는 방향(=걸었던 방향)으로 나가야 한다 (자동 추적 없음)
const tapErr = []
async function tapTest(k) {
  const [dx, dy] = DIRS[k]
  await touch('touchStart', [[...css(...STICK), 0]])
  await sleep(30)
  await touch('touchMove', [[...css(STICK[0] + dx * 30, STICK[1] + dy * 30), 0]])
  await sleep(350)
  await touch('touchEnd', [])
  await sleep(250)
  const from = logs.length
  await touch('touchStart', [[...css(...FIRE_BTN), 1]])
  await sleep(60)
  await touch('touchEnd', [])
  await sleep(250)
  const pr = projLines(from, logs.length)
  if (!pr.length) { say(`[QA tap] 걸은 방향 (${dx.toFixed(2)},${dy.toFixed(2)}) → 화염구가 안 나감`); return }
  const [vx, vy] = toScreenDir(Math.cos(pr[0].a), Math.sin(pr[0].a))
  const err = angDiff(Math.atan2(dy, dx), Math.atan2(vy, vx))
  tapErr.push(err)
  say(`[QA tap] 걸은 방향 (${dx.toFixed(2)},${dy.toFixed(2)}) 뒤 탭 → 바라보는 방향과 발사 방향 오차 ${err.toFixed(1)}°`)
}
if (ONLY.includes('tap')) {
  for (let k = 0; k < DIRS.length; k++) { await goCenter(); await tapTest(k); await sleep(1500) }
  say(`[QA tap RESULT] 탭 발사 ${tapErr.length}/8, 최대 오차 ${tapErr.length ? Math.max(...tapErr).toFixed(1) : 'NaN'}°`)
}

if (ONLY.includes('aim')) {
  for (let k = 0; k < DIRS.length; k++) { await goCenter(); await aimTest(k); await sleep(1500) }
  for (let k = 0; k < DIRS.length; k++) { await goCenter(); await aimTest(k, DIRS[(k + 2) % 8]); await sleep(1500) }
}

// 4) 촬영: 영상처럼 왼쪽 아래로 1.2초 걷는 동안 캐릭터를 화면 고정 위치로 잘라 연속 프레임으로 (눈으로 비교)
for (const [name, d] of [['film', [-0.6, 0.8]], ['film_up', [0.04, -1]], ['film_right', [1, 0.02]]]) {
  if (!ONLY.includes('film')) break
  await goCenter()
  const [sx, sy] = css(...STICK)
  const [ex, ey] = css(STICK[0] + d[0] * 46, STICK[1] + d[1] * 46)   // 판 반지름(40)보다 멀리 = 최대 속도
  const { frames } = await recordWhile(60, async () => {
    await touch('touchStart', [[sx, sy, 0]]); await sleep(30); await touch('touchMove', [[ex, ey, 0]])
  })
  await touch('touchEnd', [])
  const cs = track(frames)
  const c = cs[30] || cs.find(Boolean)
  const bw = 70, bh = 95, x0 = Math.round(c.x - bw / 2), y0 = Math.round(c.y - bh * 0.6), Z = 2
  // 연속 24프레임을 12×2 격자로 (60fps 기준 0.4초)
  const pick = Array.from({ length: 24 }, (_, k) => 30 + k)
  const COLS = 12
  const strip = new PNG({ width: bw * COLS * Z, height: bh * Z * 2 })
  pick.forEach((fi, k) => {
    const f = frames[fi]
    const ox = (k % COLS) * bw * Z, oy = Math.floor(k / COLS) * bh * Z
    for (let y = 0; y < bh * Z; y++) for (let x = 0; x < bw * Z; x++) {
      const si = ((y0 + Math.floor(y / Z)) * f.w + x0 + Math.floor(x / Z)) * 4
      f.data.copy(strip.data, ((oy + y) * strip.width + ox + x) * 4, si, si + 4)
    }
  })
  fs.writeFileSync(path.join(OUT, `${name}.png`), PNG.sync.write(strip))
  // 꿈틀거림 수치: 로브 색 윤곽이 프레임마다 얼마나 바뀌나 (바뀐 픽셀 / 윤곽 픽셀). 카메라가 캐릭터에 고정이라 몸 동작만 잡힌다
  const masks = pick.map((fi) => {
    const f = frames[fi], m = new Uint8Array(bw * bh)
    let n = 0
    for (let y = 0; y < bh; y++) for (let x = 0; x < bw; x++) {
      const i = ((y0 + y) * f.w + x0 + x) * 4
      if (isRobe(f.data[i], f.data[i + 1], f.data[i + 2])) { m[y * bw + x] = 1; n++ }
    }
    return { m, n }
  })
  let changed = 0, area = 0
  for (let k = 1; k < masks.length; k++) {
    for (let i = 0; i < bw * bh; i++) if (masks[k].m[i] !== masks[k - 1].m[i]) changed++
    area += masks[k].n
  }
  const wiggle = (100 * changed / Math.max(area, 1))
  say(`[QA film] ${name}.png 저장 (연속 ${pick.length}프레임) | 꿈틀거림(로브 윤곽 프레임당 변화) ${wiggle.toFixed(1)}%`)
}

const mx = (a) => (a.length ? Math.max(...a) : NaN)
const avg = (a) => a.reduce((p, v) => p + v, 0) / Math.max(a.length, 1)
say(`[QA RESULT] 걷는 동안 화면 떨림: 몸 ${avg(shake).toFixed(2)}px, 체력바 ${avg(barShake).toFixed(2)}px | 이동: 최대 오차 ${mx(moveErr).toFixed(1)}° (화면 픽셀 ${mx(pixErr).toFixed(1)}°), 고르지 않은 프레임 합 ${moveBack.reduce((p, v) => p + v, 0)} | 조준: 최대 오차 ${mx(aimErr).toFixed(1)}° (화면 픽셀 ${mx(aimPixErr).toFixed(1)}°) 발사 ${aimErr.length}/${ONLY.includes('aim') ? 16 : 0} | 조건: ${PORTRAIT ? '세로' : '가로'}, CPU ×${THROTTLE}`)

fs.writeFileSync(path.join(OUT, 'report.txt'), report.join('\n') + '\n')
fs.writeFileSync(path.join(OUT, 'console.txt'), logs.join('\n'))
await browser.close()
server?.close()
