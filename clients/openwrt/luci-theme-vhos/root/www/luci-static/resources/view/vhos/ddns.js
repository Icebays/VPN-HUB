'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: a name that follows the home's changing address. */

const { h } = kit;
const PROVIDERS = [
	[ 'cloudflare', 'Cloudflare' ], [ 'duckdns', 'DuckDNS（免費）' ], [ 'dynv6', 'dynv6（免費）' ], [ 'noip', 'No-IP' ], [ 'dynu', 'Dynu（免費）' ],
	[ 'dnspod', 'DNSPod（騰訊雲）' ], [ 'aliyun', '阿里雲' ], [ 'dyndns2', '其他 DynDNS2 服務' ], [ 'custom', '自訂網址' ]
];
/* Cloudflare's page for a new token, the two permissions filled in. */
const CF_TOKEN = 'https://dash.cloudflare.com/profile/api-tokens?permissionGroupKeys=%5B%7B%22key%22%3A%22dns%22%2C%22type%22%3A%22edit%22%7D%2C%7B%22key%22%3A%22zone%22%2C%22type%22%3A%22read%22%7D%5D&accountId=*&zoneId=all&name=VPN-HUB';

return view.extend({
	load() { return kit.api('ddns'); },

	render(j) {
		const f = {}, box = h('div.vh-form'), state = h('div');
		const on = kit.toggle('開啟', j.enabled), v6 = kit.toggle('同時更新 IPv6', j.v6);
		[ 'domain', 'zone', 'username', 'server', 'url' ].forEach(k => { f[k] = kit.input(j[k]); });
		f.token = kit.secret('', { placeholder: j.has_token ? '不變' : '' });
		f.password = kit.secret('', { placeholder: j.has_password ? '不變' : '' });
		let p = j.provider;
		const draw = () => {
			const ali = p == 'aliyun', user = [ 'noip', 'dynu', 'dyndns2', 'aliyun' ].indexOf(p) >= 0;
			box.replaceChildren(...[
				p == 'custom' ? kit.field('更新網址', f.url, '{ip}、{type}、{domain} 會被替換') : kit.field('網域', f.domain, p == 'duckdns' ? '例如 myname.duckdns.org' : '例如 home.example.com'),
				p == 'dyndns2' ? kit.field('更新伺服器', f.server, '例如 members.dyndns.org') : null,
				p == 'cloudflare' ? h('div.vh-f', {}, [ h('a.btn', { href: CF_TOKEN, target: '_blank', rel: 'noopener' }, '到 Cloudflare 建立 Token'), h('small', {}, '權限已填好，登入後確認建立，再把 Token 複製貼上。') ]) : null,
				user ? kit.field(ali ? 'AccessKey ID' : '用戶名', f.username) : null,
				user ? kit.field(ali ? 'AccessKey Secret' : '密碼', f.password) : p == 'custom' ? null : kit.field(p == 'dnspod' ? 'ID,Token' : 'Token', f.token),
				ali ? h('p.vh-sub', {}, '請用只有 AliyunDNSFullAccess 權限的 RAM 子用戶 AccessKey，不要用主帳戶的。') : null
			].filter(x => x));
		};
		draw();
		const show = (s) => state.replaceChildren(kit.card('狀態', [
			h('div.vh-state.' + (!s.enabled ? 'off' : s.error ? 'bad' : 'ok'), {}, !s.enabled ? '未開啟' : s.error ? '更新不到' : '正常'),
			s.enabled && s.error ? h('p.vh-sub', {}, s.error) : null,
			kit.row('網域', s.domain || '—'),
			kit.row('指向的 IP', s.ipv4 || '—'),
			s.ipv6 ? kit.row('IPv6', s.ipv6) : null,
			kit.row('上次更新', s.updated_at ? new Date(s.updated_at * 1000).toLocaleString([], { month: 'numeric', day: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—')
		]));
		show(j);
		const save = () => {
			const b = { provider: p, enabled: on.input.checked, ipv6: v6.input.checked };
			[ 'domain', 'zone', 'username', 'server', 'url' ].forEach(k => { b[k] = f[k].value.trim(); });
			[ 'token', 'password' ].forEach(k => { if (f[k].input.value.trim()) b[k] = f[k].input.value.trim(); });
			if (b.enabled && p != 'custom' && !b.domain) throw new Error('請填寫網域');
			return kit.api('ddns', b).then(r => { show(r); if (r.enabled && r.error) throw new Error(r.error); kit.say(r.enabled ? 'DDNS 已開啟' : '已儲存'); });
		};
		return h('div.vh-page', {}, h('div.vh-cols', {}, [
			kit.card('DDNS', [ on, h('div.vh-form', {}, kit.field('服務商', kit.select(PROVIDERS, p, (v) => { p = v; draw(); }))), box, v6, kit.button('儲存', save, 'primary.wide') ], '寬頻換 IP 之後，自動把網域指向新的 IP。'),
			state
		]));
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
