/* Weesky view helpers for dogearth: (1) drag-to-rotate / pinch-to-zoom camera, (2) a row of motion buttons.
 * Plain JS, needs only three.js (already in the app). Both parts are optional and independent.
 *
 * (1) Camera
 *   var view = WeeskyView.orbit({
 *     element: renderer.domElement,          // what the finger touches
 *     camera:  camera,                       // THREE.PerspectiveCamera (or Orthographic)
 *     target:  function () { return dog.g.position.clone().setY(dog.g.position.y + 0.65); },   // point to look at (Vector3 or function)
 *     minZoom: 0.7, maxZoom: 6               // optional
 *   });
 *   // call once per frame, after the app has placed its camera / before rendering:
 *   view.update();
 *   view.reset();        // back to the app's own camera
 *   view.enabled = false // hand the camera back to the app (e.g. on the map screen)
 *   view.dispose();
 *   Gestures: one finger / mouse drag = rotate, pinch or wheel = zoom, two-finger drag = move, double tap = reset.
 *   It never moves the dog; it only moves the camera relative to where the app last put it.
 *
 * (2) Motion buttons
 *   WeeskyView.motionBar(containerElement, function () { return myDog; }, { onPick: function (id) {} });
 *   myDog is the object buildDog() returned (it gets .weesky once the model has loaded).
 */
