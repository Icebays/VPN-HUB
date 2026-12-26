'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS: Wi-Fi. One name for every band, or each band on its own. */

const { h } = kit;
const BAND = { '2g': '2.4G', '5g': '5G', '6g': '6G', '60g': '60G' };
const ENC = {
	'none': '沒有密碼（任何人都能用）', 'psk2': 'WPA2（最兼容）', 'psk-mixed': 'WPA／WPA2（很舊的裝置）',
	'sae-mixed': 'WPA2／WPA3（建議）', 'sae': 'WPA3（只限較新的裝置）', 'owe': 'OWE（加密但不用密碼）'
};

function width(m) {
	const n = parseInt(m.replace(/^\D+/, ''));
	return n + ' MHz' + (/^EHT/.test(m) ? '（Wi-Fi 7）' : /^HE/.test(m) ? '（Wi-Fi 6）' : /^VHT/.test(m) ? '（Wi-Fi 5）' : '（Wi-Fi 4）');
}

return view.extend({
	load() { return kit.api('wifi'); },

	render(j) {
		if (!j.supported)
			return h('div.vh-page', {}, kit.card('Wi-Fi', h('p', {}, '這部路由器沒有 Wi-Fi，裝置要用網線或另一部 Wi-Fi 路由器連接。')));

		const all = j.radios;
		const same = all.length > 1 && all.every(r => r.ssid == all[0].ssid && r.key == all[0].key);
		const forms = h('div.vh-cols');
		this.one = same;

		const draw = () => {
			this.forms = this.one ? [ this.form(all, '所有頻段') ] : all.map(r => this.form([ r ], BAND[r.band] || r.band));
			forms.replaceChildren(...this.forms.map(f => f.el), ...(this.one ? [ this.radios(all) ] : []));
		};
		draw();
		if (j.pending) kit.confirmWifi(j.pending).catch(e => kit.fail(e)).then(() => window.location.reload());

		return h('div.vh-page', {}, [
			all.length > 1 ? h('section.vh-box.slim', {}, kit.toggle(all.map(r => BAND[r.band] || r.band).filter((b, i, l) => l.indexOf(b) == i).join('、') + ' 用同一個名', same, (v) => { this.one = v; draw(); return Promise.resolve(); }, '裝置會自己揀較快的一個')) : null,
			forms
		]);
	},

	/* Name, password and encryption of one band, or of all of them. */
	form(list, title) {
		const r = list[0];
		const encs = r.encryptions.slice();
		if (r.encryption && encs.indexOf(r.encryption) < 0) encs.push(r.encryption);
		const f = {
			list,
			ssid: kit.input(r.ssid, { maxlength: 32 }),
			key: kit.secret(r.key, { maxlength: 63 }),
			on: kit.toggle('開啟', list.some(x => x.enabled)),
			hidden: kit.toggle('隱藏名稱', r.hidden)
		};
		const key = kit.field('密碼', f.key, '最少 8 個字元');
		const lock = () => { key.hidden = f.enc.value == 'none' || f.enc.value == 'owe'; };
		f.enc = kit.select(encs.map(e => [ e, ENC[e] || e ]), r.encryption, lock);
		lock();
		if (list.length == 1) f.radio = this.radioFields(r);
		f.el = kit.card(title, [ f.on, h('div.vh-form', {}, [ kit.field('名稱', f.ssid), key, kit.field('加密方式', f.enc) ]), f.hidden, f.radio ? h('div.vh-form', {}, f.radio.fields) : null, this.button() ]);
		return f;
	},

	button() { return kit.button('儲存', () => this.save(), 'primary.wide'); },

	radioFields(r) {
		const ch = kit.select([ [ 'auto', '自動' ] ].concat((r.channels || []).map(c => [ String(c), String(c) + (c.dfs ? '（雷達頻道）' : '') ])), r.channel);
		const modes = (r.htmodes || []).slice();
		if (r.htmode && modes.indexOf(r.htmode) < 0) modes.unshift(r.htmode);
		const ht = kit.select(modes.map(m => [ m, width(m) ]), r.htmode);
		return { id: r.id, ch, ht, fields: [ kit.field('頻道', ch), modes.length ? kit.field('頻寬', ht) : null ] };
	},

	radios(all) {
		this.shared = all.map(r => Object.assign(this.radioFields(r), { band: BAND[r.band] || r.band }));
		return kit.card('頻道和頻寬', this.shared.map(s => [ h('h4', {}, s.band), h('div.vh-form.two', {}, s.fields) ]).concat([ this.button() ]), '一般用「自動」就可以。附近很多 Wi-Fi 時，換頻道可能會快一點。');
	},

	save() {
		const radios = [];
		for (const f of this.forms) {
			const open = f.enc.value == 'none' || f.enc.value == 'owe', on = f.on.input.checked;
			if (on && !f.ssid.value.trim()) return Promise.reject(new Error('請填寫 Wi-Fi 名稱'));
			if (on && !open && f.key.input.value.length < 8) return Promise.reject(new Error('Wi-Fi 密碼最少要 8 個字元'));
			f.list.forEach(r => {
				const x = f.radio || this.shared.filter(s => s.id == r.id)[0];
				const a = { id: r.id, enabled: on };
				/* 6G takes WPA3 only: with one form for all bands it keeps to that. */
				const enc = f.enc.value == r.encryption || r.encryptions.indexOf(f.enc.value) >= 0 ? f.enc.value : open ? null : r.encryptions[0];
				if (on) Object.assign(a, { ssid: f.ssid.value, hidden: f.hidden.input.checked, channel: x.ch.value }, enc ? { encryption: enc } : {}, open ? {} : { key: f.key.input.value }, x.ht.value ? { htmode: x.ht.value } : {});
				radios.push(a);
			});
		}
		const off = radios.every(r => !r.enabled);
		return kit.ask(off ? '關閉所有 Wi-Fi？' : '更改 Wi-Fi？', off ? '之後要用網線才進到這一頁。' : '所有用 Wi-Fi 的裝置會斷線。改了名稱或密碼的話，每部裝置都要重新連接。', off ? '關閉 Wi-Fi' : '更改', off).then(ok => {
			if (!ok) return;
			return kit.api('wifi', { radios }).then(r => kit.confirmWifi(r.pending)).then(() => window.location.reload());
		});
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
