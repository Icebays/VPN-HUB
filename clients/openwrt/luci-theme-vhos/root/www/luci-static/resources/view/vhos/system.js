'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: the router itself. Its password, name, clock, lights, a restart at night, the log. */

const { h } = kit;
const DAYS = [ '日', '一', '二', '三', '四', '五', '六' ];
const ZONE = {
	'Asia/Hong_Kong': '香港', 'Asia/Shanghai': '北京、上海', 'Asia/Taipei': '台北', 'Asia/Macau': '澳門', 'Asia/Singapore': '新加坡', 'Asia/Kuala_Lumpur': '吉隆坡', 'Asia/Manila': '馬尼拉',
	'Asia/Tokyo': '東京', 'Asia/Seoul': '首爾', 'Asia/Bangkok': '曼谷', 'Asia/Ho_Chi_Minh': '胡志明市', 'Asia/Jakarta': '雅加達', 'Asia/Kolkata': '印度', 'Asia/Dubai': '杜拜',
	'Europe/Moscow': '莫斯科', 'Europe/Istanbul': '伊斯坦堡', 'Europe/Berlin': '柏林', 'Europe/Paris': '巴黎', 'Europe/London': '倫敦', 'UTC': 'UTC',
	'America/Sao_Paulo': '聖保羅', 'America/Toronto': '多倫多', 'America/New_York': '紐約', 'America/Chicago': '芝加哥', 'America/Denver': '丹佛',
	'America/Los_Angeles': '洛杉磯', 'America/Vancouver': '溫哥華', 'Australia/Perth': '珀斯', 'Australia/Sydney': '悉尼', 'Pacific/Auckland': '奧克蘭'
};

return view.extend({
	load() { return kit.api('sys'); },

	render(j) {
		this.page = h('div.vh-page');
		this.draw(j);
		return this.page;
	},

	draw(j) {
		this.page.replaceChildren(h('div.vh-cols', {}, [ this.password(), this.general(j), this.clock(j), this.restart(j) ]), this.log());
	},

	password() {
		const was = kit.secret('', { autocomplete: 'current-password' }), to = kit.secret(''), again = kit.secret('');
		const save = () => {
			if (to.input.value.length < 8) throw new Error('新密碼最少 8 個字元');
			if (to.input.value != again.input.value) throw new Error('兩次輸入的新密碼不同');
			return kit.api('password', { password: was.input.value, 'new': to.input.value }).then(() => {
				[ was, to, again ].forEach(x => { x.input.value = ''; });
				kit.say('管理密碼已更改');
			}, e => { throw e.status == 403 ? new Error('現在的密碼不正確') : e.status == 429 ? new Error('錯得太多次，10 分鐘後再試') : e; });
		};
		return kit.card('管理密碼', [
			h('div.vh-form', {}, [ kit.field('現在的密碼', was), kit.field('新密碼', to, '最少 8 個字元'), kit.field('再輸入一次', again) ]),
			kit.button('更改密碼', save, 'primary.wide')
		], '登入這個頁面和 SSH 都用這個密碼。');
	},

	general(j) {
		const name = kit.input(j.name, { maxlength: 63 });
		return kit.card('路由器', [
			h('div.vh-form', {}, kit.field('名稱', name, '只可以用英文字母、數字和連字號')),
			j.leds.supported ? kit.toggle('指示燈', j.leds.on, (v) => kit.api('sys', { leds: v }).then(() => kit.say(v ? '指示燈已開啟' : '指示燈已關閉')), '晚上嫌燈光刺眼可以關閉') : null,
			kit.button('儲存', () => kit.api('sys', { name: name.value.trim() }).then(() => kit.say('已儲存')), 'primary.wide')
		]);
	},

	clock(j) {
		const zone = kit.select(j.zones.map(z => [ z, ZONE[z] || z ]), (j.zone || '').replace(/ /g, '_'));
		const ntp = kit.toggle('自動對時', j.ntp, null, '由互聯網取得準確時間');
		const again = (a, text) => kit.api('sys', a).then(n => { kit.say(text); this.draw(n); });
		return kit.card('時間', [
			kit.row('路由器時間', j.time.substring(0, 16)),
			h('div.vh-form', {}, kit.field('時區', zone)), ntp,
			kit.button('儲存', () => again({ zone: zone.value, ntp: ntp.input.checked }, '已儲存'), 'primary.wide'),
			kit.button('用這部裝置的時間', () => again({ now: Math.floor(Date.now() / 1000) }, '時間已更新'), 'wide')
		], '定時重新啟動、裝置上網時間表和用量都跟這個時間。');
	},

	restart(j) {
		const r = j.reboot, on = kit.toggle('開啟', r.enabled), time = h('input', { type: 'time', value: r.time });
		const picked = r.days.length ? r.days : [ 1 ];
		const day = DAYS.map((d, i) => h('label.vh-day', {}, [ h('input', { type: 'checkbox', checked: picked.indexOf(i) >= 0 }), h('span', {}, d) ]));
		const form = h('div', {}, [ h('div.vh-days', {}, day), kit.field('時間', time) ]);
		const show = () => { form.hidden = !on.input.checked; };
		on.input.addEventListener('change', show);
		show();
		const save = () => kit.api('sys', { reboot: { enabled: on.input.checked, time: time.value || '04:30', days: day.map((d, i) => d.firstChild.checked ? i : -1).filter(i => i >= 0) } })
			.then(() => kit.say(on.input.checked ? '定時重新啟動已開啟' : '定時重新啟動已關閉'));
		return kit.card('定時重新啟動', [ on, form, kit.button('儲存', save, 'primary.wide') ], '每星期重新啟動一次可以清理記憶體。期間斷網約兩分鐘，揀沒有人用的時間。');
	},

	log() {
		const text = h('pre.vh-log', { hidden: true, tabindex: '0' });
		const read = () => kit.api('log').then(j => { text.hidden = false; text.textContent = j.lines.join('\n') || '沒有記錄'; });
		return kit.card('系統日誌', text, '最新的在最上面，最多 400 行。', kit.button('讀取', read));
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
