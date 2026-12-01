/* Weesky -> DogEarth bridge
 *
 * Load AFTER three.js, GLTFLoader.js, dogkit.js and weesky-glb.js:
 *   <script src="weesky/weesky-glb.js"></script>
 *   <script src="weesky/weesky-dogearth.js"></script>
 *
 * What it does
 *   - Wraps dogkit's buildDog(p) / animDog(d, dt, moving, time). Nothing else in the app has to change.
 *   - For "my dog" (see WEESKY.match) buildDog still returns the normal dogkit object right away
 *     (so d.g, d.heading, setHeading... all keep working), then loads the real Weesky model in the
 *     background and swaps it in: the procedural body is hidden, the shadow stays.
 *   - animDog then drives Weesky's own motions: walk/trot/gallop while moving, idle -> sit after 2.4 s
 *     -> lie down after 14 s, with the real transitions (same timing rules as dogkit).
 *   - p.look / p.coat from the 꾸미기 screen are applied: collar / harness / bandana / scarf colours
 *     (fitted 3D models with fur pressed under them), hats, ears, tail, eye and nose colour, coat tint.
 *
 * Settings (optional, set before this file loads):
 *   window.WEESKY = {
 *     base:   'weesky/',                       // folder holding the files below
 *     match:  function (p) { return true; },   // which dogs become Weesky (default: every husky)
 *     height: 1.3,                             // standing height in scene units (dogkit husky ≈ 1.3)
 *     speed:  function (d) { return 1.2; }     // m/s for choosing walk / trot / gallop (default 1.2 = walk)
 *   };
 */
(function () {
  var W = window.WEESKY = Object.assign({
    base: 'weesky/',
    match: function (p) { return p && (p.weesky === true || p.breed === 'husky'); },
    height: 1.3,
    speed: function (d) { return d.speed || 1.2; }
  }, window.WEESKY || {});
  if (typeof window.buildDog !== 'function' || typeof window.loadWeesky !== 'function') {
    console.warn('[weesky] load order: three.js, GLTFLoader, dogkit.js, weesky-glb.js, then weesky-dogearth.js'); return;
  }
  var _build = window.buildDog, _anim = window.animDog;
  var norm = typeof window.lookOf === 'function' ? window.lookOf : function (p) { return p.look || {}; };

  window.buildDog = function (p) {
    var d = _build(p);
    if (!W.match(p)) return d;
    var L = Object.assign({}, norm(p)), coat = p.coat || '';
    d.weeskyLoading = true;
    var V = W.ver ? '?v=' + W.ver : '';   // DogEarth: 캐시 갱신용
    window.loadWeesky(W.base + 'weesky.glb' + V, function (w) {
      if (d.disposed) return;
      // hide the procedural dog, keep everything else (shadow, labels...) that the app put in d.g
      d.g.children.forEach(function (c) { if (c.children && c.children.length && !c.userData.keep) c.visible = false; });
      d.g.add(w.g);
      // DogEarth: dogkit 바닥 그림자는 y=0.3에 떠 있어 Weesky 몸통을 가로지름 → 발 높이(0)로 내리고 크기를 Weesky에 맞춤
      d.g.children.forEach(function (c) {
        if (c.isMesh && c.geometry && c.geometry.type === 'CircleGeometry') {
          c.position.set(-0.2, 0.004, 0); c.scale.set(1.05, 0.36, 1); c.renderOrder = -1;
          c.material = c.material.clone(); c.material.polygonOffset = true; c.material.polygonOffsetFactor = -1;
        }
      });
      w.setLook(L, coat);
      d.weesky = w; d.weeskyLoading = false;
      if (W.onReady) W.onReady(d, p);
    }, { mask: W.base + 'weesky_mask.png' + V, height: W.height, acc: { glb: W.base + 'weesky_acc.glb' + V, press: W.base + 'weesky_press.json' + V } });
    // the app can restyle without rebuilding: d.setLook(look, coat)
    d.setLook = function (look, c) { L = Object.assign({}, look || {}); coat = c || ''; if (d.weesky) d.weesky.setLook(L, coat); };
    return d;
  };

  window.animDog = function (d, dt, moving, time) {
    var r = _anim(d, dt, moving, time);          // keeps dogkit's own state (d.ph, d.idle, d.sit...) as before
    if (d.weesky) d.weesky.update(dt, moving, W.speed(d));
    return r;
  };
})();
