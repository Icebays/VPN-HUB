'use strict';
'require view';
'require vhos.kit as kit';

/* vhOS settings: client or server, backup, update, restart, start over. */

const { h } = kit;

return view.extend({
	load() { return Promise.all([ kit.api('system'), kit.api('upgrade_state').catch(() => ({})), kit.api('mode').catch(() => null) ]); },

	render([ s, u, m ]) {
		const file = h('input', { type: 'file', accept: '.json,application/json', hidden: true });
		file.addEventListener('change', () => {
			const f = file.files[0];
			file.value = '';
			if (f) this.restore(f).catch(e => kit.fail(e));
		});

		const up = kit.card('更新', []);
		const show = (u) => up.replaceChildren(...[
			h('h3', {}, '更新'),
			kit.row('目前版本', u.current || '未知'),
			u.latest ? kit.row('最新版本', u.latest) : null,
			u.error ? h('p.vh-bad', {}, '上次更新失敗：' + u.error) : null,
			u.state == 'installing' ? h('p.spinning', {}, '正在更新，網絡會中斷約一分鐘') : u.available ? kit.button('更新到 ' + u.latest, () =>
				kit.ask('更新到 ' + u.latest + '？', '設定和配對都會保留。期間網絡會中斷約一分鐘。', '更新').then(ok => ok && kit.api('upgrade', {}).then(() => { show(Object.assign({}, u, { state: 'installing' })); return this.follow(show); })), 'primary.wide')
				: kit.button('檢查更新', () => kit.api('upgrade').then(n => { show(n); if (!n.latest) throw new Error('連不上主機和 GitHub，稍後再試'); if (!n.available) kit.say('已是最新版本'); }), 'wide')
		].filter(x => x));
		show(u);

		return h('div.vh-page', {}, h('div.vh-cols', {}, [
			m ? kit.modeCard(m) : null,
			kit.card('備份', [
				h('p.vh-note', {}, '備份裏面有 Wi-Fi 密碼和訂閱連結，不要傳給別人。'), file,
				kit.button('下載備份', () => this.save(s), 'primary.wide'),
				kit.button('用備份還原', () => { file.click(); }, 'wide')
			], 'Wi-Fi、訂閱、裝置、端口和 DDNS。換另一部路由器也可以用。'),
			up,
			kit.card('路由器', [
				kit.row('型號', s.model || '—'),
				kit.row('系統', s.firmware || '—'),
				kit.row('已開機', kit.time(s.uptime)),
				s.memory && s.memory.total ? kit.row('記憶體', '已用 ' + Math.round((1 - s.memory.available / s.memory.total) * 100) + '%') : null,
				kit.button('重新啟動', () => kit.ask('重新啟動路由器？', '全屋會斷網約兩分鐘。', '重新啟動').then(ok => ok && kit.api('reboot', {}).then(() => kit.say('正在重新啟動'))), 'wide'),
				kit.button('重設為首次設定', () => this.reset(), 'wide.cbi-button-negative')
			])
		]));
	},

	follow(show) {
		return new Promise(r => window.setTimeout(r, 5000)).then(() => kit.api('upgrade_state')).then(u => {
			show(u);
			if (u.state == 'installing') return this.follow(show);
			if (!u.error) window.location.reload();
		}, () => this.follow(show));
	},

	save(s) {
		return kit.api('backup').then(j => {
			const d = new Date(), a = h('a', {
				href: URL.createObjectURL(new Blob([ JSON.stringify(j, null, 1) ], { type: 'application/json' })),
				download: 'vpnhub-%s-%04d%02d%02d.json'.format((s.name || 'router').replace(/[^\w\-]+/g, '_'), d.getFullYear(), d.getMonth() + 1, d.getDate())
			});
			document.body.appendChild(a);
			a.click();
			a.remove();
			window.setTimeout(() => URL.revokeObjectURL(a.href), 10000);
		});
	},

	restore(f) {
		return f.text().then(t => {
			let b = null;
			try { b = JSON.parse(t); } catch (e) { /* below */ }
			if (!b || b.vpnhub_router_backup != 1) throw new Error('這不是路由器備份');
			return kit.ask('用這個備份還原？', '備份來自「' + (b.name || '路由器') + '」，' + new Date(b.time * 1000).toLocaleDateString() + '。現在的 Wi-Fi、訂閱、裝置和端口設定都會被取代。', '還原', true).then(ok => {
				if (!ok) return;
				return kit.api('restore', { backup: b }).then(r => kit.confirmWifi(r.pending).then(() => kit.say('已還原' + (r.skipped_ports ? '，有 ' + r.skipped_ports + ' 條端口規則不適用於這個網絡' : ''))));
			});
		});
	},

	reset() {
		const pw = kit.secret('', { autocomplete: 'current-password' });
		return kit.ask('重設為首次設定？', [ '所有設定都會清除，包括 Wi-Fi、訂閱和配對的 App。安裝了的套件會保留。', h('div.vh-form', {}, kit.field('路由器密碼', pw)) ], '重設', true).then(ok => {
			if (!ok) return;
			return kit.api('reset', { password: pw.input.value }).then(r => kit.ask('路由器正在重新啟動', r.ssid ? '一分鐘後連接 Wi-Fi「' + r.ssid + '」，密碼 ' + r.key + '，設定頁面會自動彈出。' : '一分鐘後用網線連接，再打開 http://' + r.lan_ip + '。', '知道'));
		});
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
