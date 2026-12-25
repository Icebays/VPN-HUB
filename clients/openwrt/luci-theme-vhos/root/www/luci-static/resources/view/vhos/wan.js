'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: how the router reaches the internet provider. */

const { h } = kit;

return view.extend({
	load() { return kit.api('wan'); },

	render(j) {
		this.j = j;
		const st = this.state = h('div');
		const f = this.f = {};
		const more = h('div.vh-form');
		let proto = [ 'dhcp', 'pppoe', 'static' ].indexOf(j.proto) < 0 ? 'dhcp' : j.proto;

		const draw = () => {
			more.replaceChildren(...{
				dhcp: () => [ h('p.vh-sub', {}, '路由器向寬頻機自動拿地址，不用填資料。寬頻機已經負責撥號的話就選這個。') ],
				pppoe: () => [
					kit.field('寬頻用戶名', f.username = kit.input(j.username)),
					kit.field('寬頻密碼', f.password = kit.secret('', { placeholder: j.has_password ? '不變' : '' }))
				],
				static: () => [
					kit.field('IP', f.ipaddr = kit.input(j.ipaddr, { inputmode: 'decimal', placeholder: '203.0.113.2' })),
					kit.field('子網掩碼', f.netmask = kit.input(j.netmask || '255.255.255.0', { inputmode: 'decimal' })),
					kit.field('閘道', f.gateway = kit.input(j.gateway, { inputmode: 'decimal', placeholder: '203.0.113.1' }))
				]
			}[proto]());
		};
		draw();

		f.dns = kit.input((j.dns || []).join(' '), { placeholder: '由寬頻商提供' });
		f.vlan = kit.input(j.vlan || '', { inputmode: 'numeric', placeholder: '沒有' });
		f.mtu = kit.input(j.mtu || '', { inputmode: 'numeric', placeholder: '自動' });
		f.mac = kit.input(j.mac, { placeholder: '路由器原本的' });
		f.ipv6 = j.has_ipv6 ? kit.toggle('IPv6', j.ipv6) : null;

		const save = () => kit.ask('更改上網方式？', '全屋會斷網約半分鐘。資料填錯的話會上不到網，但仍然可以回到這一頁更改。', '更改').then(ok => {
			if (!ok) return;
			const v = (x) => x.value.trim();
			const a = { proto, dns: v(f.dns), vlan: v(f.vlan) || 0, mtu: v(f.mtu) || 0, mac: v(f.mac) };
			if (f.ipv6) a.ipv6 = f.ipv6.input.checked;
			if (proto == 'pppoe') Object.assign(a, { username: v(f.username), password: v(f.password.input) });
			if (proto == 'static') Object.assign(a, { ipaddr: v(f.ipaddr), netmask: v(f.netmask), gateway: v(f.gateway) });
			return kit.api('wan', a).then(n => { this.j = n; kit.say('已儲存，正在重新連接'); return this.follow(); });
		});

		this.show(j.status);
		kit.every(8, () => kit.api('wan').then(n => this.show(n.status)));
		const known = [ 'dhcp', 'pppoe', 'static' ].indexOf(j.proto) >= 0;

		return h('div.vh-page', {}, [
			h('div.vh-cols', {}, [
				kit.card('上網方式', [
					known ? null : h('p.vh-sub', {}, '現在用的是「' + (j.proto || '未設定') + '」，要在高級模式更改。在這裏儲存會取代它。'),
					kit.segment([ [ 'dhcp', '自動' ], [ 'pppoe', 'PPPoE' ], [ 'static', '固定 IP' ] ], proto, (p) => { proto = p; draw(); }, '上網方式'),
					more,
					h('details.vh-more', { open: !!(j.vlan || j.mac || j.mtu || (j.dns || []).length) }, [
						h('summary', {}, '寬頻商有特別要求才需要填'),
						h('div.vh-form', {}, [
							kit.field('DNS', f.dns, '用空格分開兩個'),
							kit.field('VLAN', f.vlan),
							kit.field('MTU', f.mtu),
							kit.field('MAC 地址', f.mac, '有些寬頻商只認舊路由器的 MAC'),
							f.ipv6
						])
					]),
					kit.button('儲存', save, 'primary.wide')
				]),
				st
			])
		]);
	},

	show(w) {
		this.state.replaceChildren(kit.card('狀態', [
			h('div.vh-state.' + (w.up ? 'ok' : 'bad'), {}, w.up ? '已連接' : '未連接'),
			h('p.vh-sub', {}, w.up ? '已連接 ' + kit.time(w.uptime) : !w.link ? '寬頻線沒有訊號，檢查網線有沒有插好' :
				w.error == 'AUTH_FAILED' || w.error == 'PPP_AUTH_FAILED' ? '寬頻商拒絕登入，檢查用戶名和密碼' : '路由器還未取得地址'),
			kit.row('IP', w.ip || '—'),
			kit.row('公網 IP', w.ip ? (w.public ? '是' : '不是') : '—'),
			kit.row('閘道', w.gateway || '—'),
			kit.row('DNS', (w.dns || []).join('、') || '—')
		]));
	},

	/* The line takes a moment to come back. */
	follow() {
		let left = 10;
		const next = () => new Promise(r => window.setTimeout(r, 3000)).then(() => kit.api('wan')).then(n => {
			this.show(n.status);
			if (n.status.up) return kit.say('已連接互聯網');
			if (--left > 0) return next();
			throw new Error('還未連接到互聯網，請檢查填寫的資料');
		});
		return next();
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
