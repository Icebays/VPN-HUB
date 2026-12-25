'use strict';
'require view';
'require ui';
'require vhos.kit as kit';

/* vhOS: this router as a VPN-HUB server. Who may use it, here; ports, protocols and the rest in its own panel. */

const { h } = kit;
const none = (t) => !t || String(t).startsWith('0001');
const KINDS = [ [ 'app', 'VPN-HUB' ], [ 'sub', '其他 App' ], [ 'wireguard', 'WireGuard' ] ];
const HINT = { app: '用 VPN-HUB App 掃描，或把連結傳給對方。', sub: '適用 Clash、sing-box、v2rayN 和 Shadowrocket。', wireguard: '用 WireGuard 官方 App 掃描。容易被識別，只作備用。' };

return view.extend({
	load() { return this.read(); },

	read() {
		return Promise.all([ kit.hub('GET', '/api/status'), kit.hub('GET', '/api/users') ]).then(([ s, users ]) => { this.s = s; this.users = users || []; this.down = null; })
			.catch(e => { this.down = e; });
	},

	render() {
		this.box = h('div.vh-page');
		this.draw();
		kit.every(10, () => this.read().then(() => { if (!this.box.contains(document.activeElement) || document.activeElement.tagName != 'INPUT') this.draw(); }));
		return this.box;
	},

	draw() {
		if (this.down) {
			this.box.replaceChildren(h('div.vh-cols', {}, kit.card('伺服器', [ h('div.vh-state.bad', {}, '未運行'), h('p.vh-sub', {}, '伺服器程式沒有回應。'),
				kit.button('重新啟動伺服器', () => kit.api('mode', { mode: 'server' }).then(() => new Promise(r => window.setTimeout(r, 8000))).then(() => this.read()).then(() => this.draw()), 'primary.wide') ])));
			return;
		}
		const s = this.s, on = this.users.filter(u => u.live && u.live.online).length;
		this.box.replaceChildren(h('div.vh-cols', {}, [
			kit.card('伺服器', [
				h('div.vh-state.' + (s.sing_box.running ? 'ok' : 'bad'), {}, s.sing_box.running ? '運行中' : '未運行'),
				h('p.vh-sub', {}, on ? on + ' 位用戶正在使用' : '現在沒有人使用'),
				kit.row('地址', s.public_host), kit.row('版本', s.version),
				h('a.btn.wide.primary', { href: s.panel_url, target: '_blank', rel: 'noopener' }, '開啟管理面板'),
				kit.button('重設管理密碼', () => this.password(), 'wide'),
				h('p.vh-note', {}, '端口、協議、多跳、證書和更新都在管理面板設定。')
			]),
			kit.card('用戶', [
				this.users.length ? h('ul.vh-list', {}, this.users.map(u => this.user(u))) : h('p.vh-sub', {}, '還沒有用戶。加一位，再把二維碼給對方掃描。'),
				kit.button('加入用戶', () => this.add(), 'wide' + (this.users.length ? '' : '.primary'))
			], '每人有自己的連結，可以隨時停用。')
		]));
	},

	user(u) {
		const live = u.live || {};
		const says = !u.enabled ? '已停用' : !u.active ? '已過期' : live.online ? '正在使用' : none(u.last_seen) ? '未連接過' : '離線';
		return h('li', {}, h('button.vh-line', { type: 'button', on: { click: () => this.show(u).catch(e => kit.fail(e)) } }, [
			h('i', {}, kit.icon('phone')),
			h('span', {}, [ h('b', {}, u.name), h('small', {}, says + (u.note ? '，' + u.note : '')) ]),
			h('em', {}, kit.bytes((live.upload || 0) + (live.download || 0)))
		]));
	},

	add() {
		const name = kit.input('', { maxlength: 32, placeholder: '例如 媽媽的手機' });
		return kit.ask('加入用戶', h('div.vh-form', {}, kit.field('名稱', name)), '加入').then(ok => {
			if (!ok) return;
			if (!name.value.trim()) throw new Error('請輸入名稱');
			return kit.hub('POST', '/api/users', { name: name.value.trim() }).then(u => this.read().then(() => { this.draw(); return this.show(u); }));
		});
	},

	/* The link and the code of one person, and what can be done about them. */
	show(u) {
		return kit.hub('GET', '/api/users/' + u.id + '/links').then(l => {
			const img = h('img.vh-qr', { alt: u.name + ' 的二維碼' }), hint = h('p.vh-note');
			const link = kit.input('', { readonly: true, 'aria-label': '連結' });
			const pick = (k) => {
				hint.textContent = HINT[k];
				link.value = k == 'app' ? l.open_url || l.app_link : l.sub_url;
				link.hidden = copy.hidden = k == 'wireguard';
				return kit.hub('GET', '/api/users/' + u.id + '/qr?kind=' + k).then(src => { img.src = src; });
			};
			const copy = kit.button('複製連結', () => { link.select(); return (navigator.clipboard ? navigator.clipboard.writeText(link.value) : Promise.reject()).catch(() => document.execCommand('copy')).then(() => kit.say('已複製')); }, 'wide.primary');
			const act = (text, fn, cls) => kit.button(text, () => fn().then(() => { ui.hideModal(); return this.read(); }).then(() => this.draw()), cls);
			ui.showModal(u.name, [
				kit.segment(KINDS, 'app', pick, '給哪個 App'), img, hint, link, copy,
				h('div.vh-btns', {}, [
					act(u.enabled ? '停用' : '啟用', () => kit.hub('PATCH', '/api/users/' + u.id, { enabled: !u.enabled })),
					kit.button('刪除', () => kit.ask('刪除 ' + u.name + '？', '這個連結會即時失效，不能復原。', '刪除', true).then(ok => ok && kit.hub('DELETE', '/api/users/' + u.id).then(() => this.read()).then(() => this.draw())), 'cbi-button-negative'),
					h('button.btn', { type: 'button', on: { click: () => ui.hideModal() } }, '關閉')
				])
			]);
			return pick('app');
		});
	},

	password() {
		const pw = kit.secret('');
		return kit.ask('重設管理密碼', h('div.vh-form', {}, kit.field('新密碼', pw, '最少 8 個字。用戶不受影響。')), '重設').then(ok => {
			if (!ok) return;
			if (pw.input.value.length < 8) throw new Error('管理密碼最少 8 個字');
			return kit.hub('POST', '/api/admin-password', { 'new': pw.input.value }).then(() => kit.say('管理密碼已更改'));
		});
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
