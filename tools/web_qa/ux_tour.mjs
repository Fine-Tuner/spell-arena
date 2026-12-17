// 모바일 "UX 투어": 실제 유저처럼 화면을 눌러 메뉴 → 혼자 연습 → 대기실 → 경기 → (상점) 까지 가면서 단계마다 스크린샷.
//
//   안드로이드 폰 흉내 (세로 390×844 / 가로 844×390, 픽셀 배율 3, 터치, 안드로이드 크롬 UA → 게임이 web_android로 모바일 배치)
//   개발용 URL 인자 없이 진짜 탭으로만 진행한다. 탭할 자리는 스크린샷을 보고 정한 CSS 좌표 (아래 LAYOUT).
//   터치는 CDP Input.dispatchTouchEvent (qa.mjs와 같은 방식).
//
// 사용법: node tools/web_qa/ux_tour.mjs [저장폴더] [--orient=portrait|landscape|both] [--stop=단계이름] [--long] [--headed]
//   저장폴더/portrait, 저장폴더/landscape 에 01_menu.png … 와 console.txt, errors.txt, steps.txt 가 생긴다.
//   --stop=lobby 처럼 주면 그 단계까지만 (좌표 맞출 때). --long 이면 경기 결과 화면까지 오래 기다린다.
import { chromium } from 'playwright-core'
import fs from 'node:fs'
import path from 'node:path'
import http from 'node:http'
import os from 'node:os'

const args = process.argv.slice(2)
const opt = (k) => (args.find((a) => a.startsWith(`--${k}=`)) || '').split('=').slice(1).join('=')
const OUT = args.find((a) => !a.startsWith('--')) || path.join(os.tmpdir(), 'spell-ux-tour')
const ORIENTS = (opt('orient') || 'both') === 'both' ? ['portrait', 'landscape'] : [opt('orient')]
const STOP = opt('stop')
const LONG = args.includes('--long')

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..')
const CHROME = fs.readdirSync(path.join(os.homedir(), 'Library/Caches/ms-playwright'))
  .filter((d) => d.startsWith('chromium-')).sort().reverse()
  .map((d) => path.join(os.homedir(), 'Library/Caches/ms-playwright', d,
    'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing'))
  .find((p) => fs.existsSync(p))
const ANDROID_UA = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'

// ───────── build/web 정적 서버 (qa.mjs와 같음) ─────────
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

// ───────── 화면 배치 (CSS 좌표) ─────────
// 게임 논리 좌표 → CSS: 짧은 쪽 288 기준이라 390/288 = 1.354배 (settings.gd TOUCH_SHORT_SIDE).
// 조작 버튼은 touch_controls.gd 계산값, 메뉴·대기실 버튼은 스크린샷을 보고 정한 값.
const S = 390 / 288
const L = (x, y) => [x * S, y * S]
const LAYOUT = {
  portrait: {
    viewport: { width: 390, height: 844 },
    // 논리 화면 288 × 623.3
    stick: L(70, 623.3 - 86),
    fire: L(242, 571.3), blink: L(242, 483.3), reflect: L(198, 495.1), homing: L(165.8, 527.3), lightning: L(154, 571.3),
    practice: [195, 500], plus: [218, 530], minus: [121, 530], jobNext: [338, 452], jobPrev: [60, 452], level: [316, 530], start: [195, 578],
    // 세로 상점 카드 높이 78 (shop_panel.gd CARD_WIDE)
    shopCards: [[195, 295], [195, 411], [195, 527]], reroll: [195, 602], resume: [193, 332], menu: L(19, 16),
  },
  landscape: {
    viewport: { width: 844, height: 390 },
    // 논리 화면 623.3 × 288
    stick: L(86, 288 - 86),
    fire: L(565.3, 230), lightning: L(493.3, 230), homing: L(514.4, 179.1), reflect: L(565.3, 158), blink: L(421.3, 240),
    practice: [277, 247], plus: [503, 70], minus: [447, 72], jobNext: [333, 70], jobPrev: [138, 70], level: [557, 70], start: [662, 70],
    shopCards: [[235, 184], [422, 184], [609, 184]], reroll: [422, 318], resume: [421, 108], menu: L(19, 16),
  },
}

