'use strict';
'require view';
'require vhos.kit as kit';
'require ui';

/* vhOS: ports open to the internet, to a device at home or on the router itself. */

const { h } = kit;

return view.extend({
	load() { return Promise.all([ kit.api('ports'), kit.api('lan').catch(() => ({ devices: [] })) ]); },

	render([ j, lan ]) {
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
				])))) : h('p.vh-sub', {}, '沒有開放任何端口。'),
				kit.button('加入', () => this.edit(null), 'primary')
			], j.wan_ip ? '外面用 ' + j.wan_ip + ' 加端口連進來。只開放真正需要的。' : '只開放真正需要的。'));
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
