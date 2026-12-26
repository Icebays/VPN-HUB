'use strict';
'require view';
'require rpc';
'require vhos.kit as kit';

/*
 * vhOS home: devices, router and internet in a line, the way the traffic goes. Pressing one shows what belongs to it
 * below; the router comes first, with the three things people open this page for.
 */

const { h, svg } = kit;
const PROTO = { dhcp: '自動取得 IP', pppoe: 'PPPoE', static: '固定 IP' };
const callDevices = rpc.declare({ object: 'luci-rpc', method: 'getNetworkDevices', expect: { '': {} } });
const POINTS = 40; /* of the speed line, one every three seconds */

return view.extend({
	load() {
		return Promise.all([ kit.api('system'), kit.api('status'), kit.api('lan'), kit.api('wifi') ]).then(([ sys, vpn, lan, wifi ]) => {
			Object.assign(this, { sys, vpn, lan, wifi, hop: {} });
		});
	},

	render() {
		this.pick = 'router';
		this.down = [];
		this.up = [];
		this.map = h('div.vh-map', { role: 'tablist', 'aria-label': '網絡' });
		this.panel = h('div.vh-panel', { role: 'tabpanel' });
		this.drawMap();
		this.drawPanel();

		kit.every(10, () => Promise.all([ kit.api('system'), kit.api('status'), kit.api('lan') ]).then(([ sys, vpn, lan ]) => {
			Object.assign(this, { sys, vpn, lan });
			this.drawMap();
			/* not while someone is typing or choosing in it */
			if (!this.panel.contains(document.activeElement) || document.activeElement.tagName == 'BUTTON') this.drawPanel();
		}));
		/* asks the VPN server, which may be slow or out of reach: the page does not wait for it */
		if (kit.isServer()) this.askServer();
		if (this.vpn.configured) kit.api('hop').then(hop => { this.hop = hop; this.drawPanel(); }).catch(() => {});
		this.sample();
		kit.every(3, () => this.sample());

		return h('div.vh-home', {}, [ this.map, this.panel ]);
	},

	exit() { return this.hop && this.hop.enabled ? this.hop.exit : null; },

	/* ---- the three circles ---- */

	drawMap() {
		const { sys, vpn } = this, wan = sys.wan || {};
		const online = this.lan.devices.filter(d => d.online).length;
		const v = kit.vpnState(vpn, this.exit());
		const node = (id, icon, title, detail, bad) => h('button.vh-node' + (id == 'router' ? '.big' : '') + (bad ? '.bad' : ''), {
			type: 'button', role: 'tab', 'aria-selected': this.pick == id,
			on: { click: () => { this.pick = id; this.drawMap(); this.drawPanel(); } }
		}, [ h('i', {}, kit.icon(icon)), h('b', {}, title), h('span', {}, detail) ]);
		const wire = (on) => h('div.vh-wire' + (on ? '.on' : ''), { 'aria-hidden': 'true' }, [ h('i'), h('i'), h('i') ]);

		const focus = this.map.contains(document.activeElement);
		this.map.replaceChildren(
			node('devices', 'devices', '裝置', online + ' 部在線'),
			wire(online > 0),
			node('router', 'router', '路由器', vpn.configured ? 'VPN ' + v[1] : this.srv ? '伺服器' + (this.srv.running ? '運行中' : '未運行') : '已開機 ' + kit.time(sys.uptime), vpn.configured && v[0] == 'bad'),
			wire(wan.up),
			node('internet', 'globe', '互聯網', wan.up ? '已連接 ' + kit.time(wan.uptime) : '未連接', !wan.up)
		);
		if (focus) this.map.querySelector('[aria-selected="true"]').focus();
	},

	drawPanel() {
		const draw = { internet: this.internet, router: this.router, devices: this.devices }[this.pick];
		this.panel.replaceChildren(...draw.call(this).filter(x => x));
		this.panel.setAttribute('data-pick', this.pick);
	},

	/* ---- router: Wi-Fi, VPN, speed ---- */

	router() {
		return [ this.wifiCard(), kit.isServer() ? this.serverCard() : this.vpn.configured ? this.vpnCard() : this.noVpnCard(), this.speedCard() ];
	},

	wifiCard() {
		const w = this.wifi;
		if (!w.supported) return kit.card('Wi-Fi', h('p.vh-sub', {}, '這部路由器沒有 Wi-Fi，裝置要用網線或另一部 Wi-Fi 路由器連接。'));
		const on = w.radios.filter(r => r.enabled);
		const names = {};
		on.forEach(r => { const k = r.ssid + '\n' + r.key; (names[k] = names[k] || { r, bands: [] }).bands.push(r.band); });
		const list = Object.values(names);
		const G = { '2g': '2.4G', '5g': '5G', '6g': '6G', '60g': '60G' };
		const bands = (l) => l.map(b => G[b] || b).join('、');
		return kit.card('Wi-Fi', [
			h('div.vh-state.' + (list.length ? 'ok' : 'off'), {}, list.length ? '已開啟' : '已關閉'),
			h('p.vh-sub', {}, list.length ? bands(on.map(r => r.band).filter((b, k, l) => l.indexOf(b) == k)) : '裝置要用網線連接'),
			list.map(n => [ kit.row(list.length > 1 ? bands(n.bands) : '名稱', n.r.ssid), list.length < 3 ? this.password(n.r.key) : null ]),
			kit.toggle('訪客 Wi-Fi', w.guest.enabled, (v) => {
				if (v && (!w.guest.ssid || !w.guest.key)) { window.location = kit.link('guest'); return Promise.resolve(); }
				return kit.api('guest', { enabled: v }).then(() => { w.guest.enabled = v; kit.say(v ? '訪客 Wi-Fi 已開啟' : '訪客 Wi-Fi 已關閉'); });
			}),
			h('a.btn.wide', { href: kit.link('wifi') }, '更改 Wi-Fi')
		]);
	},

	password(key) {
		const text = h('span', {}, key ? '••••••••' : '沒有密碼');
		return kit.row('密碼', [ text, key ? h('button.vh-show', { type: 'button', on: { click: (ev) => {
			const show = text.textContent != key;
			text.textContent = show ? key : '••••••••';
			ev.target.textContent = show ? '隱藏' : '顯示';
		} } }, '顯示') : null ]);
	},

	/* The server's program answers slowly on a small router: the page does not wait for it. */
	askServer() {
		return kit.api('mode').then(m => { this.srv = m.server; this.drawMap(); if (this.pick == 'router') this.drawPanel(); }).catch(() => {});
	},

	serverCard() {
		const v = this.srv;
		return kit.card('伺服器', v ? [
			h('div.vh-state.' + (v.running ? 'ok' : 'bad'), {}, v.running ? '運行中' : '未運行'),
			h('p.vh-sub', {}, '其他裝置用 ' + v.host + ' 連回來'),
			kit.row('用戶', v.users + ' 位'),
			h('a.btn.wide', { href: kit.link('server') }, '管理伺服器')
		] : h('p.spinning', {}, '正在讀取'));
	},

	noVpnCard() {
		return kit.card('VPN', [
			h('p.vh-sub', {}, '未加入 VPN，裝置現在直接上網。可以用 VPN-HUB、Surfshark、NordVPN、WireGuard、OpenVPN 或分享連結。'),
			h('a.btn.wide.primary', { href: kit.link('vpn') }, '加入 VPN')
		]);
	},

	vpnCard() {
		const s = this.vpn, v = kit.vpnState(s, this.exit());
		return kit.card('VPN', [
			h('div.vh-state.' + v[0], {}, v[1]), h('p.vh-sub', {}, v[2]),
			kit.row('線路', { smart: '智能選擇', auto: '最低延遲' }[s.selection] || '手動揀選'),
			h('div.vh-row.col', {}, [ h('span', {}, '新裝置怎樣上網'), kit.segment(kit.MODES, this.lan.default_mode, (m) =>
				kit.api('default_mode', { mode: m }).then(() => { this.lan.default_mode = m; }), '新裝置怎樣上網') ]),
			kit.button(s.enabled ? '關閉 VPN' : '開啟 VPN', () => this.power(!s.enabled), 'wide' + (s.enabled ? '' : '.primary'))
		]);
	},

	power(on) {
		return kit.api('settings', { enabled: on }).then(() => new Promise(r => window.setTimeout(r, 2500))).then(() => kit.api('status')).then(s => {
			this.vpn = s;
			this.drawMap();
			this.drawPanel();
			kit.say(on ? 'VPN 已開啟' : 'VPN 已關閉，所有裝置現在直接上網');
		});
	},

	speedCard() {
		const t = this.sys.today || [ 0, 0 ];
		this.now = h('div.vh-now');
		this.chart = h('div.vh-chart', { 'aria-hidden': 'true' });
		this.drawSpeed();
		return kit.card('目前速度', [
			this.now, this.chart,
			kit.row('今日用量', kit.bytes(t[0] + t[1])),
			kit.link_row('內網 IP', this.sys.lan_ip || '—', 'lan'),
			h('a.btn.wide', { href: kit.link('devices') }, '管理裝置')
		]);
	},

	/* The internet side's counters: what comes in is the download. */
	sample() {
		return callDevices().then(all => {
			const d = all[(this.sys.wan || {}).dev], now = Date.now();
			if (!d || !d.stats) return;
			const was = this.last;
			this.last = { rx: d.stats.rx_bytes, tx: d.stats.tx_bytes, at: now };
			if (!was || now - was.at < 500) return;
			const per = (a, b) => Math.max(0, a - b) / ((now - was.at) / 1000);
			this.down.push(per(d.stats.rx_bytes, was.rx));
			this.up.push(per(d.stats.tx_bytes, was.tx));
			if (this.down.length > POINTS) { this.down.shift(); this.up.shift(); }
			if (this.pick == 'router') this.drawSpeed();
		});
	},

	drawSpeed() {
		const last = (l) => l.length ? kit.rate(l[l.length - 1]) : [ '–', '' ];
		const num = (v, label, cls) => h('div.' + cls, {}, [ h('b', {}, v[0]), h('small', {}, v[1]), h('span', {}, label) ]);
		this.now.replaceChildren(num(last(this.down), '下載', 'd'), num(last(this.up), '上載', 'u'));
		const top = Math.max(125000, ...this.down, ...this.up) * 1.1;
		const path = (l) => l.map((v, i) => (i ? 'L' : 'M') + ((POINTS - l.length + i) * 300 / (POINTS - 1)).toFixed(1) + ' ' + (78 - v / top * 74).toFixed(1)).join('');
		this.chart.replaceChildren(svg('svg', { viewBox: '0 0 300 80', preserveAspectRatio: 'none' }, [
			svg('path', { d: path(this.up), 'class': 'u' }), svg('path', { d: path(this.down), 'class': 'd' })
		]));
	},

	/* ---- internet ---- */

	internet() {
		const w = this.sys.wan || {};
		this.found = this.found || h('div.vh-diag');
		return [
			kit.card('寬頻', [
				h('div.vh-state.' + (w.up ? 'ok' : 'bad'), {}, w.up ? '已連接' : '未連接'),
				h('p.vh-sub', {}, !w.link ? '寬頻線沒有訊號，檢查網線有沒有插好' : w.up ? '已連接 ' + kit.time(w.uptime) : '路由器還未取得地址'),
				kit.row('上網方式', PROTO[w.proto] || w.proto || '—'),
				h('a.btn.wide', { href: kit.link('wan') }, '更改上網方式')
			]),
			kit.card('地址', [
				kit.row('IP', w.ip || '—'),
				kit.row('公網 IP', w.ip ? (w.public ? '是' : '不是，外面連不進來') : '—'),
				kit.row('閘道', w.gateway || '—'),
				kit.row('DNS', (w.dns || []).join('、') || '—')
			]),
			kit.card('上不到網？', [
				h('p.vh-sub', {}, '由寬頻線開始逐步檢查，看看停在哪一步。約一分鐘。'),
				this.found,
				kit.button('開始檢查', () => this.diagnose(), 'wide')
			])
		];
	},

	diagnose() {
		const show = (d) => {
			const v = d.verdict;
			const FIX = { wan: '重新撥號', dns: '改用公共 DNS', service: '重新啟動 VPN', update: '更新訂閱', vpn_off: '關閉 VPN', vpn_on: '開啟 VPN', reboot: '重新啟動路由器' };
			this.found.replaceChildren(
				h('ul', {}, (d.steps || []).map(s => h('li.' + (s.ok ? 'ok' : 'bad'), {}, [ h('span', {}, s.name), h('small', {}, s.detail) ]))),
				v ? h('p', {}, [ h('b', {}, v.title), h('br'), v.text ]) : '',
				...(v && v.fixes ? [ h('div.vh-btns', {}, v.fixes.map(f => kit.button(FIX[f] || f, () =>
					(f == 'reboot' ? kit.ask('重新啟動路由器？', '全屋會斷網約兩分鐘。', '重新啟動') : Promise.resolve(true)).then(ok => ok && kit.api('fix', { what: f }).then(() => kit.say('已執行，稍等一會再檢查')))))) ] : []));
		};
		const follow = () => new Promise(r => window.setTimeout(r, 1500)).then(() => kit.api('diagnose')).then(d => {
			show(d);
			if (d.state == 'running') return follow();
			if (d.state == 'failed') throw new Error('檢查未能完成，請再試一次');
		});
		return kit.api('diagnose', {}).then(d => { show(d); return follow(); });
	},

	/* ---- devices ---- */

	devices() {
		const all = this.lan.devices.slice().sort((a, b) => (b.online - a.online) || (b.usage.today[1] - a.usage.today[1]));
		const on = all.filter(d => d.online);
		const word = { global: '全部經 VPN', split: '分流', direct: '直接', hop: '多跳' };
		return [ kit.card(on.length ? on.length + ' 部裝置在線' : '沒有裝置在線', [
			h('ul.vh-list', {}, on.slice(0, 9).map(d => h('li', {}, h('a', { href: kit.link('devices') + '#' + d.mac }, [
				h('i', {}, kit.icon(kit.guess(d.name || d.hostname, d.mac).kind)),
				h('span', {}, [ h('b', {}, d.name || d.hostname || d.ip || d.mac), h('small', {}, d.blocked ? '已暫停上網' : this.vpn.configured ? word[d.mode] || d.mode : d.ip) ]),
				h('em', {}, kit.bytes(d.usage.today[0] + d.usage.today[1]))
			]))))
		], '用量由今日零時計起', h('a.btn', { href: kit.link('devices') }, '管理裝置')) ];
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
