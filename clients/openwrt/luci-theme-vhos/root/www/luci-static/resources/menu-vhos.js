'use strict';
'require baseclass';
'require ui';
'require vhos.kit as kit';

/*
 * vhOS menu. Simple and advanced are the pages of admin/vhos: tabs at the top, on a phone the
 * simple ones at the bottom. Expert is the rest of the LuCI menu tree as a left sidebar. Each top-level category is a group that
 * opens and closes; the page's own tabs (the fourth level) go above the content, as in
 * every LuCI theme. On a phone the sidebar slides in from the left.
 */

/* admin/vhos/*: the everyday pages, and the ones a step further. */
const LEVELS = [
	{ id: 'simple', title: '簡易', pages: { home: 'router', wan: 'globe', wifi: 'wifi', devices: 'devices', vpn: 'key', server: 'server' } },
	{ id: 'advanced', title: '進階', pages: { lan: 'lan', guest: 'guest', ports: 'port', ddns: 'name', routes: 'route', split: 'split', hop: 'hop', system: 'system', backup: 'backup' } }
];

/* Not shown before there is a VPN; the page to add one is (not on a server). */
const VPN_PAGES = [ 'split', 'hop' ];

const icons = {
	status: 'M4 13h3l2-6 4 12 2-6h5',
	system: 'M12 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6M12 3v2.5M12 18.5V21M21 12h-2.5M5.5 12H3M18.4 5.6l-1.8 1.8M7.4 16.6l-1.8 1.8M18.4 18.4l-1.8-1.8M7.4 7.4 5.6 5.6',
	services: 'M4 6.5h16v11H4zM8 10.5h8M8 13.5h5',
	network: 'M12 4v5M6 15v-3h12v3M4 15h4v5H4zM10 15h4v5h-4zM16 15h4v5h-4zM9 4h6',
	vpn: 'M12 3 5 5.8v5.6c0 4.4 2.9 7.8 7 9.2 4.1-1.4 7-4.8 7-9.2V5.8zM9 12l2 2 4-4',
	nas: 'M4 5h16v6H4zM4 13h16v6H4zM7.5 8h.01M7.5 16h.01',
	statistics: 'M5 20V10M10 20V4M15 20v-7M20 20v-11',
	docker: 'M3 12h18c0 4-3.5 7-9 7s-9-3-9-7zM6 9h3v3H6zM9 6h3v3H9zM12 9h3v3h-3zM9 9h3v3H9z',
	control: 'M5 7h14M5 12h14M5 17h14M9 5v4M15 10v4M8 15v4',
	logout: 'M14 4h4.5A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H14M10 8l-4 4 4 4M6 12h10',
	other: 'M5 5h6v6H5zM13 5h6v6h-6zM5 13h6v6H5zM13 13h6v6h-6z'
};

function icon(name) {
	const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
	const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
	svg.setAttribute('viewBox', '0 0 24 24');
	svg.setAttribute('aria-hidden', 'true');
	path.setAttribute('d', icons[name] || icons.other);
	svg.appendChild(path);
	return svg;
}

