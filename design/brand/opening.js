/* The opening animation of the web pages, the same as in the apps
   (clients/flutter/lib/ui/brand.dart, Brand.swift). Made by design/brand/brand.py
   from design/brand/opening.js: change it there. Once per browser tab. */
(function () {
  var KEY = "vpnhub-opened", root = document.documentElement;
  try { if (sessionStorage.getItem(KEY)) return; sessionStorage.setItem(KEY, "1"); } catch (e) { return; }
  var c = document.createElement("canvas"), x = c.getContext && c.getContext("2d");
  if (!x || !window.Path2D || !window.requestAnimationFrame) return;
  var SIZE = [/*size*/], DASH = [/*dash*/], DASH_END = [/*dash_end*/], MARK = "/*mark*/", REST = "/*rest*/";
  var LENGTH = 1.8, BREAKS = 1.2, N = 11;
  var dark = matchMedia("(prefers-color-scheme: dark)").matches, still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  var ground = dark ? "#000000" : "#F1F3F8", ink = dark ? "#FFFFFF" : "#0F2466", blue = dark ? "#5E8DFF" : "#2F62F0";
  var rows = function (s) {
    return s.split("/").map(function (r) {
      var p = new Path2D();
      r.split(";").forEach(function (q) {
        q.split(" ").forEach(function (v, i, a) { if (i % 2) p[i == 1 ? "moveTo" : "lineTo"](+a[i - 1], +v); });
        p.closePath();
      });
      return p;
    });
  };
  var mark = rows(MARK), rest = rows(REST), W, H;
  var inC = function (v) { return v * v * v; }, outC = function (v) { return 1 - inC(1 - v); };
  var both = function (v) { return v < 0.5 ? 4 * inC(v) : 1 - 4 * inC(1 - v); };
  var at = function (t, a, b, f) { return f(Math.min(Math.max((t - a) / (b - a), 0), 1)); };
  var shape = function (p) { x.beginPath(); p.forEach(function (q, i) { x[i ? "lineTo" : "moveTo"](q[0], q[1]); }); x.closePath(); };

  function name(t) {
    var move = at(t, 0.12, 0.62, both), k0 = 88 / SIZE[1], k1 = Math.min(W * 0.72, 440) / SIZE[0], k = k0 + (k1 - k0) * move;
    var x0 = (W - 80 * k0) / 2, left = x0 + ((W - SIZE[0] * k1) / 2 - x0) * move, mid = rest.length >> 1;
    x.save();
    x.translate(left, (H - SIZE[1] * k) / 2);
    x.scale(k, k);
    x.fillStyle = ink;
    mark.forEach(function (p) { x.fill(p); });
    rest.forEach(function (p, i) {
      var late = Math.abs(i - mid) * 0.035, front = DASH[0] + (SIZE[0] - DASH[0] + 30) * at(t, 0.26 + late, 0.74 + late, outC);
      if (front <= DASH[0]) return;
      x.save();
      x.beginPath(); x.rect(-20, -10, front + 20, SIZE[1] + 20); x.clip();
      x.fill(p);
      x.restore();
    });
    var end = DASH[0] + (DASH_END[1] - DASH[0]) * at(t, 0.16, 0.52, outC) + ((W - left) / k + 40 - DASH_END[1]) * at(t, BREAKS - 0.16, BREAKS + 0.02, inC);
    var start = DASH[0] + (DASH_END[0] - DASH[0]) * at(t, 0.4, 0.8, both), lean = DASH[2] * 0.23;
    if (end > start + 4) {
      x.fillStyle = blue;
      shape([[start + lean, DASH[1]], [end, DASH[1]], [end - lean, DASH[1] + DASH[2]], [start, DASH[1] + DASH[2]]]);
      x.fill();
    }
    x.restore();
  }

  function draw(t) {
    var d = Math.min(window.devicePixelRatio || 1, 2);
    if (W != innerWidth || H != innerHeight) { W = innerWidth; H = innerHeight; c.width = W * d; c.height = H * d; }
    x.setTransform(d, 0, 0, d, 0, 0);
    x.clearRect(0, 0, W, H);
    if (t < BREAKS) {
      x.fillStyle = ground; x.fillRect(0, 0, W, H);
      return name(t);
    }
    var h = H / N, lean = h * 0.23;
    for (var i = 0; i < N; i++) {
      var late = Math.abs(i - (N >> 1)) * 0.028, go = at(t, BREAKS + late, BREAKS + late + 0.44, inC);
      if (go >= 1) continue;
      var top = Math.round(i * h), foot = Math.round((i + 1) * h);
      var slab = function (a, b, thin) { shape([[a + lean, top + thin], [b + lean, top + thin], [b, foot - thin], [a, foot - thin]]); };
      x.save();
      x.translate(go * (W + 140), 0);
      if (go > 0) { slab(-lean - 58, -lean - 12, h * 0.13); x.fillStyle = blue; x.fill(); }
      slab(-lean, W + 200, h * 0.13 * Math.min(1, go * 6)); x.clip();
      x.fillStyle = ground; x.fillRect(-lean, top, W + 200 + 2 * lean, foot - top);
      name(t);
      x.restore();
    }
  }

  function done() { if (c.parentNode) c.parentNode.removeChild(c); root.classList.remove("opening"); }
  c.setAttribute("aria-hidden", "true");
  c.style.cssText = "position:fixed;inset:0;width:100%;height:100%;z-index:2147483000;margin:0";
  /* The page's own first motion waits for this class to go. */
  root.classList.add("opening");
  root.appendChild(c);
  if (still) {
    draw(1);
    c.style.transition = "opacity .3s ease-out";
    setTimeout(function () { c.style.opacity = 0; }, 700);
    return setTimeout(done, 1000);
  }
  var t = 0, last = 0;
  draw(0);
  /* Time that waits: a page still loading must not skip a part. */
  requestAnimationFrame(function step(now) {
    if (last) t += Math.min(Math.max((now - last) / 1000, 0), 1 / 30);
    last = now;
    if (t >= LENGTH) return done();
    if (t >= BREAKS) { c.style.pointerEvents = "none"; root.classList.remove("opening"); }
    draw(t);
    requestAnimationFrame(step);
  });
})();
