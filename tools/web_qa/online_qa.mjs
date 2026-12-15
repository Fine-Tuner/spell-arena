// 웹 빌드 두 개(브라우저 창 두 개)로 온라인 대전을 붙이고, 경기 중 참가자의 로비 연결만 끊어도 경기가 계속되는지 본다.
// 브라우저 자체 WebRTC를 쓰므로 폰에서 하는 것과 가장 가깝다.
//
// 사용법 (로컬 로비 먼저: cd server/lobby && npx wrangler dev --port 8790)
//   node tools/web_qa/online_qa.mjs [방식=close|offline|none] [끊는 시각(초)=25] [전체 시간(초)=70]
//     close   : 게임이 로비 웹소켓을 스스로 닫음 (--drop-lobby-after)
//     offline : 참가자 브라우저 네트워크를 오프라인으로 만듦 (휴대폰 신호가 잠깐 끊긴 것처럼. WebRTC는 영향 없음)
//     none    : 아무것도 안 끊음 (기본 대전 확인)
import { chromium } from 'playwright-core'
import fs from 'node:fs'
import path from 'node:path'
import os from 'node:os'
import http from 'node:http'

const [MODE = 'close', AT = '25', TOTAL = '70'] = process.argv.slice(2)
const LOBBY = process.env.LOBBY_URL || 'ws://127.0.0.1:8790/ws'
const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..')
const CHROME = fs.readdirSync(path.join(os.homedir(), 'Library/Caches/ms-playwright')).filter((d) => d.startsWith('chromium-')).sort().reverse()
  .map((d) => path.join(os.homedir(), 'Library/Caches/ms-playwright', d, 'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing')).find((p) => fs.existsSync(p))

const dir = path.join(ROOT, 'build/web')
const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm' }
const server = http.createServer((req, res) => {
  const f = path.join(dir, new URL(req.url, 'http://x').pathname)
  if (!f.startsWith(dir) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end() }
  res.writeHead(200, { 'Content-Type': types[path.extname(f)] || 'application/octet-stream' })
  fs.createReadStream(f).pipe(res)
})
await new Promise((ok) => server.listen(0, '127.0.0.1', ok))
// SITE=https://fine-tuner.github.io/spell-arena/index.html 이면 배포된 사이트를 연다 (LOBBY_URL 없으면 배포된 로비)
const base = process.env.SITE
  ? `${process.env.SITE}?lobby=${encodeURIComponent(process.env.LOBBY_URL || 'wss://spell-arena-lobby.fine-tuner.workers.dev/ws')}`
  : `http://127.0.0.1:${server.address().port}/index.html?lobby=${encodeURIComponent(LOBBY)}`
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

const browser = await chromium.launch({ executablePath: CHROME, args: ['--use-angle=metal', '--enable-gpu', '--autoplay-policy=no-user-gesture-required', '--disable-features=WebRtcHideLocalIpsWithMdns'] })
async function open(name, extra, room = '') {
  const ctx = await browser.newContext({ viewport: { width: 844, height: 390 } })
  const page = await ctx.newPage()
  const logs = []
  page.on('console', (m) => logs.push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${m.text()}`))
  await page.goto(`${base}&args=${extra.join(',')}${room ? `&room=${room}` : ''}`)
  return { name, ctx, page, logs }
}
const t0 = Date.now()
// HOST=native / GUEST=native 로 한쪽을 맥 앱(헤드리스 godot)으로 바꿀 수 있다 (웹↔웹, 웹↔앱 조합 비교)
const { spawn } = await import('node:child_process')
function native(name, extra) {
  const logs = []
  const proc = spawn('godot', ['--headless', '--path', ROOT, '--', `--lobby=${LOBBY}`, ...extra], { stdio: ['ignore', 'pipe', 'pipe'] })
  const onData = (d) => { for (const line of String(d).split('\n')) if (line.trim()) logs.push(`${((Date.now() - t0) / 1000).toFixed(1)}s ${line}`) }
  proc.stdout.on('data', onData); proc.stderr.on('data', onData)
  return { name, logs, proc, ctx: { setOffline: async () => { throw new Error('앱은 오프라인 흉내 불가') } } }
}
const hostArgs = ['--online-host', '--bot', '--autostart', '--net-log', '--log-events', `--name=Host`]
const host = process.env.HOST === 'native' ? native('host', hostArgs) : await open('host', hostArgs)
await sleep(6000)
// 방장이 만든 방 코드로 참가 (배포된 로비에서 남의 방에 들어가지 않게)
let code = ''
for (let i = 0; i < 40 && !code; i++) {
  const m = host.logs.map((l) => l.match(/hosted room ([A-Z]{4})/)).find(Boolean)
  if (m) code = m[1]; else await sleep(250)
}
// INVITE=1: 초대 링크(?room=코드)만으로 들어가 본다 (참가 옵션 없이)
const guestArgs = process.env.INVITE ? ['--bot', `--name=Guest`] : [code ? `--online-join=${code}` : '--online-quick', '--bot', '--net-log', `--name=Guest`]
if (MODE === 'close') guestArgs.push(`--drop-lobby-after=${AT}`)
const guest = process.env.GUEST === 'native' ? native('guest', guestArgs) : await open('guest', guestArgs, process.env.INVITE ? code : '')

if (MODE === 'offline') {
  // 참가자 브라우저 시계로 AT초쯤에 네트워크를 끊었다가 40초 뒤 복구
  await sleep(Number(AT) * 1000)
  await guest.ctx.setOffline(true)
  guest.logs.push(`${((Date.now() - t0) / 1000).toFixed(1)}s [QA] 참가자 브라우저 오프라인`)
  setTimeout(() => guest.ctx.setOffline(false).then(() => guest.logs.push(`${((Date.now() - t0) / 1000).toFixed(1)}s [QA] 참가자 온라인 복구`)), 40000)
}
await sleep(Number(TOTAL) * 1000 - (Date.now() - t0))

const pick = (logs, re) => logs.filter((l) => re.test(l))
const hostEvents = pick(host.logs, /EVENT|NET|QA/)
const guestNet = pick(guest.logs, /NET|QA|나왔|끊어|닫았/)
const aborts = pick(host.logs, /match_abort/)
const joins = pick(guest.logs, /joined /)
const rounds = pick(host.logs, /round_start|round_end|fight/)
console.log(`== 방장 (경기 이벤트 ${rounds.length}개)`)
for (const l of hostEvents.filter((l) => !/shrink/.test(l)).slice(0, 14)) console.log('  ' + l)
console.log('== 참가자')
for (const l of guestNet.slice(0, 10)) console.log('  ' + l)
const ok = aborts.length === 0 && joins.length === 1 && rounds.length >= 2
console.log(ok
  ? `PASS: ${TOTAL}초 동안 경기 유지 (방식=${MODE}, 경기 중단 0번, 참가 1번)`
  : `FAIL: 방식=${MODE}, 경기 중단 ${aborts.length}번, 참가 ${joins.length}번, 경기 이벤트 ${rounds.length}개`)
if (process.env.QA_DUMP) {
  fs.writeFileSync('/tmp/online_host.txt', host.logs.join('\n'))
  fs.writeFileSync('/tmp/online_guest.txt', guest.logs.join('\n'))
}
host.proc?.kill(); guest.proc?.kill()
await browser.close()
server.close()
