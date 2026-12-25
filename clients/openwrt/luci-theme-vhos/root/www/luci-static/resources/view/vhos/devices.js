'use strict';
'require view';
'require network';
'require ui';
'require vhos.kit as kit';

/*
 * vhOS: the devices around the router. A full line is a cable, a dashed one Wi-Fi. Pressing a
 * device shows what it is allowed to do. What does not fit around the router is listed below.
 */

const { h, svg } = kit;
const DAYS = [ '日', '一', '二', '三', '四', '五', '六' ];

return view.extend({
	load() {
		return Promise.all([ kit.api('lan'), this.stations() ]).then(r => this.keep(r));
	},

	keep([ lan, wifi ]) {
		const was = this.lan, now = Date.now();
		const before = {};
		if (was) was.devices.forEach(d => { before[d.mac] = d; });
		lan.devices.forEach(d => {
			const w = wifi[d.mac], b = before[d.mac];
			Object.assign(d, { title: d.name || d.hostname || d.ip || d.mac, wifi: w || null, online: d.online || !!w });
			d.kind = kit.guess(d.name || d.hostname, d.mac).kind;
			d.speed = b && now - this.at > 1000 ? Math.max(0, d.usage.today[1] - b.usage.today[1]) / ((now - this.at) / 1000) : 0;
		});
		this.lan = lan;
		this.at = now;
		this.hasWifi = Object.keys(wifi).length > 0;
	},

	/* mac -> band and signal, of what is on this router's Wi-Fi */
	stations() {
		/* right after login LuCI may still be asking what the router can do; network.js needs that */
		return L.resolveDefault(L.probeSystemFeatures()).then(() => {
			network.flushCache();
			return network.getWifiNetworks();
		}).catch(() => []).then(nets => Promise.all(nets.map(n =>
			L.resolveDefault(n.getAssocList(), []).then(list => ({ f: n.getFrequency ? n.getFrequency() : null, list }))
		))).then(all => {
			const out = {};
			all.forEach(w => (w.list || []).forEach(s => {
				out[s.mac.toLowerCase()] = { band: !w.f ? 'Wi-Fi' : w.f >= 5.9 ? 'Wi-Fi 6G' : w.f >= 4.9 ? 'Wi-Fi 5G' : 'Wi-Fi 2.4G', signal: s.signal };
			}));
			return out;
		});
	},

	render() {
		this.map = h('div.vh-orbit');
		this.side = h('aside.vh-side-card', { 'aria-live': 'polite' });
		this.rest = h('div.vh-rest');
		const asked = decodeURIComponent(window.location.hash.slice(1)).toLowerCase();
		const first = this.sorted()[0];
		this.pick = this.lan.devices.some(d => d.mac == asked) ? asked : first && first.online ? first.mac : null;
		this.draw();
		this.drawSide();
		kit.every(6, () => Promise.all([ kit.api('lan'), this.stations() ]).then(r => {
			this.keep(r);
			this.draw();
			if (!this.side.contains(document.activeElement) || document.activeElement.tagName == 'BUTTON') this.drawSide();
		}));
		let t;
		window.addEventListener('resize', () => { window.clearTimeout(t); t = window.setTimeout(() => this.draw(), 150); });
		return h('div.vh-devs', {}, [ h('div', {}, [ this.map, this.rest ]), this.side ]);
	},

	sorted() {
		return this.lan.devices.slice().sort((a, b) => (b.online - a.online) || (b.usage.today[1] - a.usage.today[1]) || a.mac.localeCompare(b.mac));
	},

	choose(mac) {
		this.pick = mac;
		history.replaceState(null, '', '#' + mac);
		this.draw();
		this.drawSide();
		if (window.innerWidth < 1000) this.side.scrollIntoView({ block: 'nearest', behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
	},

	draw() {
		const small = window.innerWidth < 720;
		const all = this.sorted();
		/* up to 8 in one ring, then two; a stable place for each, by MAC */
		const max = small ? 8 : 18;
		let shown = all.filter(d => d.online).slice(0, max);
		const picked = all.filter(d => d.mac == this.pick)[0];
		if (picked && shown.indexOf(picked) < 0) shown = shown.slice(0, max - 1).concat([ picked ]);
		if (shown.length < 6) shown = shown.concat(all.filter(d => shown.indexOf(d) < 0).slice(0, 6 - shown.length));
		const rest = all.filter(d => shown.indexOf(d) < 0);
		shown.sort((a, b) => a.mac.localeCompare(b.mac));

		const two = shown.length > 9;
		const inner = two ? Math.floor(shown.length * .38) : 0;
		const spot = (i) => {
			const ring = two && i % 3 == 0 && i / 3 < inner;
			const mine = two ? shown.map((x, k) => k).filter(k => (k % 3 == 0 && k / 3 < inner) == ring) : shown.map((x, k) => k);
			const a = -Math.PI / 2 + .35 + (ring ? .3 : 0) + mine.indexOf(i) * 2 * Math.PI / mine.length;
			const [ rx, ry ] = ring ? [ 21, 23 ] : small ? [ 37, 37 ] : two ? [ 41, 39 ] : [ 34, 34 ];
			return [ 50 + rx * Math.cos(a), 47 + ry * Math.sin(a) ];
		};

		const focus = this.map.contains(document.activeElement);
		const lines = shown.map((d, i) => { const [ x, y ] = spot(i); return svg('line', { x1: 50, y1: 47, x2: x, y2: y, 'class': (d.wifi || (!d.online && d.kind == 'phone') ? 'air' : '') + (d.online ? '' : ' off') }); });
		const node = (d, i) => {
			const [ x, y ] = spot(i);
			return h('button.vh-node' + (d.online ? '' : '.off') + (d.blocked ? '.held' : ''), {
				type: 'button', style: 'left:%.2f%%;top:%.2f%%'.format(x, y), 'aria-pressed': d.mac == this.pick,
				on: { click: () => this.choose(d.mac) }
			}, [ h('i', {}, kit.icon(d.kind)), h('span', {}, d.title) ]);
		};
		this.map.classList.toggle('two', two);
		this.map.replaceChildren(
			svg('svg', { viewBox: '0 0 100 100', preserveAspectRatio: 'none', 'aria-hidden': 'true' }, lines),
			h('div.vh-hub', { 'aria-hidden': 'true' }, kit.icon('router')),
			...shown.map(node));
		if (!shown.length) this.map.appendChild(h('p.vh-none', {}, '暫時未有裝置連接'));
		if (focus) { const n = this.map.querySelector('[aria-pressed="true"]'); if (n) n.focus({ preventScroll: true }); }

		this.rest.replaceChildren(
			h('p.vh-legend', {}, [ h('i'), '有線', h('i.air'), 'Wi-Fi' ]),
			rest.length ? h('details.vh-more', { open: !!this.open, on: { toggle: (ev) => { this.open = ev.target.open; } } }, [
				h('summary', {}, '其他 ' + rest.length + ' 部裝置'),
				h('ul.vh-list', {}, rest.map(d => h('li', {}, h('button', { type: 'button', on: { click: () => this.choose(d.mac) } }, [
					h('i', {}, kit.icon(d.kind)), h('span', {}, [ h('b', {}, d.title), h('small', {}, d.online ? '在線' : '離線') ])
				]))))
			]) : '');
	},

	/* ---- one device ---- */

	drawSide() {
		const d = this.lan.devices.filter(x => x.mac == this.pick)[0];
		if (!d) return this.side.replaceChildren(h('p.vh-sub', {}, '揀一部裝置，就可以改名、固定 IP，或者暫停它上網。'));

		const again = () => Promise.all([ kit.api('lan'), this.stations() ]).then(r => { this.keep(r); this.draw(); this.drawSide(); });
		const usage = d.usage.today[0] + d.usage.today[1], s = d.schedule;
		const how = !d.online ? '離線' : d.wifi ? d.wifi.band + (d.wifi.signal ? '，' + (d.wifi.signal > -60 ? '訊號好' : d.wifi.signal > -72 ? '訊號一般' : '訊號弱') : '') : '有線／在線';
		const name = kit.input(d.name || d.hostname, { maxlength: 40, placeholder: '裝置名稱' });
		const rename = () => name.value.trim() == (d.name || d.hostname) ? null :
			kit.api('device', { mac: d.mac, mode: d.mode, name: name.value.trim() }).then(() => { kit.say('已改名'); return again(); });
		name.addEventListener('keydown', ev => { if (ev.key == 'Enter') name.blur(); });
		name.addEventListener('change', () => Promise.resolve(rename()).catch(e => kit.fail(e)));

		this.side.replaceChildren(
			h('header', {}, [ h('i', {}, kit.icon(d.kind)), h('div', {}, [ h('h3', {}, d.title), h('span', {}, [ how, d.ip ? '，' + d.ip : '' ]) ]) ]),
			d.blocked ? h('p.vh-held', {}, d.paused ? (d.paused_until ? '已暫停上網，' + new Date(d.paused_until * 1000).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) + ' 恢復' : '已暫停上網') : '時間表：現在不准上網') : '',
			!kit.hasVpn() ? '' : h('div.vh-f', {}, [ h('label', {}, '這部裝置怎樣上網'), kit.segment(kit.modes(this.lan.rules.multi_hop || d.mode == 'hop'), d.mode, (m) =>
				kit.api('device', { mac: d.mac, mode: m, name: d.name || '' }).then(() => { d.mode = m; }), '這部裝置怎樣上網') ]),
			kit.row('今日用量', kit.bytes(usage)),
			kit.row('本月用量', kit.bytes(d.usage.month[0] + d.usage.month[1])),
			d.online ? kit.row('目前下載', kit.rate(d.speed).join(' ')) : '',
			h('div.vh-row', {}, [ h('span', {}, '名稱'), name ]),
			kit.toggle('固定 IP', !!d.fixed_ip, (v) => kit.api('device_net', { mac: d.mac, fixed_ip: v }).then(() => { d.fixed_ip = v ? d.ip : ''; kit.say(v ? '以後都會用 ' + d.ip : '已取消固定 IP'); }), d.fixed_ip && d.fixed_ip != d.ip ? '重新連接後用 ' + d.fixed_ip : null),
			h('button.vh-row.vh-go', { type: 'button', on: { click: () => this.schedule(d, again) } }, [ h('span', {}, '上網時間表'),
				h('span.vh-val', {}, s && s.enabled ? s.from + ' 至 ' + s.to + ' 不准' : '未設定') ]),
			kit.row('MAC', d.mac),
			d.paused ? kit.button('恢復上網', () => this.pause(d, false).then(again), 'primary.wide')
				: kit.button('暫停上網', () => this.askPause(d).then(ok => ok && again()), 'wide'));
	},

	pause(d, on, minutes) {
		return kit.api('device_net', { mac: d.mac, paused: on, minutes: minutes || 0 });
	},

	askPause(d) {
		return new Promise((resolve, reject) => {
			const go = (m) => () => { ui.hideModal(); this.pause(d, true, m).then(() => resolve(true), reject); };
			ui.showModal('暫停「' + d.title + '」上網', [
				h('div.vh-btns', {}, [ [ 30, '30 分鐘' ], [ 60, '1 小時' ], [ 180, '3 小時' ], [ 0, '直到我恢復' ] ].map(o => h('button.btn', { type: 'button', on: { click: go(o[0]) } }, o[1]))),
				h('div.right', {}, h('button.btn', { type: 'button', on: { click: () => { ui.hideModal(); resolve(false); } } }, '取消'))
			]);
		});
	},

	schedule(d, again) {
		const s = d.schedule || { enabled: false, days: [ 0, 1, 2, 3, 4, 5, 6 ], from: '23:00', to: '07:00' };
		const on = kit.toggle('開啟時間表', d.schedule ? s.enabled : true);
		const from = kit.input(s.from, { type: 'time' }), to = kit.input(s.to, { type: 'time' });
		const days = DAYS.map((t, i) => h('label.vh-day', {}, [ h('input', { type: 'checkbox', checked: s.days.indexOf(i) >= 0 }), h('span', {}, t) ]));
		const error = h('p.vh-bad');
		const save = () => kit.api('device_net', {
			mac: d.mac, tz_offset: -new Date().getTimezoneOffset(),
			schedule: { enabled: on.input.checked, from: from.value, to: to.value, days: days.map((x, i) => x.firstChild.checked ? i : -1).filter(i => i >= 0) }
		}).then(() => { ui.hideModal(); return again(); }).catch(e => { error.textContent = e.message; });
		ui.showModal('「' + d.title + '」上網時間表', [
			on,
			h('div.vh-form.two', {}, [ kit.field('由', from), kit.field('至', to) ]),
			h('div.vh-days', {}, days),
			h('p.vh-sub', {}, '這段時間不准上網。跨過午夜的話，以開始那日計。'),
			error,
			h('div.right', {}, [ h('button.btn', { type: 'button', on: { click: () => ui.hideModal() } }, '取消'), kit.button('儲存', save, 'primary') ])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
