'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: guest Wi-Fi, on a network of its own. */

const { h } = kit;

return view.extend({
	load() { return kit.api('wifi'); },

	render(j) {
		if (!j.supported) return h('div.vh-page', {}, kit.card('訪客 Wi-Fi', h('p', {}, '這部路由器沒有 Wi-Fi。')));
		const g = j.guest;
		const on = kit.toggle('開啟', g.enabled);
		const ssid = kit.input(g.ssid, { maxlength: 32, placeholder: '例如 Home-Guest' }), key = kit.secret(g.key, { maxlength: 63 });
		const mode = kit.segment([ [ 'direct', '直接' ], [ 'split', '分流' ], [ 'vpn', '全部經 VPN' ] ], g.mode, null, '訪客怎樣上網');
		const save = () => {
			const a = { enabled: on.input.checked, mode: mode.value, encryption: g.encryption || 'psk2' };
			if (a.enabled || ssid.value.trim()) a.ssid = ssid.value.trim();
			if (a.enabled || key.input.value) a.key = key.input.value;
			return kit.ask(a.enabled ? '套用訪客 Wi-Fi？' : '關閉訪客 Wi-Fi？', '所有 Wi-Fi 會斷線幾秒，然後自動重新連接。', a.enabled ? '套用' : '關閉').then(ok => ok && kit.api('guest', a).then(() => kit.say('已儲存')));
		};
		return h('div.vh-page', {}, h('div.vh-cols', {}, kit.card('訪客 Wi-Fi', [
			on,
			h('div.vh-form', {}, [ kit.field('名稱', ssid), kit.field('密碼', key, '最少 8 個字元'), kit.hasVpn() ? h('div.vh-f', {}, [ h('label', {}, '訪客怎樣上網'), mode ]) : null ]),
			kit.button('儲存', save, 'primary.wide')
		], '訪客只可以上網，看不到你的電腦、打印機和路由器設定，訪客之間也互相看不到。')));
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
