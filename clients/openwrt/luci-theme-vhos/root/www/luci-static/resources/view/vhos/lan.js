'use strict';
'require view';
'require vhos.kit as kit';
'require ui';

/* vhOS: the home network. The router's own address, what it hands out (DHCP), and the
   devices that always get the same one. */

const { h } = kit;
const LEASE = [ [ 60, '1 小時' ], [ 120, '2 小時' ], [ 720, '12 小時' ], [ 1440, '1 日' ], [ 10080, '7 日' ] ];
const MASKS = [ '255.255.255.0', '255.255.254.0', '255.255.252.0', '255.255.248.0', '255.255.240.0', '255.255.0.0', '255.255.255.128', '255.255.255.192' ];

return view.extend({
	load() { return Promise.all([ kit.api('lan_net'), kit.api('lan').catch(() => ({ devices: [] })) ]); },

	render([ j, lan ]) {
		this.devices = lan.devices;
		this.page = h('div.vh-page');
		this.draw(j);
		/* Just moved here: whoever sees this page got to the new address, so the router keeps it. */
		if (j.pending && j.pending.kind == 'lan')
			window.setTimeout(() => kit.api('confirm', { id: j.pending.id }).then(() => kit.say('內網 IP 已改為 ' + j.ip), e => kit.fail(e)), 9000);
		return this.page;
	},

	reload() { return kit.api('lan_net').then(j => this.draw(j)); },

	draw(j) {
		this.j = j;
		this.page.replaceChildren(h('div.vh-cols', {}, [ this.address(j), this.dhcp(j) ]), this.fixed(j));
	},

	address(j) {
		const ip = kit.input(j.ip, { inputmode: 'decimal' });
		const mask = kit.select(MASKS.concat(MASKS.indexOf(j.netmask) < 0 ? [ j.netmask ] : []).map(m => [ m, m ]), j.netmask);
		const save = () => {
			const to = ip.value.trim();
			if (to == j.ip && mask.value == j.netmask) return kit.say('沒有更改');
			return kit.ask('更改內網 IP？', '路由器會由 ' + j.ip + ' 搬到 ' + to + '，所有裝置斷線約半分鐘再重新取得地址。固定 IP 和端口開放會跟着一齊搬。', '更改').then(ok =>
				ok && kit.api('lan_net', { ip: to, netmask: mask.value }).then(r => r.pending ? kit.moved(r.pending, j.ip, r.ip).then(() => this.reload()) : this.reload()));
		};
		return kit.card('內網 IP', [
			h('div.vh-form', {}, [ kit.field('IP', ip), kit.field('子網掩碼', mask) ]),
			kit.row('MAC 地址', (j.mac || '—').toUpperCase()),
			kit.button('儲存', save, 'primary.wide')
		], '這個就是路由器管理頁面的地址。和寬頻機撞網段的話就要更改，例如 192.168.8.1。');
	},

	dhcp(j) {
		const d = j.dhcp;
		const on = kit.toggle('開啟', d.enabled);
		const start = kit.input(d.start, { inputmode: 'decimal' }), end = kit.input(d.end, { inputmode: 'decimal' });
		const opts = LEASE.slice();
		if (!opts.some(o => o[0] == d.lease)) opts.push([ d.lease, d.lease + ' 分鐘' ]);
		const lease = kit.select(opts.sort((a, b) => a[0] - b[0]), d.lease);
		const gw = kit.input(d.gateway, { inputmode: 'decimal', placeholder: '路由器（' + j.ip + '）' });
		const dns = kit.input(d.dns.join(' '), { inputmode: 'decimal', placeholder: '路由器（' + j.ip + '）' });
		const form = h('div.vh-form', {}, [
			h('div.vh-form.two', {}, [ kit.field('開始地址', start), kit.field('結束地址', end) ]),
			kit.field('租期', lease),
			h('details.vh-more', { open: !!(d.gateway || d.dns.length) }, [ h('summary', {}, '另一部路由器做閘道，或者自訂 DNS'),
				h('div.vh-form', {}, [ kit.field('閘道', gw), kit.field('DNS', dns, '用空格分開兩個。填了之後，裝置不經路由器查網址，分流會不準確。') ]) ])
		]);
		const show = () => { form.hidden = !on.input.checked; };
		on.input.addEventListener('change', show);
		show();
		const v = (x) => x.value.trim();
		const save = () => (on.input.checked || !d.enabled ? Promise.resolve(true) : kit.ask('關閉 DHCP？', '新連接的裝置不會再自動取得地址。除非有另一部路由器負責派地址，否則不要關閉。', '關閉', true)).then(ok =>
			ok && kit.api('lan_net', { dhcp: on.input.checked ? { enabled: true, start: v(start), end: v(end), lease: +lease.value, gateway: v(gw), dns: v(dns) } : { enabled: false } })
				.then(() => { kit.say('已儲存，裝置重新連接後就會用新設定'); return this.reload(); }));
		return kit.card('DHCP 伺服器', [ on, form, kit.button('儲存', save, 'primary.wide') ], '自動派 IP 地址給連接的裝置。');
	},

	fixed(j) {
		return kit.card('固定 IP', [
			j.hosts.length ? h('ul.vh-list', {}, j.hosts.map(x => h('li', {}, h('button', { type: 'button', on: { click: () => this.edit(x) } }, [
				h('i', {}, kit.icon(kit.guess(x.name, x.mac).kind)),
				h('span', {}, [ h('b', {}, x.name || x.mac.toUpperCase()), h('small', {}, x.mac.toUpperCase()) ]),
				h('em', {}, x.ip)
			])))) : h('p.vh-sub', {}, '沒有裝置用固定 IP。')
		], '這些裝置每次都拿到同一個地址。NAS、打印機和開放了端口的裝置適合用。', kit.button('加入', () => this.edit(null), 'primary'));
	},

	edit(x) {
		const free = this.devices.filter(d => !this.j.hosts.some(k => k.mac == d.mac));
		const pick = kit.select(free.map(d => [ d.mac, (d.name || d.hostname || d.mac) + (d.ip ? '（' + d.ip + '）' : '') ]).concat([ [ '', '其他裝置' ] ]), x ? x.mac : '', () => show(true));
		const mac = kit.input(x ? x.mac.toUpperCase() : '', { placeholder: 'AA:BB:CC:DD:EE:FF', disabled: !!x });
		const ip = kit.input(x ? x.ip : '', { inputmode: 'decimal', placeholder: this.j.dhcp.start });
		const m = kit.field('MAC 地址', mac), error = h('p.vh-bad');
		if (!x && free.length) pick.value = free[0].mac;
		const show = (fill) => {
			const d = this.devices.filter(k => k.mac == pick.value)[0];
			m.hidden = !x && !!d;
			if (fill && !x) { mac.value = d ? d.mac : ''; ip.value = d && d.ip || ''; }
		};
		show(true);
		const send = (to) => kit.api('device_net', { mac: mac.value.trim(), fixed_ip: to }).then(() => { ui.hideModal(); return this.reload(); }, e => { error.textContent = e.message; });
		ui.showModal(x ? '更改固定 IP' : '加入固定 IP', [
			h('div.vh-form', {}, [ x ? h('p.vh-sub', {}, x.name) : kit.field('裝置', pick), m, kit.field('IP', ip) ]), error,
			h('div.right', {}, [
				x ? kit.button('刪除', () => send(''), 'cbi-button-negative') : null,
				h('button.btn', { type: 'button', on: { click: () => ui.hideModal() } }, '取消'),
				kit.button('儲存', () => ip.value.trim() ? send(ip.value.trim()) : (error.textContent = '請填寫 IP'), 'primary')
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
