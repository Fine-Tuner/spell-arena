// Spell Arena 로비(시그널링) 서버
//
// 하는 일: 방 목록 · 방 만들기 · 방 코드로 참가 · 빠른 시작 · WebRTC 연결 정보(SDP/ICE) 전달.
// 하지 않는 일: 게임 데이터 중계. 게임은 방장 기기가 판정하고, 플레이어끼리 WebRTC로 직접 주고받는다.
//
// 구조: Worker가 /ws 웹소켓 요청을 하나의 Durable Object("로비")로 넘긴다.
// 웹소켓 "휴면(Hibernation)" API를 써서, 아무도 말하지 않는 동안에는 비용(실행 시간)이 들지 않는다.
// 휴면하면 메모리가 사라지므로, 방 정보는 각 소켓에 붙인 attachment에 저장하고 필요할 때 다시 모은다.
//
// 메시지 (JSON, 필드 t = 종류)
//   클라이언트 → 서버
//     list                       방 목록 요청
//     host  {name, room, pf}     방 만들기 (나는 peer id 1). pf = 방장 기기 0 PC / 1 모바일
//     join  {code, name}         방 코드로 참가
//     quick {name}               빠른 시작: 자리 있는 방에 참가, 없으면 quick_none
//     signal {to, data}          같은 방의 상대에게 WebRTC 연결 정보 전달
//     update {players, playing}  (방장) 인원·진행 상태 갱신
//     leave                      방에서 나가기 (웹소켓은 유지 → 로비 화면으로)
//     ping                       살아 있음 신호 (방에 있는 동안 20초마다). 서버가 자동으로 pong 응답
//     stats {s}                  (방장) 경기 기록 요약 (이름·IP 없음). 밸런스 조정용으로 저장, GET /stats 로 모아 보기
//   서버 → 클라이언트
//     rooms {rooms}              방 목록
//     hosted {code, id, ice}     방을 만들었음
//     joined {code, id, host_name, ice}
//     peer_joined {id, name}     (방장에게) 누가 들어옴
//     peer_left {id}             (방장에게) 누가 나감
//     room_closed                방장이 나가서 방이 없어짐
//     signal {from, data}
//     quick_none                 들어갈 방이 없음 → 클라이언트가 방을 만든다
//     error {msg}

const MAX_PLAYERS = 6;
const CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // 헷갈리는 I, O 제외
const MAX_NAME = 12;
// 방장은 게임 중 2초마다 update를 보낸다. 이만큼 소식이 없으면 끊긴 방(유령 방)으로 보고 지운다
// (브라우저 탭이 갑자기 닫히면 웹소켓 종료가 서버에 늦게 전달되거나 안 될 수 있다)
const STALE_MS = 20000;
// 경기 기록은 최근 이만큼만 보관 (무료 플랜 저장 용량 안에서)
const STATS_KEEP = 5000;

export default {
	async fetch(request, env) {
		const url = new URL(request.url);
		if (url.pathname === "/stats") {
			// 경기 기록 모아 보기 (밸런스 조정용). 개인 정보는 저장하지 않는다
			const stub = env.LOBBY.get(env.LOBBY.idFromName("main"));
			return stub.fetch(request);
		}
		if (url.pathname === "/ws") {
			if (request.headers.get("Upgrade") !== "websocket") {
				return new Response("websocket only", { status: 426 });
			}
			const stub = env.LOBBY.get(env.LOBBY.idFromName("main"));
			return stub.fetch(request);
		}
		return new Response("Spell Arena lobby OK", { headers: { "content-type": "text/plain; charset=utf-8" } });
	},
};

