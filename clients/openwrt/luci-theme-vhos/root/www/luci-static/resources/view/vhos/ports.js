'use strict';
'require view';
'require vhos.kit as kit';
'require ui';

/* vhOS: ports open to the internet, to a device at home or on the router itself. */

const { h } = kit;

return view.extend({
	load() { return Promise.all([ kit.api('ports'), kit.api('lan').catch(() => ({ devices: [] })), kit.api('upnp').catch(() => null) ]); },

	render([ j, lan, upnp ]) {
		this.u = upnp;
		this.devices = lan.devices.filter(d => d.ip);
		this.box = h('div.vh-page');
		this.draw(j);
		return this.box;
	},

	draw(j) {
		const who = (p) => {
			if (p.kind != 'forward') return '路由器';
			const d = this.devices.filter(x => x.ip == p.ip)[0];
			return (d && (d.name || d.hostname) || p.ip) + (p.to_port && p.to_port != p.port ? ' 的 ' + p.to_port : '');
		};
		this.box.replaceChildren(
			j.wan_ip && !j.public ? h('p.vh-note', {}, '寬頻給這部路由器的不是公網 IP（' + j.wan_ip + '），外面連不進來。要向寬頻商申請公網 IP，或者把寬頻機改為橋接模式。') : '',
			kit.card('開放的端口', [
				j.ports.length ? h('ul.vh-list', {}, j.ports.map(p => h('li', {}, h(p.managed ? 'button' : 'div', p.managed ? { type: 'button', on: { click: () => this.edit(p) } } : {}, [
					h('i', {}, kit.icon(p.kind == 'forward' ? 'port' : 'router')),
					h('span', {}, [ h('b', {}, p.name || '未命名'), h('small', {}, p.proto.toUpperCase().replace(' ', '＋') + ' ' + p.port + ' 到 ' + who(p) + (p.managed ? '' : '，在高級模式加入')) ]),
					h('em', {}, p.enabled ? '已開放' : '已停用')
				])))) : h('p.vh-sub', {}, '沒有開放任何端口。')
			], j.wan_ip ? '外面用 ' + j.wan_ip + ' 加端口連進來。只開放真正需要的。' : '只開放真正需要的。', kit.button('加入', () => this.edit(null), 'primary')),
			h('div.vh-cols', {}, [ this.dmz(j.dmz || {}), this.upnp() ]));
	},

	/* Every port to one device. */
	dmz(z) {
		if (kit.isServer()) return null;
		const opts = this.devices.map(d => [ d.ip, (d.name || d.hostname || d.mac) + '（' + d.ip + '）' ]);
		if (z.ip && !opts.some(o => o[0] == z.ip)) opts.push([ z.ip, z.ip ]);
		const dev = kit.select(opts, z.ip), on = kit.toggle('開啟', z.enabled);
		const save = () => {
			const d = this.devices.filter(x => x.ip == dev.value)[0];
			return (on.input.checked ? kit.ask('開啟 DMZ？', '外面可以連到這部裝置的每一個端口。裝置自己要有防火牆。', '開啟') : Promise.resolve(true)).then(ok =>
				ok && kit.api('dmz', { enabled: on.input.checked, ip: dev.value || '', mac: d ? d.mac : '' }).then(() => kit.say('已儲存')));
		};
		return kit.card('DMZ', [ on, h('div.vh-form', {}, kit.field('裝置', dev)), kit.button('儲存', save, 'primary.wide') ], '把上面沒有寫的所有端口都交給一部裝置。遊戲機連線有問題時可以試，用完就關閉。');
	},

	/* Devices open their own ports; the program for it is added when it is first wanted. */
	upnp() {
		const u = this.u;
		if (!u) return null;
		return this.upnpCard(u);
	},

	upnpCard(u) {
		let card;
		const again = (n) => { this.u = n; const c = this.upnpCard(n); card.replaceWith(c); };
		const wait = () => new Promise(r => window.setTimeout(r, 3000)).then(() => kit.api('upnp')).then(n => {
			if (!card.isConnected) return;
			again(n);
			if (n.install == 'failed') throw new Error(n.error);
		});
		const set = (v) => kit.api('upnp', { enabled: v }).then(n => { again(n); if (n.install != 'running') kit.say(v ? 'UPnP 已開啟' : 'UPnP 已關閉'); });
		const busy = u.install == 'running';
		const t = kit.toggle('開啟', u.enabled || busy, set, u.installed || busy ? null : '第一次開啟要下載一個小程式');
		if (busy) t.input.disabled = true;
		card = kit.card('UPnP', [
			t,
			busy ? h('p.spinning', {}, '正在安裝') : null,
			u.enabled ? (u.ports.length ? u.ports.map(p => {
				const d = this.devices.filter(x => x.ip == p.ip)[0];
				return kit.row([ d && (d.name || d.hostname) || p.ip, h('small', {}, p.name) ], p.proto.toUpperCase() + ' ' + p.port);
			}) : h('p.vh-sub', {}, '現在沒有裝置用 UPnP 開放端口。')) : null
		], '遊戲機和下載軟件可以自己開放需要的端口，不用逐個加入。');
		if (busy) window.setTimeout(() => wait().catch(e => kit.fail(e)), 0);
		return card;
	},

	edit(p) {
		const forward = { kind: p ? p.kind : 'forward' };
		const name = kit.input(p ? p.name : '', { maxlength: 60, placeholder: '例如 遊戲機' });
		const port = kit.input(p ? p.port : '', { placeholder: '8080 或 5000-5010' }), to = kit.input(p && p.to_port != p.port ? p.to_port : '', { placeholder: '一樣' });
		const proto = kit.select([ [ 'tcp udp', 'TCP 和 UDP' ], [ 'tcp', 'TCP' ], [ 'udp', 'UDP' ] ], p ? p.proto : 'tcp udp');
		const opts = this.devices.map(d => [ d.ip, (d.name || d.hostname || d.mac) + '（' + d.ip + '）' ]);
		if (p && p.ip && !opts.some(o => o[0] == p.ip)) opts.push([ p.ip, p.ip ]);
		const dev = kit.select(opts, p ? p.ip : '');
		const on = kit.toggle('開放', p ? p.enabled : true);
		const a = kit.field('去哪部裝置', dev), b = kit.field('裝置上的端口', to);
		const show = () => { a.hidden = b.hidden = forward.kind != 'forward'; };
		show();
		const error = h('p.vh-bad');
		const send = (body) => kit.api('ports', body).then(j => { ui.hideModal(); this.draw(j); }, e => { error.textContent = e.message; });
		const save = () => {
			const d = this.devices.filter(x => x.ip == dev.value)[0];
			return send(Object.assign({ kind: forward.kind, name: name.value.trim(), port: port.value.trim(), proto: proto.value, enabled: on.input.checked },
				p ? { id: p.id } : {}, forward.kind == 'forward' ? { ip: dev.value, mac: d ? d.mac : '', to_port: to.value.trim() } : {}));
		};
		ui.showModal(p ? '更改端口' : '開放端口', [
			kit.segment([ [ 'forward', '去一部裝置' ], [ 'open', '路由器本身' ] ], forward.kind, (k) => { forward.kind = k; show(); }, '類型'),
			h('div.vh-form', {}, [ kit.field('名稱', name), h('div.vh-form.two', {}, [ kit.field('端口', port), kit.field('類型', proto) ]), a, b ]),
			on, error,
			h('div.right', {}, [
				p ? kit.button('刪除', () => send({ delete: p.id }), 'cbi-button-negative') : null,
				h('button.btn', { type: 'button', on: { click: () => ui.hideModal() } }, '取消'),
				kit.button('儲存', save, 'primary')
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
