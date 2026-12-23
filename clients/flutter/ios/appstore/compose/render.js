// Frames the App Store screenshots with an English caption on top.
// 1. Take plain ones: the App Store listing workflow with "plain" (artifact
//    store-screenshots), or apple/Demo/screenshots.sh with ONLY=store.
// 2. python3 prep.py PLAIN_DIR PREP_DIR   (hides the iPad clock)
// 3. node render.js PREP_DIR ../screenshots ../marketing   (needs Playwright and the Inter font)
// Usage: node render.js SHOTS_DIR OUT_DIR [EXTRAS_DIR]
// Writes ios-store-iphone-N.png (1320x2868), ios-store-ipad-N.png (2064x2752)
// and ios-store-duo-N.png (iPhone Duo: open 2007x2853, then closed 1398x2034);
// with EXTRAS_DIR: header-1920.png, header-3840.png and search-result.png there.
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const [shots, out, extras] = process.argv.slice(2);
const cfg = JSON.parse(fs.readFileSync(path.join(__dirname, 'slides.json'), 'utf8'));
fs.mkdirSync(out, { recursive: true });
const icon = path.join(__dirname, '..', '..', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset', 'AppIcon.png');
const url = (f) => 'file://' + path.resolve(f);

const css = `
*{margin:0;padding:0;box-sizing:border-box}
html,body{overflow:hidden}
body{font-family:'Inter Display','Inter',sans-serif;color:#fff;-webkit-font-smoothing:antialiased}
.bg{position:absolute;inset:0;
  background:
    radial-gradient(120% 60% at 80% 0%, #2a4fc0 0%, rgba(42,79,192,0) 60%),
    linear-gradient(180deg,#16307f 0%,#0f2160 45%,#0a1640 100%)}
h1{font-weight:800;letter-spacing:-0.025em;line-height:1.02;white-space:pre-line}
p.sub{font-family:'Inter',sans-serif;font-weight:500;color:#b8c8f5;letter-spacing:-0.005em}
.dev{position:absolute;background:#04070f;
  box-shadow:0 0 0 3px rgba(160,185,255,.22) inset,0 60px 140px rgba(2,6,24,.55),0 0 0 2px #1d2c58}
.dev img.scr{position:absolute;display:block}
.island{position:absolute;background:#000;border-radius:999px}
svg.route{position:absolute;left:0;top:0;overflow:visible}
`;

// One route across all slides of a kind, so neighbours join up in the store.
function route(kind, i) {
  const [W] = cfg[kind].size;
  const n = cfg[kind].slides.length;
  const lay = layout(kind);
  const a = lay.lineY - 34, b = lay.lineY + 34;
  let d = `M ${-W * 0.5} ${b}`;
  const nodes = [];
  for (let k = 0; k <= n; k++) {
    const x = k * W, y = k % 2 ? a : b;
    const px = (k - 0.5) * W, py = k % 2 ? b : a;
    d += ` S ${px} ${py} ${x} ${y}`;
    if (k > 0 && k < n) nodes.push([x, y]);
  }
  const off = -i * W;
  const dots = nodes.map(([x, y]) =>
    `<circle cx="${x}" cy="${y}" r="${lay.node * 1.9}" fill="rgba(60,203,106,.18)"/>` +
    `<circle cx="${x}" cy="${y}" r="${lay.node}" fill="#3ccb6a" stroke="#fff" stroke-width="${lay.node * 0.45}"/>`).join('');
  return `<svg class="route" width="${W}" height="${lay.lineY + 200}"><g transform="translate(${off} 0)">
    <path d="${d}" fill="none" stroke="#8fb0ff" stroke-opacity=".55" stroke-width="${lay.stroke}"
      stroke-linecap="round" stroke-dasharray="0 ${lay.stroke * 3.2}"/>${dots}</g></svg>`;
}

function layout(kind) {
  if (kind === 'iphone') return {
    pad: 150, h1: 118, sub: 46, top: 180, lineY: 590, devTop: 676, bottom: 64,
    bezel: 26, radius: 186, island: [517, 42, 285, 110], node: 15, stroke: 10,
  };
  if (kind === 'duo') return {
    pad: 300, h1: 140, sub: 56, top: 190, lineY: 650, devTop: 760, bottom: 70,
    bezel: 30, radius: 130, island: null, node: 17, stroke: 11,
  };
  if (kind === 'duo-closed') return {
    pad: 200, h1: 104, sub: 42, top: 120, lineY: 492, devTop: 566, bottom: 60,
    bezel: 26, radius: 130, island: [1199, 88, 111, 111], node: 13, stroke: 8.5,
  };
  return {
    pad: 300, h1: 140, sub: 56, top: 190, lineY: 650, devTop: 760, bottom: 70,
    bezel: 34, radius: 60, island: null, node: 17, stroke: 11,
  };
}

function device(kind, shot, lay, W, H, left, top, height) {
  const s = (height - 2 * lay.bezel) / H;
  const sw = W * s, sh = H * s, r = lay.radius * s;
  const w = sw + 2 * lay.bezel;
  const isl = lay.island ? `<div class="island" style="left:${lay.bezel + lay.island[0] * s}px;top:${lay.bezel + lay.island[1] * s}px;width:${lay.island[2] * s}px;height:${lay.island[3] * s}px"></div>` : '';
  return {
    w, html: `<div class="dev" style="left:${left ?? 0}px;top:${top}px;width:${w}px;height:${height}px;border-radius:${r + lay.bezel}px">
    <img class="scr" src="${url(path.join(shots, shot))}" style="left:${lay.bezel}px;top:${lay.bezel}px;width:${sw}px;height:${sh}px;border-radius:${r}px">${isl}</div>`
  };
}

function slide(kind, i) {
  const [W, H] = cfg[kind].size;
  const sl = cfg[kind].slides[i];
  const lay = layout(kind);
  const height = H - lay.devTop - lay.bottom;
  const probe = device(kind, sl.shot, lay, W, H, 0, 0, height);
  const left = (W - probe.w) / 2;
  const dev = device(kind, sl.shot, lay, W, H, left, lay.devTop, height);
  return `<!doctype html><html><head><style>${css}</style></head><body style="width:${W}px;height:${H}px">
  <div class="bg"></div>${route(kind, i)}
  <div style="position:absolute;left:${left}px;right:60px;top:${lay.top}px">
    <h1 style="font-size:${lay.h1}px">${sl.title}</h1>
    <p class="sub" style="font-size:${lay.sub}px;margin-top:${lay.sub * 0.62}px">${sl.sub}</p>
  </div>${dev.html}</body></html>`;
}

function header() {
  const W = 1920, H = 1080;
  const lay = { ...layout('iphone'), bezel: 14 };
  const ph = 860;
  const a = device('iphone', 'store-iphone-3.png', lay, 1320, 2868, 1340, 150, ph);
  const b = device('iphone', 'store-iphone-1.png', lay, 1320, 2868, 1030, 110, ph);
  return `<!doctype html><html><head><style>${css}
  .tag{font-family:'Inter',sans-serif;font-weight:500;color:#b8c8f5;font-size:40px;line-height:1.35;margin-top:30px;max-width:900px}
  </style></head><body style="width:${W}px;height:${H}px">
  <div class="bg" style="background:radial-gradient(70% 90% at 75% 10%,#2a4fc0 0%,rgba(42,79,192,0) 65%),linear-gradient(160deg,#16307f 0%,#0f2160 50%,#0a1640 100%)"></div>
  <svg class="route" width="${W}" height="${H}"><path d="M -40 1010 C 380 1060, 640 900, 960 880 S 1500 560, 1980 600" fill="none" stroke="#8fb0ff" stroke-opacity=".5" stroke-width="9" stroke-linecap="round" stroke-dasharray="0 30"/>
   <circle cx="960" cy="880" r="26" fill="rgba(60,203,106,.18)"/><circle cx="960" cy="880" r="13" fill="#3ccb6a" stroke="#fff" stroke-width="6"/></svg>
  <div style="position:absolute;left:150px;top:250px">
    <img src="${url(icon)}" style="width:132px;height:132px;border-radius:30px;box-shadow:0 0 0 2px rgba(160,185,255,.25),0 24px 60px rgba(2,6,24,.5)">
    <h1 style="font-size:118px;margin-top:46px">VPNHUB</h1>
    <p class="tag">Your own server. Your own VPN.<br>A client for the VPN-HUB server<br>you run yourself.</p>
  </div>${b.html}${a.html}</body></html>`;
}

function search(srcDir) {
  // How a search result shows the first three shots (1320 wide, like a phone at 3x).
  const shot = (n) => url(path.join(srcDir, `ios-store-iphone-${n}.png`));
  const sw = 380, sh = sw * 2868 / 1320;
  return `<!doctype html><html><head><style>${css}
  body{background:#fff;color:#000;font-family:'Inter',sans-serif}
  .field{position:absolute;left:60px;right:60px;top:70px;height:120px;border-radius:60px;background:#eeeef0;display:flex;align-items:center;padding-left:48px;font-size:50px;gap:28px}
  .field svg{width:46px;height:46px}
  .row{position:absolute;left:60px;right:60px;top:270px;display:flex;align-items:center;gap:36px}
  .row img{width:190px;height:190px;border-radius:44px;box-shadow:0 0 0 1px rgba(0,0,0,.08)}
  .name{font-size:50px;font-weight:600;letter-spacing:-.01em}
  .subt{font-size:42px;color:#86868b;margin-top:6px}
  .cat{font-size:34px;color:#86868b;margin-top:10px}
  .get{margin-left:auto;background:#eeeef3;color:#0a5cd7;font-weight:700;font-size:46px;padding:20px 58px;border-radius:60px}
  .shots{position:absolute;left:60px;top:530px;display:flex;gap:30px}
  .shots img{width:${sw}px;height:${sh}px;border-radius:40px;box-shadow:0 0 0 2px rgba(0,0,0,.08)}
  </style></head><body style="width:1320px;height:${530 + sh + 80}px">
  <div class="field"><svg viewBox="0 0 24 24" fill="none" stroke="#8e8e93" stroke-width="2.6" stroke-linecap="round"><circle cx="10.5" cy="10.5" r="7"/><path d="M16 16l5.5 5.5"/></svg>vpn hub</div>
  <div class="row"><img src="${url(icon)}"><div><div class="name">VPNHUB</div><div class="subt">Connect to your own server</div><div class="cat">Utilities</div></div><div class="get">Get</div></div>
  <div class="shots"><img src="${shot(1)}"><img src="${shot(2)}"><img src="${shot(3)}"></div>
  </body></html>`;
}

(async () => {
  const browser = await chromium.launch();
  const shotPage = async (html, W, H, file, scale = 1, dir = out) => {
    const page = await browser.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: scale });
    const tmp = path.join(out, '.page.html');
    fs.writeFileSync(tmp, html);
    await page.goto(url(tmp), { waitUntil: 'load' });
    await page.evaluate(() => document.fonts.ready);
    await page.screenshot({ path: path.join(dir, file) });
    await page.close();
    console.log('wrote', file);
  };
  for (const kind of Object.keys(cfg)) {
    const [W, H] = cfg[kind].size;
    for (let i = 0; i < cfg[kind].slides.length; i++) {
      if (!fs.existsSync(path.join(shots, cfg[kind].slides[i].shot))) continue;
      await shotPage(slide(kind, i), W, H, `ios-store-${cfg[kind].file || kind}-${(cfg[kind].first || 1) + i}.png`);
    }
  }
  if (extras) {
    fs.mkdirSync(extras, { recursive: true });
    await shotPage(header(), 1920, 1080, 'header-1920.png', 1, extras);
    await shotPage(header(), 1920, 1080, 'header-3840.png', 2, extras);
    await shotPage(search(out), 1320, Math.round(530 + 380 * 2868 / 1320 + 80), 'search-result.png', 1, extras);
  }
  fs.rmSync(path.join(out, '.page.html'), { force: true });
  await browser.close();
})();