(function () {
  var V3 = THREE.Vector3;
  function orbit(o) {
    var el = o.element, cam = o.camera, P = new Map(), pinch = null, last = 0;
    var st = { yaw: 0, pitch: 0, zoom: 1, pan: new V3() }, api = { enabled: true, state: st };
    var minZ = o.minZoom || 0.7, maxZ = o.maxZoom || 6;
    el.style.touchAction = 'none'; el.style.webkitUserSelect = 'none'; el.style.userSelect = 'none';
    function tgt() { var t = typeof o.target === 'function' ? o.target() : o.target; return t ? t.clone() : new V3(); }
    function changed() { return st.yaw || st.pitch || st.zoom !== 1 || st.pan.lengthSq() > 0; }
    api.reset = function () { st.yaw = 0; st.pitch = 0; st.zoom = 1; st.pan.set(0, 0, 0); if (o.onChange) o.onChange(st); };
    // Applies the user's rotation/zoom on top of the camera pose the app set this frame.
    api.update = function () {
      if (!api.enabled || !changed()) return;
      var t = tgt(), off = cam.position.clone().sub(t), d = off.length(); if (d < 1e-6) return;
      var el0 = Math.asin(Math.max(-1, Math.min(1, off.y / d))), az0 = Math.atan2(off.x, off.z);
      var e = Math.max(-0.2, Math.min(1.4, el0 + st.pitch)), az = az0 + st.yaw, dd = d / st.zoom;
      t.add(st.pan);
      cam.position.set(t.x + Math.sin(az) * Math.cos(e) * dd, t.y + Math.sin(e) * dd, t.z + Math.cos(az) * Math.cos(e) * dd);
      cam.lookAt(t); cam.updateMatrixWorld();
    };
    function down(e) {
      if (!api.enabled) return;
      if (e.isPrimary) P.clear();                         // a pointer the browser never released must not turn the next drag into a pinch
      var now = performance.now(); if (P.size === 0 && now - last < 300) api.reset(); last = now;
      P.set(e.pointerId, { x: e.clientX, y: e.clientY }); pinch = null;
      try { el.setPointerCapture(e.pointerId); } catch (_) {}
    }
    function move(e) {
      var p = P.get(e.pointerId); if (!p || !api.enabled) return;
      var nx = e.clientX, ny = e.clientY;
      if (P.size === 1) { st.yaw -= (nx - p.x) * 0.012; st.pitch += (ny - p.y) * 0.008; st.pitch = Math.max(-1.2, Math.min(1.2, st.pitch)); }
      else if (P.size === 2) {
        var ps = []; P.forEach(function (v, k) { ps.push(k === e.pointerId ? { x: nx, y: ny } : v); });
        var dist = Math.hypot(ps[0].x - ps[1].x, ps[0].y - ps[1].y), mx = (ps[0].x + ps[1].x) / 2, my = (ps[0].y + ps[1].y) / 2;
        if (pinch) {
          st.zoom = Math.max(minZ, Math.min(maxZ, st.zoom * dist / pinch.d));
          var k = cam.position.distanceTo(tgt()) / (el.clientHeight || 400) * 1.2;
          var right = new V3().setFromMatrixColumn(cam.matrixWorld, 0), up = new V3().setFromMatrixColumn(cam.matrixWorld, 1);
          st.pan.addScaledVector(right, -(mx - pinch.mx) * k).addScaledVector(up, (my - pinch.my) * k);
        }
        pinch = { d: dist, mx: mx, my: my };
      }
      p.x = nx; p.y = ny; if (o.onChange) o.onChange(st);
    }
    function up(e) { P.delete(e.pointerId); pinch = null; }
    function wheel(e) { if (!api.enabled) return; e.preventDefault(); st.zoom = Math.max(minZ, Math.min(maxZ, st.zoom * Math.exp(-e.deltaY * 0.0015))); if (o.onChange) o.onChange(st); }
    el.addEventListener('pointerdown', down); el.addEventListener('pointermove', move);
    el.addEventListener('pointerup', up); el.addEventListener('pointercancel', up); el.addEventListener('lostpointercapture', up);
    el.addEventListener('wheel', wheel, { passive: false });
    api.dispose = function () {
      el.removeEventListener('pointerdown', down); el.removeEventListener('pointermove', move); el.removeEventListener('pointerup', up);
      el.removeEventListener('pointercancel', up); el.removeEventListener('lostpointercapture', up); el.removeEventListener('wheel', wheel);
    };
    return api;
  }

  var MOVES = [['', '자동'], ['idle', '대기'], ['walk', '걷기'], ['trot', '트롯'], ['gallop', '달리기'], ['sit', '앉기'], ['lie', '엎드리기'],
               ['sniff', '냄새 맡기'], ['wag', '꼬리 흔들기'], ['alert', '경계'], ['pee', '소변'], ['poop', '배변']];
  function motionBar(parent, getDog, o) {
    o = o || {}; var cur = '', box = document.createElement('div'), btns = {};
    box.style.cssText = 'display:flex;gap:8px;overflow-x:auto;padding:8px 2px;-webkit-overflow-scrolling:touch;' + (o.style || '');
    (o.moves || MOVES).forEach(function (m) {
      var b = document.createElement('button'); b.type = 'button'; b.textContent = m[1]; b.dataset.move = m[0];
      b.style.cssText = 'flex:0 0 auto;min-height:40px;padding:0 14px;border-radius:20px;border:1px solid rgba(128,128,128,.4);background:transparent;color:inherit;font:inherit;white-space:nowrap';
      b.addEventListener('click', function () { pick(m[0]); }); box.appendChild(b); btns[m[0]] = b;
    });
    function paint() { for (var k in btns) { var on = k === cur; btns[k].setAttribute('aria-pressed', String(on)); btns[k].style.background = on ? (o.activeColor || '#2d55e8') : 'transparent'; btns[k].style.color = on ? '#fff' : 'inherit'; } }
    function pick(id) {
      var d = getDog && getDog(), w = d && (d.weesky || (d.play && d)); cur = id; paint();
      if (w) w.play(id);                                   // '' = back to automatic (follows the app's moving / stopped state)
      if (o.onPick) o.onPick(id, d);
      if (id === 'pee' || id === 'poop') setTimeout(function () { if (cur === id) { cur = ''; paint(); } }, 7500);   // these play once, then the dog is automatic again
    }
    paint(); parent.appendChild(box);
    return { element: box, pick: pick, get current() { return cur; } };
  }
  window.WeeskyView = { orbit: orbit, motionBar: motionBar, MOVES: MOVES };
})();