export class Lobby {
	constructor(ctx, env) {
		this.ctx = ctx;
		this.env = env;
		// 클라이언트의 "살아 있음" 신호에 자동으로 답한다. 이 응답은 잠든(휴면) 객체를 깨우지 않아서 비용이 안 든다.
		// (아무 말 없는 웹소켓은 휴대폰 망·브라우저가 끊을 수 있어서, 방에 있는 동안 20초마다 보낸다)
		this.ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('{"t":"ping"}', '{"t":"pong"}'));
	}

	async fetch(request) {
		if (new URL(request.url).pathname === "/stats") {
			return new Response(JSON.stringify(await this.statsSummary(), null, 2), {
				headers: { "content-type": "application/json; charset=utf-8", "access-control-allow-origin": "*" },
			});
		}
		const pair = new WebSocketPair();
		const [client, server] = Object.values(pair);
		this.ctx.acceptWebSocket(server);
		server.serializeAttachment({ code: null, id: 0, name: "", host: false });
		return new Response(null, { status: 101, webSocket: client });
	}

	async webSocketMessage(ws, raw) {
		let msg;
		try {
			msg = JSON.parse(typeof raw === "string" ? raw : new TextDecoder().decode(raw));
		} catch {
			return;
		}
		const me = ws.deserializeAttachment() || {};
		if (me.host && me.room) {
			me.room.seen = Date.now(); // 방장의 모든 메시지가 "살아 있음" 신호
			ws.serializeAttachment(me);
		}
		switch (msg.t) {
			case "list":
				send(ws, { t: "rooms", rooms: this.listRooms() });
				break;
			case "host":
				await this.host(ws, me, msg);
				break;
			case "join":
				await this.join(ws, me, String(msg.code || "").toUpperCase(), msg.name);
				break;
			case "quick": {
				// 사람 많은 방 먼저, 같으면 PC 방장 방 먼저 (폰 방장은 화면이 꺼지면 게임이 멈춰서 덜 안정적)
				const room = this.listRooms()
					.filter((r) => r.players < r.max)
					.sort((a, b) => b.players - a.players || (a.pf === 1) - (b.pf === 1))[0];
				if (room) await this.join(ws, me, room.code, msg.name);
				else send(ws, { t: "quick_none" });
				break;
			}
			case "signal": {
				if (!me.code) return;
				const target = this.socketsIn(me.code).find((s) => att(s).id === msg.to);
				if (target) send(target, { t: "signal", from: me.id, data: msg.data });
				break;
			}
			case "leave":
				this.leave(ws);
				break;
			case "stats":
				await this.saveStats(msg.s);
				break;
			case "update": {
				if (!me.host) return;
				me.room.players = clampInt(msg.players, 1, MAX_PLAYERS);
				me.room.playing = !!msg.playing;
				ws.serializeAttachment(me);
				break;
			}
		}
	}

	async webSocketClose(ws) {
		this.leave(ws);
		try {
			ws.close(1000, "bye");
		} catch {}
	}

	async webSocketError(ws) {
		this.leave(ws);
	}

	// ─────────────── 방 ───────────────

	async host(ws, me, msg) {
		this.leave(ws); // 이미 다른 방에 있었다면 정리
		const code = this.newCode();
		const name = cleanName(msg.name);
		const roomName = cleanName(msg.room) || `${name}의 방`;
		const pf = clampInt(msg.pf, 0, 1);   // 방장 기기: 0 PC, 1 모바일 (방 목록에 표시, 빠른 시작은 PC 방장 우선)
		const next = { code, id: 1, name, host: true, room: { name: roomName, players: 1, max: MAX_PLAYERS, playing: false, nextId: 2, seen: Date.now(), pf } };
		ws.serializeAttachment(next);
		send(ws, { t: "hosted", code, id: 1, ice: await this.iceServers() });
	}

	async join(ws, me, code, rawName) {
		const host = this.hostOf(code);
		if (!host) return send(ws, { t: "error", msg: "방을 찾을 수 없어요" });
		const hostAtt = att(host);
		if (this.socketsIn(code).length >= hostAtt.room.max) return send(ws, { t: "error", msg: "방이 꽉 찼어요" });
		this.leave(ws);
		const id = hostAtt.room.nextId++;
		host.serializeAttachment(hostAtt);
		const name = cleanName(rawName);
		ws.serializeAttachment({ code, id, name, host: false });
		send(ws, { t: "joined", code, id, host_name: hostAtt.name, ice: await this.iceServers() });
		send(host, { t: "peer_joined", id, name });
	}

	// 소켓이 방에서 나갈 때: 방장이면 방을 닫고, 참가자면 방장에게 알린다
	leave(ws) {
		const me = ws.deserializeAttachment();
		if (!me || !me.code) return;
		const code = me.code;
		ws.serializeAttachment({ code: null, id: 0, name: me.name, host: false });
		if (me.host) {
			for (const s of this.socketsIn(code)) {
				send(s, { t: "room_closed" });
				s.serializeAttachment({ code: null, id: 0, name: att(s).name, host: false });
			}
		} else {
			const host = this.hostOf(code);
			if (host) send(host, { t: "peer_left", id: me.id });
		}
	}

	listRooms() {
		const rooms = [];
		for (const s of this.ctx.getWebSockets()) {
			const a = att(s);
			if (a.host && a.code && this.isStale(s, a)) continue;
			if (a.host && a.code) {
				rooms.push({ code: a.code, name: a.room.name, host: a.name, players: a.room.players, max: a.room.max, playing: a.room.playing, pf: a.room.pf || 0 });
			}
		}
		return rooms;
	}

	socketsIn(code) {
		return this.ctx.getWebSockets().filter((s) => att(s).code === code);
	}

	hostOf(code) {
		const host = this.ctx.getWebSockets().find((s) => att(s).code === code && att(s).host);
		return host && !this.isStale(host, att(host)) ? host : undefined;
	}

	// 오래 소식 없는 방장 소켓이면 방을 닫고 소켓도 정리한다
	isStale(ws, a) {
		const seen = (a.room && a.room.seen) || 0;
		if (Date.now() - seen < STALE_MS) return false;
		this.leave(ws);
		try {
			ws.close(1001, "stale");
		} catch {}
		return true;
	}

	// ─────────────── 경기 기록 ───────────────

	// 한 경기 요약 저장. 크기·모양을 확인하고, 최근 STATS_KEEP개만 남긴다
	async saveStats(s) {
		if (!s || typeof s !== "object") return;
		const text = JSON.stringify(s);
		if (text.length > 4000 || !Array.isArray(s.players) || s.players.length > MAX_PLAYERS) return;
		const key = `stats:${String(Date.now()).padStart(15, "0")}:${Math.random().toString(36).slice(2, 8)}`;
		await this.ctx.storage.put(key, s);
		const old = await this.ctx.storage.list({ prefix: "stats:", limit: 50 });
		const count = (await this.ctx.storage.get("stats_count")) || 0;
		await this.ctx.storage.put("stats_count", count + 1);
		if (count + 1 > STATS_KEEP) {
			const drop = [...old.keys()].slice(0, Math.min(50, count + 1 - STATS_KEEP));
			await this.ctx.storage.delete(drop);
			await this.ctx.storage.put("stats_count", count + 1 - drop.length);
		}
	}

	// 최근 경기들을 모아 한눈에: 평균 길이·라운드, 용암 탈락 비율, 치명타 비율, 스킬별 명중·선택률, 갈래 선택, 우승자 빌드
	async statsSummary() {
		const SPELLS = ["화염구", "번개", "유도탄", "반사막", "점멸"];
		const rows = [...(await this.ctx.storage.list({ prefix: "stats:", reverse: true, limit: 1000 })).values()];
		const sum = { matches: rows.length, avg_secs: 0, avg_rounds: 0, lava_ratio: 0, crit_ratio: 0, hits: {}, pick_rate: {}, branch_picks: {}, winner_has: {}, win_rate_by_platform: {}, quick_fill_matches: 0, with_bots: 0 };
		if (rows.length === 0) return sum;
		let secs = 0, rounds = 0, lava = 0, deaths = 0, crits = 0, hits = 0, players = 0, winners = 0;
		const owned = {}, winOwned = {}, pfGames = {}, pfWins = {};
		for (const r of rows) {
			secs += r.secs || 0;
			rounds += r.rounds || 0;
			lava += r.lava || 0;
			deaths += (r.lava || 0) + (r.other || 0);
			crits += r.crits || 0;
			if (r.quick_fill) sum.quick_fill_matches++;
			for (const [k, v] of Object.entries(r.hits || {})) {
				sum.hits[SPELLS[k] || k] = (sum.hits[SPELLS[k] || k] || 0) + v;
				hits += v;
			}
			let bots = false;
			for (const p of r.players || []) {
				if (p.bot) { bots = true; continue; }   // 사람 기준으로만 센다
				players++;
				const pf = ["PC", "모바일", "봇"][p.pf] || String(p.pf);
				pfGames[pf] = (pfGames[pf] || 0) + 1;
				if (p.win) { pfWins[pf] = (pfWins[pf] || 0) + 1; winners++; }
				for (const k of Object.keys(p.sp || {})) {
					owned[SPELLS[k]] = (owned[SPELLS[k]] || 0) + 1;
					if (p.win) winOwned[SPELLS[k]] = (winOwned[SPELLS[k]] || 0) + 1;
				}
				for (const [k, b] of Object.entries(p.br || {})) {
					const name = SPELLS[k];
					sum.branch_picks[name] = sum.branch_picks[name] || { A: 0, B: 0 };
					sum.branch_picks[name][b === 1 ? "A" : "B"]++;
				}
			}
			if (bots) sum.with_bots++;
		}
		const pct = (a, b) => (b ? Math.round((1000 * a) / b) / 10 : 0);
		sum.avg_secs = Math.round(secs / rows.length);
		sum.avg_rounds = Math.round((10 * rounds) / rows.length) / 10;
		sum.lava_ratio = pct(lava, deaths);
		sum.crit_ratio = pct(crits, hits);
		for (const [k, v] of Object.entries(owned)) sum.pick_rate[k] = pct(v, players);
		for (const [k, v] of Object.entries(winOwned)) sum.winner_has[k] = pct(v, winners);
		for (const [k, v] of Object.entries(pfGames)) sum.win_rate_by_platform[k] = pct(pfWins[k] || 0, v);
		sum.note = "사람 플레이어 기준(봇 제외). 비율은 %. pick_rate = 그 스킬을 가진 비율, winner_has = 우승자가 그 스킬을 가진 비율";
		return sum;
	}

	newCode() {
		const used = new Set(this.listRooms().map((r) => r.code));
		for (let tries = 0; tries < 1000; tries++) {
			let code = "";
			for (let i = 0; i < 4; i++) code += CODE_CHARS[Math.floor(Math.random() * CODE_CHARS.length)];
			if (!used.has(code)) return code;
		}
		return "ZZZZ";
	}

	// STUN(무료·무제한) + TURN 중계(설정돼 있으면 Cloudflare TURN 임시 자격증명, 24시간)
	// TURN은 휴대폰 데이터처럼 "직접 연결"이 막힌 네트워크에서 대신 데이터를 전달해 준다 (매달 1,000GB 무료)
	async iceServers() {
		const fallback = [{ urls: ["stun:stun.cloudflare.com:3478", "stun:stun.l.google.com:19302"] }];
		const keyId = this.env.TURN_KEY_ID;
		const token = this.env.TURN_KEY_API_TOKEN;
		if (!keyId || !token) return fallback;
		try {
			const res = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${keyId}/credentials/generate-ice-servers`, {
				method: "POST",
				headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
				body: JSON.stringify({ ttl: 86400 }),
			});
			if (res.ok) {
				const data = await res.json();
				const servers = Array.isArray(data.iceServers) ? data.iceServers : data.iceServers ? [data.iceServers] : [];
				if (servers.length > 0) return servers;
			}
		} catch {}
		return fallback;
	}
}

function att(ws) {
	return ws.deserializeAttachment() || {};
}

function send(ws, obj) {
	try {
		ws.send(JSON.stringify(obj));
	} catch {}
}

function cleanName(raw) {
	return String(raw || "").trim().replace(/\s+/g, " ").slice(0, MAX_NAME);
}

function clampInt(v, lo, hi) {
	const n = Math.round(Number(v) || 0);
	return Math.max(lo, Math.min(hi, n));
}