return baseclass.extend({
	__init__() {
		this.bindShell();
		/* LuCI keeps the menu for the session, but a client and a server have other pages. */
		try {
			const mode = document.body.dataset.mode;
			if (sessionStorage.getItem('vhos-mode') != mode) ui.menu.flushCache();
			sessionStorage.setItem('vhos-mode', mode);
		} catch (e) { /* no storage: nothing kept either */ }
		ui.menu.load().then(L.bind(this.render, this));
	},

	render(tree) {
		let node = tree;
		let url = '';

		this.renderLevels(tree);
		this.renderModeMenu(tree);

		if (L.env.dispatchpath.length >= 3 && L.env.dispatchpath[1] != 'vhos') {
			for (let i = 0; i < 3 && node; i++) {
				node = node.children[L.env.dispatchpath[i]];
				url = url + (url ? '/' : '') + L.env.dispatchpath[i];
			}

			if (node)
				this.renderTabMenu(node, url);
		}
	},

	/* Simple / advanced / expert, and the tabs of the first two. */
	renderLevels(tree) {
		const box = document.querySelector('#vh-level');
		const admin = (tree.children || {}).admin;
		const easy = admin && ui.menu.getChildren(admin).filter(c => c.name == 'vhos')[0];

		if (!box || !easy)
			return;

		const path = L.env.dispatchpath;
		const pages = ui.menu.getChildren(easy).filter(p => kit.hasVpn() || p.name == path[2] || VPN_PAGES.indexOf(p.name) < 0 && !(p.name == 'vpn' && kit.isServer()));
		const inside = path[1] == 'vhos';
		const here = inside ? LEVELS.filter(l => l.pages[path[2]])[0] : null;
		const first = (l) => pages.filter(p => l.pages[p.name])[0];
		const item = (title, url, on) => kit.h('a', { href: url, 'aria-current': on ? 'page' : null }, title);

		/* Coming back to expert goes to the page it was left at. */
		let last = null;
		try {
			if (!inside) localStorage.setItem('vhos-expert', path.join('/'));
			last = localStorage.getItem('vhos-expert');
		} catch (e) { /* no storage: the overview */ }
		if (!/^admin\/(?!vhos|logout)[\w\-/]+$/.test(last || '')) last = 'admin/status/overview';

		LEVELS.forEach(l => { const p = first(l); if (p) box.appendChild(item(l.title, L.url('admin/vhos', p.name), l == here)); });
		box.appendChild(item('高級', L.url(last), !inside));
		box.hidden = false;

		if (!here)
			return;

		const tabs = document.querySelector('#vh-tabs');
		tabs.classList.add('vh-tabs-' + here.id);
		pages.filter(p => here.pages[p.name]).forEach(p => {
			tabs.appendChild(kit.h('a', { href: L.url('admin/vhos', p.name), 'aria-current': p.name == path[2] ? 'page' : null },
				[ kit.icon(here.pages[p.name]), kit.h('span', {}, p.name == 'vpn' && !kit.hasVpn() ? '加入 VPN' : p.title) ]));
		});
		tabs.hidden = false;
		const on = tabs.querySelector('[aria-current]');
		if (on && tabs.scrollWidth > tabs.clientWidth)
			tabs.scrollLeft = on.offsetLeft - tabs.clientWidth / 2;
	},

	/* Phone: the burger opens the sidebar, the scrim or Escape closes it. */
	bindShell() {
		const side = document.querySelector('#vh-side');
		const scrim = document.querySelector('#vh-scrim');
		const burger = document.querySelector('#vh-burger');

		if (!side || !burger)
			return;

		const set = (open) => {
			document.body.classList.toggle('vh-menu-open', open);
			burger.setAttribute('aria-expanded', open);
		};

		burger.addEventListener('click', () => set(!document.body.classList.contains('vh-menu-open')));
		scrim.addEventListener('click', () => set(false));
		document.addEventListener('keydown', (ev) => { if (ev.key == 'Escape') set(false); });
	},

	renderTabMenu(tree, url, level) {
		const container = document.querySelector('#tabmenu');
		const ul = E('ul', { 'class': 'tabs' });
		const children = ui.menu.getChildren(tree);
		let activeNode = null;

		children.forEach(child => {
			const isActive = (L.env.dispatchpath[3 + (level || 0)] == child.name);
			const className = 'tabmenu-item-%s %s'.format(child.name, isActive ? 'active' : '');

			ul.appendChild(E('li', { 'class': className }, [
				E('a', { 'href': L.url(url, child.name) }, [ _(child.title) ])
			]));

			if (isActive)
				activeNode = child;
		});

		if (ul.children.length == 0)
			return E([]);

		container.appendChild(ul);
		container.style.display = '';

		if (activeNode)
			this.renderTabMenu(activeNode, url + '/' + activeNode.name, (level || 0) + 1);

		return ul;
	},

	/* The sidebar for one mode (usually "admin"): a group per category, a link per page. */
	renderMainMenu(tree, url) {
		const nav = document.querySelector('#vh-menu');
		const cats = ui.menu.getChildren(tree).filter(c => c.name != 'vhos');
		const current = L.env.dispatchpath;
		let crumb = null;

		nav.innerHTML = '';

		cats.forEach(cat => {
			const pages = ui.menu.getChildren(cat);
			const catUrl = url + '/' + cat.name;
			const inCat = current[1] == cat.name;

			if (!pages.length) {
				const link = E('a', {
					'class': 'vh-item vh-solo' + (inCat ? ' active' : '') + (cat.name == 'logout' ? ' vh-logout' : ''),
					'href': L.url(catUrl)
				}, [ icon(cat.name), E('span', {}, [ _(cat.title) ]) ]);

				nav.appendChild(link);

				if (inCat)
					crumb = [ _(cat.title) ];

				return;
			}

			const list = E('ul', { 'class': 'vh-pages' });
			const head = E('button', {
				'class': 'vh-item vh-group-head',
				'type': 'button',
				'aria-expanded': inCat ? 'true' : 'false'
			}, [ icon(cat.name), E('span', {}, [ _(cat.title) ]), E('i', { 'class': 'vh-caret', 'aria-hidden': 'true' }) ]);
			const group = E('div', { 'class': 'vh-group' + (inCat ? ' open current' : ''), 'data-name': cat.name }, [
				head,
				E('div', { 'class': 'vh-fold' }, [ list ])
			]);

			pages.forEach(page => {
				const active = inCat && current[2] == page.name;

				list.appendChild(E('li', {}, [
					E('a', {
						'class': active ? 'active' : null,
						'href': L.url(catUrl, page.name),
						'aria-current': active ? 'page' : null
					}, [ _(page.title) ])
				]));

				if (active)
					crumb = [ _(cat.title), _(page.title) ];
			});

			head.addEventListener('click', () => {
				const open = !group.classList.contains('open');
				group.classList.toggle('open', open);
				head.setAttribute('aria-expanded', open);
			});

			nav.appendChild(group);
		});

		/* Logout last, at the foot of the sidebar. */
		const logout = nav.querySelector('.vh-logout');
		if (logout)
			nav.appendChild(logout);

		if (crumb && current[1] != 'vhos')
			this.renderCrumb(crumb);

		const active = nav.querySelector('a.active');
		if (active && active.scrollIntoView)
			active.scrollIntoView({ block: 'nearest' });
	},

	renderCrumb(parts) {
		const box = document.querySelector('#vh-crumb');
		if (!box)
			return;

		box.innerHTML = '';
		parts.forEach((p, i) => box.appendChild(i == parts.length - 1 ? E('b', {}, [ p ]) : E('span', {}, [ p ])));
	},

	renderModeMenu(tree) {
		const ul = document.querySelector('#modemenu');
		const children = ui.menu.getChildren(tree);

		children.forEach((child, index) => {
			const isActive = L.env.requestpath.length
				? child.name === L.env.requestpath[0]
				: index === 0;

			ul.appendChild(E('li', { 'class': isActive ? 'active' : '' }, [
				E('a', { 'href': L.url(child.name) }, [ _(child.title) ])
			]));

			if (isActive)
				this.renderMainMenu(child, child.name);
		});

		if (ul.children.length > 1)
			ul.style.display = '';
	}
});