const server = await serve(path.join(ROOT, 'build/web'))
const base = `http://127.0.0.1:${server.address().port}/index.html`
const browser = await chromium.launch({ executablePath: CHROME, headless: !args.includes('--headed'),
  args: ['--use-angle=metal', '--enable-gpu', '--ignore-gpu-blocklist'] })

for (const orient of ORIENTS) {
  const lay = LAYOUT[orient]
  const dir = path.join(OUT, orient)
  fs.mkdirSync(dir, { recursive: true })
  const context = await browser.newContext({ viewport: lay.viewport, deviceScaleFactor: 3, isMobile: true, hasTouch: true, userAgent: ANDROID_UA })
  const page = await context.newPage()
  const cdp = await context.newCDPSession(page)
  const logs = [], errors = [], steps = []
  const t0 = Date.now()
  const stamp = () => ((Date.now() - t0) / 1000).toFixed(1).padStart(6)
  page.on('console', (m) => {
    logs.push(`${stamp()} [${m.type()}] ${m.text()}`)
    if (m.type() === 'error' || m.type() === 'warning') errors.push(`${stamp()} [${m.type()}] ${m.text()}`)
  })
  page.on('pageerror', (e) => errors.push(`${stamp()} [pageerror] ${e.message}`))
  await page.addInitScript(() => {
    // 캔버스를 스크린샷으로 읽을 수 있게 (WebGL 그리기 버퍼 유지)
    const orig = HTMLCanvasElement.prototype.getContext
    HTMLCanvasElement.prototype.getContext = function (type, attrs) {
      if (type === 'webgl2' || type === 'webgl') attrs = Object.assign({}, attrs, { preserveDrawingBuffer: true })
      return orig.call(this, type, attrs)
    }
  })

  let n = 0
  const shot = async (name, note = '') => {
    n++
    const file = path.join(dir, `${String(n).padStart(2, '0')}_${name}.png`)
    await page.screenshot({ path: file, scale: 'css' })
    steps.push(`${stamp()}  ${path.basename(file)}  ${note}`)
    console.log(`[${orient}] ${path.basename(file)} ${note}`)
    return file
  }
  // 고해상도(물리 픽셀) 부분 캡처: 글자 크기를 실제 폰 픽셀로 볼 때
  const shotHi = async (name, clip) => {
    const file = path.join(dir, `hi_${name}.png`)
    await page.screenshot({ path: file, scale: 'device', clip: { x: clip[0], y: clip[1], width: clip[2], height: clip[3] } })
    steps.push(`${stamp()}  ${path.basename(file)}  (고해상도 부분)`)
  }
  const touch = (type, pts) => cdp.send('Input.dispatchTouchEvent', { type, touchPoints: pts.map(([x, y, id = 0]) => ({ x, y, id, radiusX: 6, radiusY: 6, force: 1 })) })
  const tap = async (p, hold = 70) => {
    if (!p) throw new Error('좌표 없음')
    await touch('touchStart', [p]); await sleep(hold); await touch('touchEnd', [])
    steps.push(`${stamp()}  탭 (${p[0].toFixed(0)}, ${p[1].toFixed(0)})`)
  }
  // 누른 채 끌기: from → to 를 steps번에 나눠, 끝에서 hold ms 머문다. onHold가 있으면 머무는 동안 실행 (스크린샷 등)
  const drag = async (from, to, { steps: k = 6, hold = 300, onHold, id = 0, release = true } = {}) => {
    await touch('touchStart', [[...from, id]])
    for (let i = 1; i <= k; i++) {
      await sleep(25)
      await touch('touchMove', [[from[0] + (to[0] - from[0]) * i / k, from[1] + (to[1] - from[1]) * i / k, id]])
    }
    const t = Date.now()
    if (onHold) await onHold()
    const left = hold - (Date.now() - t)
    if (left > 0) await sleep(left)
    if (release) await touch('touchEnd', [])
    steps.push(`${stamp()}  끌기 (${from.map((v) => v.toFixed(0))}) → (${to.map((v) => v.toFixed(0))})`)
  }
  const stick = (dx, dy, r = 50) => [lay.stick[0] + dx * r, lay.stick[1] + dy * r]
  const done = (name) => STOP === name

  try {
    // 1) 메뉴
    await page.goto(base)
    await page.waitForFunction(() => document.querySelector('canvas'), null, { timeout: 60000 })
    await sleep(11000)
    await shot('menu', '메인 메뉴')
    await shotHi('menu', [0, 0, lay.viewport.width, lay.viewport.height])
    if (done('menu')) throw 'stop'

    // 2) 혼자 연습 → 대기실
    await tap(lay.practice)
    await sleep(4500)
    await shot('lobby', '혼자 연습 누른 뒤 대기실')
    await shotHi('lobby', [0, 0, lay.viewport.width, lay.viewport.height])
    if (done('lobby')) throw 'stop'

    // 3) 봇 2명 추가 (+ 두 번)
    await tap(lay.plus); await sleep(900)
    await shot('lobby_bot1', '+ 한 번')
    await tap(lay.plus2 || lay.plus); await sleep(900)
    await shot('lobby_bot2', '+ 두 번')
    // 버튼 자리가 그대로인지: - 한 번 → + 한 번 (다시 3명)
    await tap(lay.minus); await sleep(900)
    await shot('lobby_minus', '- 한 번 (2명이어야)')
    await tap(lay.plus); await sleep(900)
    await shot('lobby_plus_again', '+ 다시 (3명이어야)')
    await tap(lay.level); await sleep(700)
    await shot('lobby_level', '난이도 버튼 탭')
    await tap(lay.level); await sleep(300); await tap(lay.level); await sleep(700)
    await shot('lobby_level_back', '난이도 두 번 더 (원래대로)')
    // 4) 직업 ▶ ◀
    await tap(lay.jobNext); await sleep(700)
    await shot('lobby_job_next', '직업 ▶')
    await tap(lay.jobNext); await sleep(700)
    await shot('lobby_job_next2', '직업 ▶ 한 번 더')
    await tap(lay.jobPrev); await sleep(700)
    await tap(lay.jobPrev); await sleep(700)
    await shot('lobby_job_back', '직업 ◀ 두 번 (원래대로)')
    // 대기실에서 조이스틱으로 걸어 보기 (카드가 가리는지)
    await drag(lay.stick, stick(1, 0), { hold: 900, onHold: async () => { await sleep(500); await shot('lobby_walk_right', '대기실: 조이스틱 오른쪽으로 누른 중') } })
    await sleep(400)
    await drag(lay.stick, stick(0, -1), { hold: 900, onHold: async () => { await sleep(500); await shot('lobby_walk_up', '대기실: 조이스틱 위로 누른 중') } })
    await sleep(400)
    if (done('lobbyjob')) throw 'stop'

    // 5) 경기 시작 → 카운트다운
    await tap(lay.start)
    await sleep(350)
    await shot('countdown_a', '경기 시작 직후')
    await sleep(1000)
    await shot('countdown_b', '카운트다운 중')
    await sleep(1000)
    await shot('countdown_c', '카운트다운 중')
    await sleep(1600)
    await shot('fight_start', '전투 시작')
    await shotHi('fight_start', [0, 0, lay.viewport.width, lay.viewport.height])
    if (done('countdown')) throw 'stop'

    // 6) 공격 버튼 (살아 있을 때 먼저: 시작하자마자): 탭(자동 조준) → 끌어서 조준 (오른쪽·왼쪽 위)
    await tap(lay.fire); await sleep(120)
    await shot('fire_tap', '공격 버튼 탭 (자동 조준) 직후')
    await sleep(900)
    await drag(lay.fire, [lay.fire[0] - 60, lay.fire[1] - 60], { hold: 500, onHold: async () => { await sleep(200); await shot('fire_aim_upleft', '공격 버튼을 왼쪽 위로 끄는 중 (조준선)') } })
    await sleep(150)
    await shot('fire_aim_upleft_after', '왼쪽 위로 쏜 직후')
    await sleep(900)
    await drag(lay.fire, [lay.fire[0] + 0, lay.fire[1] - 80], { hold: 500, onHold: async () => { await sleep(200); await shot('fire_aim_up', '공격 버튼을 위로 끄는 중') } })
    await sleep(900)
    // 6-2) 작은 스킬 버튼들 (처음엔 비어 있을 수 있음 → 눌러도 아무 일 없어야 하고 캐릭터가 움직이면 안 됨)
    for (const sp of ['lightning', 'homing', 'reflect', 'blink']) {
      await tap(lay[sp]); await sleep(250)
      await shot(`skill_${sp}`, `${sp} 버튼 탭`)
      await sleep(500)
    }
    // 이동하면서 쏘기 (두 손가락)
    await touch('touchStart', [[...lay.stick, 0]]); await sleep(30)
    await touch('touchMove', [[...stick(-1, 0), 0]]); await sleep(300)
    await touch('touchStart', [[...stick(-1, 0), 0], [...lay.fire, 1]]); await sleep(40)
    await touch('touchMove', [[...stick(-1, 0), 0], [lay.fire[0] + 50, lay.fire[1], 1]]); await sleep(250)
    await shot('move_and_aim', '왼쪽으로 걸으면서 공격 버튼을 오른쪽으로 끄는 중')
    await touch('touchEnd', []); await sleep(400)
    // 조이스틱과 공격 버튼 사이 빈 곳 탭 (오입력 확인)
    const mid = [lay.viewport.width / 2, lay.viewport.height - 30]
    await tap(mid); await sleep(300)
    await shot('tap_bottom_middle', '아래 가운데 빈 곳 탭')
    // 7) 전투: 조이스틱 4방향 (용암에 빠지기 쉬워서 공격·스킬 시험 뒤에) (누르고 있는 동안 + 놓은 뒤)
    //    시작 자리가 아레나 위쪽 끝이라 처음에 위로 가면 바로 용암 → 아래(가운데 쪽)부터, 오래 갔다가 짧게 되돌아오게
    for (const [name, dx, dy, hold] of [['down', 0, 1, 1000], ['right', 1, 0, 800], ['left', -1, 0, 800], ['up', 0, -1, 700]]) {
      await drag(lay.stick, stick(dx, dy), { hold, onHold: async () => {
        await sleep(450); await shot(`move_${name}_a`, `조이스틱 ${name} 누른 중 0.45초`)
        await sleep(200); await shot(`move_${name}_b`, `조이스틱 ${name} 누른 중 0.65초+`)
      } })
      await sleep(250)
    }
    // 조이스틱 판보다 멀리 끌기 (손가락이 판 밖으로) + 조이스틱 조금 빗나가게 누르기
    await drag(stick(0.6, -0.5, 70), stick(1, -1, 90), { hold: 500, onHold: async () => { await sleep(400); await shot('move_offcenter', '조이스틱 오른쪽 위를 빗나가게 눌러 오른쪽 위로') } })
    await sleep(200)
    await drag(lay.stick, stick(-1, 1), { hold: 500 })   // 되돌아오기
    await sleep(300)

    if (done('fight')) throw 'stop'

    // 9) 일시정지 메뉴
    await tap(lay.menu); await sleep(600)
    await shot('pause_menu', '왼쪽 위 메뉴 탭')
    await shotHi('pause_menu', [0, 0, lay.viewport.width, lay.viewport.height])
    // 메뉴가 열린 채 조이스틱을 눌러 보기 (뒤에서 캐릭터가 움직이나)
    await drag(lay.stick, stick(1, 0), { hold: 700, onHold: async () => { await sleep(400); await shot('pause_menu_stick', '메뉴 열린 채 조이스틱 끌기') } })
    // 왼쪽 위 "메뉴"를 한 번 더 눌러 닫히나 (토글) → 안 닫히면 "계속하기"
    await tap(lay.menu); await sleep(500)
    await shot('pause_menu_toggle', '메뉴 버튼 다시 탭 (닫혀야)')
    if (lay.resume) { await tap(lay.resume); await sleep(500) }
    await shot('pause_closed', '계속하기 탭')
    if (done('pause')) throw 'stop'

    // 10) 라운드 끝까지: 용암 쪽으로 걸어가 빠지기 (봇에게 지는 것과 같음) → 관전 → 라운드 끝 → 상점
    //     몇 초마다 스크린샷. 상점(15초)을 놓치지 않게 촘촘히.
    const walkDirs = [[0, 1], [1, 0], [0, -1], [-1, 0]]
    // 상점이 떴나: 화면 가운데에 노란 버튼색(#ffd84d) 픽셀이 많으면 (가격 버튼·골드 글자)
    const accentCount = () => page.evaluate(() => {
      const c = document.querySelector('canvas'), g = document.createElement('canvas')
      const W = c.clientWidth, H = c.clientHeight
      g.width = W; g.height = H
      const ctx = g.getContext('2d', { willReadFrequently: true })
      ctx.drawImage(c, 0, 0, W, H)
      const d = ctx.getImageData(Math.round(W * 0.1), Math.round(H * 0.1), Math.round(W * 0.8), Math.round(H * 0.7)).data
      let n = 0
      for (let i = 0; i < d.length; i += 4) if (d[i] > 240 && Math.abs(d[i + 1] - 216) < 14 && Math.abs(d[i + 2] - 77) < 20) n++
      return n
    })
    let k = 0, shops = 0, lastShop = -99
    const until = Date.now() + (LONG ? Number(opt('wait') || 540) * 1000 : 150000)
    // 경기 결과가 뜨면 15초 더 찍고 끝. --long 이면 대기실로 돌아온 뒤 "경기 시작"을 눌러 한 경기 더 (무궁화 맵 같은 무작위 맵을 더 보려고)
    let endAt = 0, matches = 1
    const matchEnds = () => logs.filter((l) => l.includes('event match_end')).length
    while (Date.now() < until) {
      if (!endAt && matchEnds() >= matches) endAt = Date.now() + 15000
      if (endAt && Date.now() > endAt) {
        if (!(LONG && Date.now() + 120000 < until)) break
        await tap(lay.start); await sleep(500)
        await shot('rematch_start', '대기실에서 경기 시작 다시')
        matches++; endAt = 0; k = 0; lastShop = -99
        continue
      }
      if (k < 4) await drag(lay.stick, stick(...walkDirs[k % 4]), { hold: 2500 })
      else await sleep(1500)
      k++
      const acc = await accentCount()
      await shot(`wait_${String(k).padStart(2, '0')}`, `${k <= 4 ? '용암 쪽으로 걷는 중/관전' : '기다리는 중'} (노란 픽셀 ${acc})`)
      if (acc > 3000 && k - lastShop > 8 && shops < 4) {
        shops++; lastShop = k
        await sleep(900)   // 카드 뒤집기 연출 끝나게
        await shot(`shop${shops}`, '상점')
        await shotHi(`shop${shops}`, [0, 0, lay.viewport.width, lay.viewport.height])
        await tap(lay.shopCards[0]); await sleep(700)
        await shot(`shop${shops}_buy0`, '첫 카드 탭')
        await tap(lay.shopCards[1]); await sleep(700)
        await shot(`shop${shops}_buy1`, '둘째 카드 탭')
        await tap(lay.reroll); await sleep(900)
        await shot(`shop${shops}_reroll`, '새로고침 탭')
        // 상점이 열린 동안 조이스틱 (뒤에서 움직이나)
        await drag(lay.stick, stick(1, 0), { hold: 600, onHold: async () => { await sleep(300); await shot(`shop${shops}_stick`, '상점 중 조이스틱') } })
        if (shops === 1) {
          // 화면 돌리기: 상점이 다른 방향 배치로 바뀌나
          const v = lay.viewport
          await page.setViewportSize({ width: v.height, height: v.width }); await sleep(1200)
          await shot(`shop${shops}_rotated`, '상점 중 화면 회전')
          await page.setViewportSize(v); await sleep(1200)
          await shot(`shop${shops}_rotated_back`, '다시 원래 방향')
        }
      }
    }
  } catch (e) {
    if (e !== 'stop') { console.error(e); errors.push(`[스크립트 오류] ${e?.stack || e}`) }
  }
  fs.writeFileSync(path.join(dir, 'console.txt'), logs.join('\n') + '\n')
  fs.writeFileSync(path.join(dir, 'errors.txt'), errors.join('\n') + '\n')
  fs.writeFileSync(path.join(dir, 'steps.txt'), steps.join('\n') + '\n')
  console.log(`[${orient}] 콘솔 ${logs.length}줄, 오류·경고 ${errors.length}개 → ${dir}`)
  await context.close()
}
await browser.close()
server.close()
