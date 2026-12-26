/* The opening animation of the web pages, the same as in the apps
   (clients/flutter/lib/ui/brand.dart, Brand.swift). Made by design/brand/brand.py
   from design/brand/opening.js: change it there. Once per browser tab. */
(function () {
  var KEY = "vpnhub-opened", root = document.documentElement;
  try { if (sessionStorage.getItem(KEY)) return; sessionStorage.setItem(KEY, "1"); } catch (e) { return; }
  var c = document.createElement("canvas"), x = c.getContext && c.getContext("2d");
  if (!x || !window.Path2D || !window.requestAnimationFrame) return;
  var SIZE = [519.7, 100], DASH = [61.2, 44.6, 10.8], DASH_END = [234.2, 327.7], MARK = "0 0 0.5 10.8 27.5 10.8 28 0;47.5 10.8 74.5 10.8 80 0 52 0/27.3 14.9 0.7 14.9 1.3 25.7 26.7 25.7;41.4 25.7 66.9 25.7 72.4 14.9 45.9 14.9/26.5 29.7 1.5 29.7 2 40.6 26 40.6;35.3 40.6 59.3 40.6 64.8 29.7 39.8 29.7/25.8 44.6 2.2 44.6 2.7 55.4 25.2 55.4;29.2 55.4 51.7 55.4 57.2 44.6 33.6 44.6/24.7 66.2 25 59.4 2.9 59.4 3.5 70.3 44.1 70.3 49.6 59.4 27.5 59.4/42 74.3 3.7 74.3 4.2 85.1 36.5 85.1/34.5 89.2 4.4 89.2 4.9 100 28.9 100", REST = "136.9 4.6 132.9 2.1 128.1 0.5 123 0 105 0 80 0 77.5 10.8 142 10.8 140.3 7.9;212 0 209.5 10.8 234.5 10.8 237 0;184 0 159 0 156.5 10.8 190.8 10.8 188 0;338 0 335.5 10.8 360.5 10.8 363 0;289 0 286.5 10.8 311.5 10.8 314 0;421 0 418.5 10.8 443.5 10.8 446 0;372 0 369.5 10.8 394.5 10.8 397 0;512.4 4.4 508.5 2 504 0.5 499 0 480 0 455 0 452.5 10.8 517.5 10.8 515.6 7.6/144.1 16.7 143.5 14.9 118.2 14.9 118.8 15.5 119.6 16.9 120.1 18.4 120.2 20.1 120 21.9 119.1 25.7 143.9 25.7 144.5 21.7;99.1 25.7 101.6 14.9 76.6 14.9 74.1 25.7;208.6 14.9 206.1 25.7 231.1 25.7 233.6 14.9;155.6 14.9 153.1 25.7 194.7 25.7 191.9 14.9;334.6 14.9 332.1 25.7 357.1 25.7 359.6 14.9;285.6 14.9 283.1 25.7 308.1 25.7 310.6 14.9;417.6 14.9 415.1 25.7 440.1 25.7 442.6 14.9;368.6 14.9 366.1 25.7 391.1 25.7 393.6 14.9;519.3 16.1 519 14.9 493.2 14.9 493.8 15.5 494.6 16.9 495.1 18.4 495.2 20.1 495 21.9 494.1 25.7 519 25.7 519.7 20.9;474.1 25.7 476.6 14.9 451.6 14.9 449.1 25.7/143 30.4 143.1 29.7 118.1 29.7 117.2 33.6 116.7 35.3 115.8 37 114.6 38.6 113.1 39.9 112.2 40.6 138.6 40.6 141.2 35.7;95.6 40.6 98.1 29.7 73.1 29.7 70.6 40.6;205.1 29.7 202.6 40.6 227.6 40.6 230.1 29.7;152.1 29.7 149.6 40.6 198.5 40.6 195.7 29.7;331.1 29.7 328.6 40.6 353.6 40.6 356.1 29.7;282.1 29.7 279.6 40.6 304.6 40.6 307.1 29.7;414.1 29.7 411.6 40.6 436.6 40.6 439.1 29.7;365.1 29.7 362.6 40.6 387.6 40.6 390.1 29.7;470.6 40.6 473.1 29.7 448.1 29.7 445.6 40.6;518.1 29.7 493.1 29.7 492.2 33.6 491.7 35.3 490.8 37 489.6 38.6 488.1 39.9 487.2 40.6 515.3 40.6 516.4 37.4/135 45.4 135.6 44.6 69.7 44.6 67.2 55.4 120.4 55.4 120.5 55.4 125.8 52.9 130.7 49.5;224.2 55.4 226.7 44.6 201.7 44.6 200.7 49 199.6 44.6 148.7 44.6 146.2 55.4 171.2 55.4 172.2 51 173.4 55.4;327.7 44.6 325.2 55.4 350.2 55.4 352.7 44.6;410.7 44.6 408.2 55.4 433.2 55.4 435.7 44.6;361.7 44.6 359.2 55.4 384.2 55.4 386.7 44.6;514.8 55.4 514.8 54.9 513.7 51.5 512 48.4 511.1 47.6 513.1 45.1 513.3 44.6 444.7 44.6 442.2 55.4/88.8 70.3 91.3 59.4 66.3 59.4 63.8 70.3;220.8 70.3 223.3 59.4 174.4 59.4 177.2 70.3;167.8 70.3 170.3 59.4 145.3 59.4 142.8 70.3;275.3 59.4 272.8 70.3 297.8 70.3 300.3 59.4;346.8 70.3 349.3 59.4 324.3 59.4 321.8 70.3;432.3 59.4 407.3 59.4 404.8 70.3 429.7 70.3 429.8 70;358.3 59.4 355.8 70 355.8 70.3 380.8 70.3 383.3 59.4;463.8 70.3 466.3 59.4 441.3 59.4 438.8 70.3;515 59.4 486.9 59.4 487.5 60.1 488.3 61.4 488.8 63 488.9 64.7 488.7 66.4 487.8 70.3 512.8 70.3 514.6 62.6/85.3 85.1 87.8 74.3 62.8 74.3 60.3 85.1;217.3 85.1 219.8 74.3 178.3 74.3 181.1 85.1;164.3 85.1 166.8 74.3 141.8 74.3 139.3 85.1;271.8 74.3 269.3 85.1 294.3 85.1 296.8 74.3;343.3 85.1 345.8 74.3 320.8 74.3 318.3 85.1;427.9 75.9 428.4 74.3 403.8 74.3 403 78.1 402.4 79.9 401.5 81.6 400.3 83.1 398.9 84.5 397.9 85.1 422.1 85.1 424.9 81.5;379.3 83.1 378.8 81.6 378.7 79.9 379 78.1 379.8 74.3 355.3 74.3 355.1 75.9 355.5 81.5 356.6 85.1 380.7 85.1 380.1 84.5;460.3 85.1 462.8 74.3 437.8 74.3 435.3 85.1;510.6 77.5 511.6 74.3 486.8 74.3 486 78.1 485.4 79.9 484.5 81.6 483.3 83.1 481.9 84.5 480.9 85.1 505.9 85.1 507.8 82.7/81.9 100 84.4 89.2 59.4 89.2 56.9 100;188.9 100 213.9 100 216.4 89.2 182.1 89.2 184.9 100;160.9 100 163.4 89.2 138.4 89.2 135.9 100;293.4 89.2 268.4 89.2 265.9 100 290.9 100;339.9 100 342.4 89.2 317.4 89.2 314.9 100;363.4 94.9 368 97.7 373.2 99.4 378.9 100 392.9 100 398.9 99.4 404.9 97.7 410.7 94.9 416.2 91.2 418.3 89.2 358.5 89.2 359.7 91.2;456.9 100 477.9 100 483.5 99.5 489.1 97.9 494.6 95.3 499.6 91.8 502.4 89.2 434.4 89.2 431.9 100";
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
