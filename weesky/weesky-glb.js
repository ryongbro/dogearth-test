/* Weesky GLB adapter for dogearth  (three.js r128 + examples/js/loaders/GLTFLoader.js)
 *
 *   loadWeesky('weesky.glb', d => { scene.add(d.g); d.setLook(dog.look, dog.coat); }, { mask: 'weesky_mask.png' })
 *   every frame:  d.update(dt, moving, speed)      // speed in m/s: <1.6 walk, <3.5 trot, else gallop
 *   d.play('sit' | 'lie' | 'stand')   // go to that posture with the real transition
 *   d.play('walk' | 'trot' | 'gallop' | 'wag' | 'alert' | 'idle' | 'sniff')   // loops
 *   d.update(dt, moving, speed)   // moving: speed (m/s-ish) blends walk -> trot -> gallop smoothly on one stride phase
 *   d.play('pee' | 'poop')   // plays once (~7 s), then returns to automatic   // force a clip; d.play('') returns to automatic
 *   d.setLook(look, coat)  // same look object as dogkit: ear, tail, eye, nose, collar, harness, bandana, scarf, hat
 *
 * Clips: idle walk trot gallop sit_down sit stand_up lie_down lie lie_up sniff pee poop wag alert
 * walk/trot/gallop: retargeted from Labrador motion capture in Tencent Robotics X "lifelike-agility-and-play" (MIT licence,
 *   Copyright (C) 2024 THL A29 Limited, a Tencent company) - ship LICENSE-THIRD-PARTY.txt with the app. Everything else: own work.
 * Model space: +x forward, +y up, +z = dog's right, paws on y = 0.
 */
(function () {
  var V3 = THREE.Vector3, Q = THREE.Quaternion;
  var LAT = new V3(0, 0, -1), FWD = new V3(1, 0, 0), UP = new V3(0, 1, 0);   // +LAT: tip backward / tail up
  // anchor points in model space (metres of the source model, before the paw-to-zero shift)
  var A = {
    neckRing: { c: [0.205, 0.132, 0], d: [0.14, 0.14, 0], r: 0.128 },
    lowNeck:  { c: [0.155, 0.07, 0], d: [0.13, 0.17, 0], r: 0.128 },
    chest:    { c: [0.07, 0.012, 0], d: [1, 0, 0], r: 0.131 },
    girth:    { c: [-0.005, 0.02, 0], d: [1, 0.08, 0], r: 0.136 },
    crown:    [0.27, 0.316, 0]   // top of the skull between the ears (new mesh: skull top y≈0.327 at x 0.26–0.28)
  };
  var EARS = {
    up:   {},
    flop: { ear1: [[FWD, 100, 'side'], [LAT, -15]], ear2: [[FWD, 45, 'side']] },
    half: { ear2: [[LAT, -115]] },
    bat:  { ear1: [[FWD, 16, 'side']], scale: 1.38 }
  };
  var TAILS = {
    level:  {},
    curl:   { tail1: 55, tail2: 62, tail3: 66, tail4: 58 },
    sickle: { tail1: 44, tail2: 24, tail3: 14 },
    up:     { tail1: 52, tail2: 6 },
    plume:  { tail1: -18, tail2: -10, scale: 1.28 },
    down:   { tail1: -62, tail2: -12 },
    stub:   { tail1: 6, s1: 0.55, s2: 0.02 }
  };
  var matCache = {};
  function mat(c, r) { var k = c + '|' + r; if (!matCache[k]) { var col = new THREE.Color(c); if (col.convertSRGBToLinear) col.convertSRGBToLinear(); matCache[k] = new THREE.MeshStandardMaterial({ color: col, roughness: r == null ? 0.6 : r, metalness: 0, envMapIntensity: 0.6 }); } return matCache[k]; }
  function v(a) { return new V3(a[0], a[1], a[2]); }
  function ringObj(spec, tube, color, rough, squash) {
    var g = new THREE.Group(), d = v(spec.d).normalize();
    var t = new THREE.Mesh(new THREE.TorusGeometry(spec.r, tube, 10, 40), mat(color, rough));
    t.scale.set(1, squash || 1, 1);
    g.add(t); g.position.copy(v(spec.c)); g.quaternion.setFromUnitVectors(new V3(0, 0, 1), d);
    return g;
  }
  // a point on a ring: angle 0 = front-bottom (toward the chest)
  function ringPoint(spec, ang, out) {
    var d = v(spec.d).normalize(), z = new V3(0, 0, 1), down = new V3(d.y, -d.x, 0).normalize();
    var p = down.clone().multiplyScalar(Math.cos(ang)).add(z.multiplyScalar(Math.sin(ang)));
    return v(spec.c).add(p.multiplyScalar(spec.r * (out || 1)));
  }

  window.loadWeesky = function (url, onReady, opts) {
    opts = opts || {};
    new THREE.GLTFLoader().load(url, function (gltf) {
      var g = new THREE.Group(), model = gltf.scene, skinned = null;
      g.add(model);
      model.traverse(function (o) {
        if (o.isSkinnedMesh || o.isMesh) {
          o.frustumCulled = false; if (o.isSkinnedMesh) skinned = o;
          var m = o.material; m.metalness = 0; m.roughness = 0.85; if (m.normalScale) m.normalScale.set(0.85, 0.85);
        }
      });
      model.updateMatrixWorld(true);
      var bb = new THREE.Box3().setFromObject(model);
      var shiftY = -bb.min.y; model.position.y += shiftY;
      if (opts.height) { var s = opts.height / (bb.max.y - bb.min.y); model.scale.setScalar(s); model.position.y *= s; }
      model.updateMatrixWorld(true);

      var bones = {}, bindInv = {};
      model.traverse(function (o) { if (o.isBone) bones[o.name.replace(/[._]/g, '')] = o; });
      Object.keys(bones).forEach(function (n) { var q = new Q(); bones[n].getWorldQuaternion(q); bindInv[n] = q.invert(); });
      var restQ = {}; Object.keys(bones).forEach(function (n) { restQ[n] = bones[n].quaternion.clone(); });
      var modelQ = new Q(); model.getWorldQuaternion(modelQ);

      var mixer = new THREE.AnimationMixer(model), acts = {};
      gltf.animations.forEach(function (c) { acts[c.name] = mixer.clipAction(c); });
      ['sit_down', 'stand_up', 'lie_down', 'lie_up', 'pee', 'poop'].forEach(function (n) { if (acts[n]) { acts[n].setLoop(THREE.LoopOnce); acts[n].clampWhenFinished = true; } });

      // ---------- texture recolouring (eyes / nose / coat) ----------
      var baseMap = skinned && skinned.material.map, baseImg = baseMap && baseMap.image, maskData = null, srcData = null, cv = null;
      if (opts.mask && baseImg) {
        var mi = new Image(); mi.crossOrigin = 'anonymous';
        mi.onload = function () {
          var w = baseImg.width, h = baseImg.height, c = document.createElement('canvas'); c.width = w; c.height = h;
          var x = c.getContext('2d'); x.drawImage(mi, 0, 0, w, h); maskData = x.getImageData(0, 0, w, h).data;
          x.drawImage(baseImg, 0, 0, w, h); srcData = x.getImageData(0, 0, w, h); cv = c;
          if (d.look) recolor();
        };
        mi.src = opts.mask;
      }
      function hex(h) { var c = new THREE.Color(h); return [c.r * 255, c.g * 255, c.b * 255]; }
      function recolor() {
        if (!cv || !srcData) return;
        var L = d.look || {}, coat = d.coat || '', eye = L.eye || '', nose = L.nose || '', eyeA = L.eyeR || eye, eyeB = L.eyeL || eye;   // odd eyes (dogearth): mask R = right eye (+z), G = left eye, B = nose
        if (!coat && !eyeA && !eyeB && !nose) { skinned.material.map = baseMap; skinned.material.needsUpdate = true; return; }
        var x = cv.getContext('2d'), out = x.createImageData(srcData.width, srcData.height), s = srcData.data, o = out.data, m = maskData;
        var ea = eyeA && hex(eyeA), eb = eyeB && hex(eyeB), nc = nose && hex(nose), cc = coat && hex(coat);
        for (var i = 0; i < s.length; i += 4) {
          var r = s[i], gg = s[i + 1], b = s[i + 2], lum = (0.299 * r + 0.587 * gg + 0.114 * b) / 255;
          var mr = m[i] / 255, mg = m[i + 1] / 255, me = Math.max(mr, mg), mn = m[i + 2] / 255;
          if (cc && me < 0.05 && mn < 0.05) {
            var w = Math.min(1, Math.max(0, (0.62 - lum) / 0.3)), k = 0.35 + lum * 1.6;
            r = r + (cc[0] * k - r) * w; gg = gg + (cc[1] * k - gg) * w; b = b + (cc[2] * k - b) * w;
          }
          var ec = mr >= mg ? ea : eb; if (ec && me > 0) {   // DogEarth: 원래 눈의 명암(동공·반사광)은 살리고 색만 바꿈
            var le = Math.max(18, 0.299 * ec[0] + 0.587 * ec[1] + 0.114 * ec[2]), k2 = Math.min(3.2, lum * 255 * 1.3 / le);
            r += (Math.min(255, ec[0] * k2) - r) * me; gg += (Math.min(255, ec[1] * k2) - gg) * me; b += (Math.min(255, ec[2] * k2) - b) * me; }
          if (nc && mn > 0) { var k3 = 0.5 + lum * 2.2; r += (nc[0] * k3 - r) * mn; gg += (nc[1] * k3 - gg) * mn; b += (nc[2] * k3 - b) * mn; }
          o[i] = r; o[i + 1] = gg; o[i + 2] = b; o[i + 3] = 255;
        }
        x.putImageData(out, 0, 0);
        var t = new THREE.CanvasTexture(cv); t.flipY = false; t.encoding = baseMap.encoding; t.wrapS = baseMap.wrapS; t.wrapT = baseMap.wrapT;
        if (skinned.material.map && skinned.material.map !== baseMap) skinned.material.map.dispose();
        skinned.material.map = t; skinned.material.needsUpdate = true;
      }

      // ---------- per-bone offsets (ear / tail shape) applied after the animation ----------
      var offsets = {}, scales = {};
      function addOff(bone, axis, deg) {
        if (!bones[bone]) return;
        var la = axis.clone().applyQuaternion(modelQ).applyQuaternion(bindInv[bone]).normalize();
        var q = new Q().setFromAxisAngle(la, deg * Math.PI / 180);
        offsets[bone] = offsets[bone] ? offsets[bone].multiply(q) : q;
      }
      function buildOffsets(L) {
        offsets = {}; scales = {};
        var ear = EARS[L.ear] || EARS.up;
        ['L', 'R'].forEach(function (s) {
          var side = s === 'R' ? 1 : -1;
          ['ear1', 'ear2'].forEach(function (b) {
            (ear[b] || []).forEach(function (e) { addOff(b + s, e[0], e[1] * (e[2] === 'side' ? side : 1)); });
          });
          if (ear.scale) scales['ear1' + s] = ear.scale;
        });
        var t = TAILS[L.tail] || TAILS.level;
        ['tail1', 'tail2', 'tail3', 'tail4'].forEach(function (b) { if (t[b]) addOff(b, LAT, t[b]); });
        if (t.scale) scales.tail1 = t.scale;
        if (t.s1) scales.tail1 = t.s1; if (t.s2) scales.tail2 = t.s2;
      }
      function applyOffsets() {
        for (var n in offsets) bones[n].quaternion.multiply(offsets[n]);
        for (var k in bones) { var sc = scales[k] || 1; bones[k].scale.set(sc, sc, sc); }
      }

      // ---------- fitted accessories (accessories GLB skinned to the same skeleton) + fur-press morphs ----------
      var fit = {}, pressIdx = {}, accReady = false;
      // ---------- cloth that hangs: scarf tails / bandana point follow gravity and swing, instead of being glued to the chest ----------
      // p: where the hanging part starts (model space), tip: its far end, fall: height over which it takes over from the body
      var DANGLE = { scarf: { p: [0.300, 0.050, 0.008], tip: [0.262, -0.066, 0], fall: 0.045, len: 0.13 },
                     bandana: { p: [0.303, 0.022, 0.004], tip: [0.250, -0.092, 0.018], fall: 0.075, len: 0.14, zw: 0.105 } };   // zw: only the middle of the bandana hangs; its corners stay on the shoulders
      var dangles = [], G1 = new V3(), G2 = new V3(), G3 = new V3(), GQ = new Q(), GQ2 = new Q(), GQ3 = new Q(), GM = new THREE.Matrix4(), GS = new V3(), GV = new V3(), GA = new V3(), GB = new V3(), GC = new V3(), GP = new V3();
      function makeDangle(geo, bl, il, c) {
        var par = bones.neck1 || bones.chest, pi = bl.indexOf(par); if (!par) return null;
        var pinv = pi >= 0 ? il[pi] : skinned.skeleton.boneInverses[skinned.skeleton.bones.indexOf(par)];
        var P = new V3(c.p[0], c.p[1], c.p[2]), bone = new THREE.Bone(); bone.name = 'dangle';
        GM.copy(pinv).multiply(new THREE.Matrix4().makeTranslation(P.x, P.y, P.z)); GM.decompose(bone.position, bone.quaternion, bone.scale);   // rest pose under its parent
        par.add(bone); bl.push(bone); il.push(new THREE.Matrix4().makeTranslation(-P.x, -P.y, -P.z)); var di = bl.length - 1;
        var pos = geo.attributes.position, si = geo.attributes.skinIndex, sw = geo.attributes.skinWeight;
        for (var i = 0; i < pos.count; i++) {
          var u = (P.y - pos.getY(i)) / c.fall; if (u <= 0) continue; u = Math.min(1, u); u = u * u * (3 - 2 * u);
          if (c.zw) { var zz = Math.min(1, Math.abs(pos.getZ(i) - P.z) / c.zw); u *= 1 - zz * zz; if (u <= 0.001) continue; }
          var w = [sw.getX(i), sw.getY(i), sw.getZ(i), sw.getW(i)], tot = w[0] + w[1] + w[2] + w[3] || 1, lo = 0;
          for (var k = 0; k < 4; k++) { w[k] = w[k] / tot * (1 - u); if (w[k] < w[lo]) lo = k; }
          var lost = w[lo]; w[lo] = u; var r = 1 - u - lost; if (r > 1e-6) for (var k2 = 0; k2 < 4; k2++) if (k2 !== lo) w[k2] *= (1 - u) / r;
          sw.setXYZW(i, w[0], w[1], w[2], w[3]); var ix = [si.getX(i), si.getY(i), si.getZ(i), si.getW(i)]; ix[lo] = di; si.setXYZW(i, ix[0], ix[1], ix[2], ix[3]);
        }
        sw.needsUpdate = true; si.needsUpdate = true;
        var h0 = new V3(c.tip[0] - P.x, c.tip[1] - P.y, 0).normalize(), n0 = new V3(-h0.y, h0.x, 0); if (n0.x < 0) n0.negate();   // n0: away from the chest
        var cb = bones.chest || par, ci = skinned.skeleton.bones.indexOf(cb), cq = new Q(); if (ci >= 0) skinned.skeleton.boneInverses[ci].decompose(new V3(), cq, new V3());   // chest: the surface the cloth can rest on
        return { cb: cb, cq: cq, bone: bone, par: par, q0: bone.quaternion.clone(), p0: bone.position.clone(), s0: bone.scale.clone(), h0: h0, n0: n0, len: c.len, tip: null, prev: new V3(), hw: c.zw ? c.zw + 0.02 : 0.08 };
      }
      function dangleStep(dt) {
        if (!dangles.length) return; var any = false; for (var a = 0; a < dangles.length; a++) if (dangles[a].mesh.visible) any = true;
        if (!any) return;
        g.updateWorldMatrix(true, true); dt = Math.min(0.05, Math.max(0.001, dt || 0.016));
        for (var i = 0; i < dangles.length; i++) {
          var D = dangles[i]; if (!D.mesh.visible) { D.tip = null; continue; }
          GM.compose(D.p0, D.q0, D.s0).premultiply(D.par.matrixWorld); GM.decompose(G1, GQ, GS);          // where the hanging part starts now, and how the body carries it
          var L = D.len * GS.y, dirC = G2.copy(D.h0).applyQuaternion(GQ).normalize();
          D.cb.matrixWorld.decompose(G3, GQ3, new V3()); GQ3.multiply(D.cq); var nC = G3.copy(D.n0).applyQuaternion(GQ3).normalize(), lim = D.h0.clone().applyQuaternion(GQ3).normalize();   // chest surface as it is turned now
          if (!D.tip || D.tip.distanceTo(G1) > L * 4) { D.tip = G1.clone().addScaledVector(dirC, L); D.prev.copy(D.tip); }
          var vx = (D.tip.x - D.prev.x), vy = (D.tip.y - D.prev.y), vz = (D.tip.z - D.prev.z), k = Math.pow(0.90, dt * 60);
          D.prev.copy(D.tip); D.tip.x += vx * k; D.tip.y += vy * k - 9.8 * GS.y * dt * dt; D.tip.z += vz * k;
          var dir = D.tip.clone().sub(G1); if (dir.lengthSq() < 1e-10) dir.copy(dirC); dir.normalize();
          var c = dir.dot(nC); if (c < 0) dir.addScaledVector(nC, -c).normalize();                         // cannot pass through the chest: at most it lies on it
          var cs = dir.dot(lim); if (cs < 0.17) { dir.addScaledVector(lim, 0.17 - cs + 0.02).normalize(); }   // nor fold right back over itself
          // fore legs: a leg swung forward under the cloth lifts it (the cloth rides on the leg) instead of coming up through it
          var need = 0, sc_ = GS.y, hw = D.hw * sc_, rad = 0.05 * sc_, side = GV.crossVectors(lim, nC);
          for (var s_ = 0; s_ < 2; s_++) {
            var b0 = bones[s_ ? 'humerusR' : 'humerusL'], b1 = bones[s_ ? 'forearmR' : 'forearmL'], b2 = bones[s_ ? 'carpusR' : 'carpusL']; if (!b0 || !b1 || !b2) continue;
            GA.setFromMatrixPosition(b0.matrixWorld); GB.setFromMatrixPosition(b1.matrixWorld); GC.setFromMatrixPosition(b2.matrixWorld);
            for (var q = 0; q <= 8; q++) {
              var tq = q / 4; if (tq <= 1) GP.copy(GA).lerp(GB, tq); else GP.copy(GB).lerp(GC, tq - 1);
              GP.sub(G1); var al = GP.dot(lim), bo = GP.dot(nC) + rad, lz = Math.abs(GP.dot(side));
              if (al > 0.15 * L && al < 1.15 * L && bo > 0 && lz < hw) need = Math.max(need, Math.atan2(bo, al));
            }
          }
          if (need > 0) { need = Math.min(need, 1.35); var cur = Math.atan2(dir.dot(nC), dir.dot(lim)); if (cur < need) dir.copy(lim).multiplyScalar(Math.cos(need)).addScaledVector(nC, Math.sin(need)).normalize(); }
          D.tip.copy(G1).addScaledVector(dir, L);
          GQ2.setFromUnitVectors(dirC, dir).multiply(GQ);                                                    // world orientation of the hanging part
          D.par.matrixWorld.decompose(G2, GQ3, GS); D.bone.quaternion.copy(GQ3.invert()).multiply(GQ2); D.bone.updateMatrixWorld(true);
        }
      }
      function hsl(r, g, b) { var mx = Math.max(r, g, b), mn = Math.min(r, g, b); return [mx === 0 ? 0 : (mx - mn) / mx, (0.299 * r + 0.587 * g + 0.114 * b) / 255]; }
      function tint(m, hexc) {
        if (!m.map || !m.map.image) return;
        if (!m.userData.src) {
          var im = m.map.image, c = document.createElement('canvas'); c.width = im.width; c.height = im.height;
          var x = c.getContext('2d'); x.drawImage(im, 0, 0); var dd = x.getImageData(0, 0, c.width, c.height), p = dd.data, ls = [];
          for (var i = 0; i < p.length; i += 4) { var h = hsl(p[i], p[i + 1], p[i + 2]); if (h[0] > 0.28) ls.push(h[1]); }
          ls.sort(); m.userData.src = dd; m.userData.ref = ls.length ? ls[ls.length >> 1] : 0.5; m.userData.cv = c;
        }
        var src = m.userData.src, cv2 = m.userData.cv, out = cv2.getContext('2d').createImageData(src.width, src.height), a = src.data, o = out.data, tc = hex(hexc), ref = m.userData.ref;
        for (var j = 0; j < a.length; j += 4) {
          var hh = hsl(a[j], a[j + 1], a[j + 2]), w = Math.min(1, Math.max(0, (hh[0] - 0.18) / 0.15)), k = Math.min(1.6, hh[1] / ref);
          o[j] = a[j] + (Math.min(255, tc[0] * k) - a[j]) * w; o[j + 1] = a[j + 1] + (Math.min(255, tc[1] * k) - a[j + 1]) * w; o[j + 2] = a[j + 2] + (Math.min(255, tc[2] * k) - a[j + 2]) * w; o[j + 3] = 255;
        }
        cv2.getContext('2d').putImageData(out, 0, 0);
        var t = new THREE.CanvasTexture(cv2); t.flipY = false; t.encoding = m.map.encoding; t.wrapS = m.map.wrapS; t.wrapT = m.map.wrapT;
        if (m.userData.tex) m.userData.tex.dispose(); m.userData.tex = t; m.map = t; m.needsUpdate = true;
      }
      if (opts.acc && skinned) {
        new THREE.GLTFLoader().load(opts.acc.glb, function (ga) {
          var keep = [];
          ga.scene.traverse(function (o) { if (o.isSkinnedMesh) keep.push(o); });
          keep.forEach(function (o) {
            var nm = o.name.replace(/^acc_/, '').replace(/[_.]\d+$/, '').replace(/_.*$/, '');
            var bl = o.skeleton.bones.map(function (b) { var k = b.name.replace(/[._]/g, ''); return bones[k] || bones[k.replace(/\d+$/, '')] || bones.spine; });   // older rigs have no spine2: fall back to spine
            // bind matrices come from the body itself: the items live in the body's model space, and the body's joints may sit
            // somewhere else than in the rig the item file was exported with (they did move: shoulder blade, shoulder, elbow)
            var il = bl.map(function (b, i) { var q = skinned.skeleton.bones.indexOf(b); return q >= 0 ? skinned.skeleton.boneInverses[q].clone() : o.skeleton.boneInverses[i].clone(); });
            var dg = DANGLE[nm] && !/tag/.test(o.name) ? makeDangle(o.geometry, bl, il, DANGLE[nm]) : null;
            var sk = new THREE.Skeleton(bl, il);
            var mm = o.material; mm.envMapIntensity = 0.6; if (mm.map) mm.map.anisotropy = 4;
            if (!mm.map) { mm.metalness = mm.color.r > 0.5 ? 0.9 : 0; mm.roughness = mm.color.r > 0.5 ? 0.3 : 0.5; }
            if (/tag/.test(o.name)) { mm.color.setRGB(0.83, 0.62, 0.22); mm.metalness = 1; mm.roughness = 0.28; }
            var m = new THREE.SkinnedMesh(o.geometry, mm); m.name = nm; m.frustumCulled = false; m.visible = false;
            m.bind(sk, skinned.bindMatrix); skinned.parent.add(m); (fit[nm] = fit[nm] || []).push(m); if (dg) { dg.mesh = m; dangles.push(dg); }
            if (nm === 'scarf' || nm === 'bandana') mm.side = THREE.DoubleSide;   // thin cloth: both faces are seen
          });
          var go = function () { accReady = true; if (d.look) buildAccessories(d.look); };
          if (!opts.acc.press) return go();
          fetch(opts.acc.press).then(function (r) { return r.json(); }).then(function (j) {
            var gm = skinned.geometry.clone(), n = gm.attributes.position.count; gm.morphAttributes.position = (gm.morphAttributes.position || []).slice(); if (gm.morphAttributes.normal) gm.morphAttributes.normal = gm.morphAttributes.normal.slice();   // new geometry: three caches morph state per geometry id
            var zn = null;
            for (var k in j) {
              var arr = new Float32Array(n * 3), ii = j[k].i, dd = j[k].d;
              for (var q = 0; q < ii.length; q++) { arr[ii[q] * 3] = dd[q * 3] / 1e4; arr[ii[q] * 3 + 1] = dd[q * 3 + 1] / 1e4; arr[ii[q] * 3 + 2] = dd[q * 3 + 2] / 1e4; }
              pressIdx[k] = gm.morphAttributes.position.length; gm.morphAttributes.position.push(new THREE.Float32BufferAttribute(arr, 3));
              if (gm.morphAttributes.normal) { zn = zn || new THREE.Float32BufferAttribute(new Float32Array(n * 3), 3); gm.morphAttributes.normal.push(zn); }
            }
            var dict0 = skinned.morphTargetDictionary || {}; for (var nm0 in dict0) { var at0 = gm.morphAttributes.position[dict0[nm0]]; if (at0) at0.name = nm0; if (gm.morphAttributes.normal && gm.morphAttributes.normal[dict0[nm0]]) gm.morphAttributes.normal[dict0[nm0]].name = nm0; }   // keep the model's own morph names (sit/lie correctives are animated by name)
            for (var kp in pressIdx) gm.morphAttributes.position[pressIdx[kp]].name = 'press_' + kp;
            var old = skinned.geometry; skinned.geometry = gm;
            // keep the SAME influences array: the animation mixer is already bound to it (rebuilding it made the sit / lie
            // corrective morphs stop animating); just grow it for the press morphs
            var infl = skinned.morphTargetInfluences, dic = skinned.morphTargetDictionary;
            if (infl && dic) { for (var kq in pressIdx) { while (infl.length <= pressIdx[kq]) infl.push(0); dic['press_' + kq] = pressIdx[kq]; } }
            else skinned.updateMorphTargets();
            old.dispose(); go();
          }, go);
        });
      }
      function pressApply() {
        if (!skinned.morphTargetInfluences) return; var L = d.look || {};
        for (var k in pressIdx) skinned.morphTargetInfluences[pressIdx[k]] = L[k] ? 1 : 0;
      }

      // ---------- accessories, built in model space then re-parented to bones ----------
      var accs = [];
      function attach(obj, bone) { model.add(obj); obj.updateMatrixWorld(true); bones[bone].attach(obj); accs.push(obj); return obj; }
      function buildAccessories(L) {
        accs.forEach(function (o) { if (o.parent) o.parent.remove(o); }); accs = [];
        if (skinned) skinned.skeleton.pose();
        model.updateMatrixWorld(true);
        var N = A.neckRing, FIT = accReady || !!opts.acc;   // fitted items pending: never flash the simple fallback shapes
        if (FIT) ['collar', 'harness', 'bandana', 'scarf'].forEach(function (k) {
          (fit[k] || []).forEach(function (m) { m.visible = !!L[k]; if (L[k] && m.material.map) tint(m.material, L[k]); });
        });
        if (L.collar && !FIT) {
          attach(ringObj(N, 0.013, L.collar, 0.5, 0.92), 'neck1');
          var tag = new THREE.Mesh(new THREE.CylinderGeometry(0.014, 0.014, 0.004, 20), mat('#d9b45a', 0.25));
          tag.position.copy(ringPoint(N, 0, 1.07)); tag.rotation.set(Math.PI / 2, 0, 0.8); attach(tag, 'neck1');
        }
        if (L.scarf && !FIT) {
          attach(ringObj(N, 0.028, L.scarf, 0.95, 0.9), 'neck1');
          [0, 1].forEach(function (i) {
            var tail = new THREE.Mesh(new THREE.BoxGeometry(0.045, 0.13 - i * 0.03, 0.014), mat(i ? '#f6f3ee' : L.scarf, 0.95));
            var p = ringPoint(N, 0.55 + i * 0.25, 1.12); tail.position.set(p.x, p.y - 0.05 - i * 0.02, p.z); tail.rotation.z = 0.25; tail.rotation.y = 0.3;
            attach(tail, 'neck1');
            if (!i) { var stripe = new THREE.Mesh(new THREE.BoxGeometry(0.047, 0.016, 0.016), mat('#f6f3ee', 0.95)); stripe.position.set(0, -0.05, 0); tail.add(stripe); }
          });
        }
        if (L.bandana && !FIT) {
          if (!L.collar && !L.scarf) attach(ringObj(N, 0.008, L.bandana, 0.75, 0.92), 'neck1');
          var a = ringPoint(N, -1.15, 1.04), b = ringPoint(N, 1.15, 1.04), mid = ringPoint(N, 0, 1.05);
          var tip = mid.clone().add(new V3(0.035, -0.15, 0));
          var geo = new THREE.BufferGeometry(); geo.setAttribute('position', new THREE.Float32BufferAttribute([a.x, a.y, a.z, b.x, b.y, b.z, tip.x, tip.y, tip.z, mid.x + .01, mid.y - .01, mid.z], 3));
          geo.setIndex([0, 3, 2, 3, 1, 2]); geo.computeVertexNormals();
          var m2 = mat(L.bandana, 0.8).clone(); m2.side = THREE.DoubleSide;
          attach(new THREE.Mesh(geo, m2), 'neck1');
        }
        if (L.harness && !FIT) {
          attach(ringObj(A.chest, 0.013, L.harness, 0.55, 0.95), 'chest');
          attach(ringObj(A.lowNeck, 0.012, L.harness, 0.55, 0.92), 'chest');
          var top = new THREE.Mesh(new THREE.BoxGeometry(0.1, 0.006, 0.05), mat(L.harness, 0.55));
          top.position.set(0.11, 0.165, 0); top.rotation.z = -0.35; attach(top, 'chest');
          var dring = new THREE.Mesh(new THREE.TorusGeometry(0.016, 0.004, 8, 20), mat('#c9c9c9', 0.3));
          dring.position.set(0.07, 0.163, 0); dring.rotation.y = Math.PI / 2; attach(dring, 'chest');
        }
        var C = v(A.crown);
        if (L.hat === 'beanie' || L.hat === 'cap') {
          var hc = L.hat === 'beanie' ? '#c0453a' : '#2d55e8';
          var dome = new THREE.Mesh(new THREE.SphereGeometry(0.062, 24, 12, 0, Math.PI * 2, 0, Math.PI / 2), mat(hc, 0.85));
          dome.scale.set(1, 0.85, 1.05); dome.position.copy(C).add(new V3(-0.01, 0, 0)); dome.rotation.z = 0.15; attach(dome, 'head');
          if (L.hat === 'beanie') { var pm = new THREE.Mesh(new THREE.SphereGeometry(0.022, 16, 12), mat('#f4efe6', 0.95)); pm.position.copy(C).add(new V3(-0.018, 0.058, 0)); attach(pm, 'head'); }
          else { var brim = new THREE.Mesh(new THREE.CylinderGeometry(0.055, 0.055, 0.005, 24, 1, false, -Math.PI / 2, Math.PI), mat(hc, 0.85)); brim.position.copy(C).add(new V3(0.035, 0.0, 0)); brim.rotation.z = -0.2; attach(brim, 'head'); }
        }
        if (L.hat === 'santa') {
          var sg = new THREE.Group(); sg.position.copy(C).add(new V3(-0.012, -0.004, 0)); sg.rotation.z = 0.55; sg.rotation.x = -0.15;
          var cone = new THREE.Mesh(new THREE.ConeGeometry(0.062, 0.15, 24), mat('#c8202b', 0.75)); cone.position.y = 0.075; sg.add(cone);
          var rim = new THREE.Mesh(new THREE.TorusGeometry(0.062, 0.014, 10, 28), mat('#f6f3ee', 0.95)); rim.rotation.x = Math.PI / 2; sg.add(rim);
          var pom = new THREE.Mesh(new THREE.SphereGeometry(0.019, 14, 10), mat('#f6f3ee', 0.95)); pom.position.y = 0.152; sg.add(pom);
          attach(sg, 'head');
        }
        if (L.hat === 'antler') {
          var brn = mat('#8a5a33', 0.8), stick = new THREE.CylinderGeometry(1, 1, 1, 8);
          [1, -1].forEach(function (s) {
            var ag = new THREE.Group(); ag.position.copy(C).add(new V3(-0.01, -0.005, s * 0.028)); ag.rotation.x = s * 0.25; ag.rotation.z = 0.15;
            var m1 = new THREE.Mesh(stick, brn); m1.scale.set(0.006, 0.11, 0.006); m1.position.y = 0.055; ag.add(m1);
            [[0.06, 0.6], [0.085, -0.7]].forEach(function (b) { var br = new THREE.Mesh(stick, brn); br.scale.set(0.005, 0.05, 0.005); br.position.set(Math.sin(b[1]) * 0.02, b[0] + 0.012, 0); br.rotation.z = -b[1]; ag.add(br); });
            var tp = new THREE.Mesh(new THREE.SphereGeometry(0.009, 10, 8), brn); tp.position.y = 0.112; ag.add(tp);
            attach(ag, 'head');
          });
        }
      }

      // ---------- state machine (same rules as dogkit's animDog) ----------
      var cur = null, curName = '', lock = 0, still = 0, posture = 'stand', forced = '', goal = '', once = 0;
      // speed-blended locomotion: walk / trot / gallop run together on one shared stride phase, weighted by speed
      var LOCO = ['walk', 'trot', 'gallop'], OFF = (opts && opts.gaitOff) || { walk: 0.362, trot: 0.278, gallop: 0.448 };   // stride phase of each clip where the left fore paw reaches furthest
      var loco = { on: false, w: 0, ph: 0, spd: 1, gw: { walk: 1, trot: 0, gallop: 0 } };
      function gaitW(s) {
        var sm = function (a, b, x) { var u = Math.min(1, Math.max(0, (x - a) / (b - a))); return u * u * (3 - 2 * u); };
        var t = sm(1.3, 2.0, s), g = sm(3.0, 4.0, s);
        return { walk: 1 - t, trot: t * (1 - g), gallop: g };
      }
      function locoStart() {
        if (loco.on) return; loco.on = true;
        if (cur) { cur.fadeOut(0.3); cur = null; curName = ''; }
        LOCO.forEach(function (n) { var a = acts[n]; if (a) { a.reset(); a.timeScale = 0; a.setEffectiveWeight(0); a.play(); } });
      }
      function locoStop() { loco.on = false; }
      function locoTick(dt) {
        var any = loco.on || loco.w > 0.001; if (!any) return;
        loco.w = Math.max(0, Math.min(1, loco.w + (loco.on ? 1 : -1) * dt / 0.3));
        var tgt = gaitW(loco.spd), f = 0, k = Math.min(1, dt / 0.25);
        LOCO.forEach(function (n) { loco.gw[n] += (tgt[n] - loco.gw[n]) * k; var a = acts[n]; if (a) f += loco.gw[n] / a.getClip().duration; });
        var within = Math.min(1.25, Math.max(0.85, loco.spd / (loco.spd > 3.5 ? 5 : loco.spd > 1.65 ? 2.5 : 1)));
        loco.ph = (loco.ph + dt * f * within) % 1;
        LOCO.forEach(function (n) {
          var a = acts[n]; if (!a) return;
          a.enabled = true; a.time = ((loco.ph + OFF[n]) % 1) * a.getClip().duration; a.setEffectiveWeight(loco.gw[n] * loco.w);
        });
        if (!loco.on && loco.w <= 0) LOCO.forEach(function (n) { var a = acts[n]; if (a) { a.stop(); a.timeScale = 1; } });
      }
      function play(n, fade) {
        var a = acts[n]; if (!a || cur === a) return;
        if (loco.on || loco.w > 0) {               // leaving the blended locomotion: fade it out while the new clip fades in
          locoStop(); if (LOCO.indexOf(n) >= 0) { loco.w = 0; LOCO.forEach(function (m) { var b = acts[m]; if (b) { b.stop(); b.timeScale = 1; } }); }
          a.reset().setEffectiveWeight(1).fadeIn(fade == null ? 0.3 : fade).play(); cur = a; curName = n; return;
        }
        a.reset().setEffectiveWeight(1).play(); if (cur) cur.crossFadeTo(a, fade == null ? 0.25 : fade, false);
        cur = a; curName = n;
      }
      var d = {
        g: g, model: model, mixer: mixer, acts: acts, bones: bones, look: null, coat: '', dangles: dangles,
        get clip() { return curName; },
        play: function (n) {   // 'sit' | 'lie' | 'stand' walk the dog there through the real transitions
          forced = ''; goal = '';
          if (n === 'sit' || n === 'lie' || n === 'stand') goal = n;
          else if (n) { forced = n; posture = 'stand'; play(n, 0.3); if (n === 'pee' || n === 'poop') { once = acts[n] ? acts[n].getClip().duration : 0; } }
        },
        setLook: function (look, coat) {
          d.look = Object.assign({}, look || {}); d.coat = coat || '';
          // Christmas set (santa hat or antlers + a scarf): it is worn alone - collar, harness and bandana are hidden while it is on
          if ((d.look.hat === 'santa' || d.look.hat === 'antler') && d.look.scarf) { delete d.look.collar; delete d.look.harness; delete d.look.bandana; }
          var L = d.look; if (!L.tail || L.tail === 'auto') L.tail = 'level'; if (!L.ear || L.ear === 'auto') L.ear = 'up';
          buildOffsets(L); buildAccessories(L); recolor();
        },
        update: function (dt, moving, speed) {
          for (var rn in offsets) bones[rn].quaternion.copy(restQ[rn]);   // bones a clip does not animate must not keep the previous frame's offset (ear shapes flickered)
          locoTick(dt);
          mixer.update(dt);
          if (once > 0) { once -= dt; if (once <= 0) { forced = ''; goal = ''; play('idle', 0.3); } }   // pee / poop play once, then back to normal
          if (!forced && lock <= 0 && goal) {
            if (goal !== posture) {
              if (posture !== 'stand') { play(posture === 'lie' ? 'lie_up' : 'stand_up', 0.2); lock = posture === 'lie' ? 2.3 : 2.2; posture = 'stand'; }
              else { play(goal === 'sit' ? 'sit_down' : 'lie_down', 0.25); lock = goal === 'sit' ? 2.2 : 2.7; posture = goal; }
            } else play(goal === 'stand' ? 'idle' : goal);
          } else if (!forced && lock <= 0) {
            if (moving) {
              still = 0;
              if (posture !== 'stand') { play(posture === 'lie' ? 'lie_up' : 'stand_up', 0.2); lock = posture === 'lie' ? 2.3 : 2.2; posture = 'stand'; }
              else { loco.spd = speed || 1; locoStart(); curName = loco.spd > 3.5 ? 'gallop' : loco.spd > 1.65 ? 'trot' : 'walk'; }
            } else {
              still += dt;
              if (posture === 'stand' && still > 2.4) { play('sit_down', 0.25); lock = 2.2; posture = 'sit'; }
              else if (posture === 'sit' && still > 14) { play('lie_down', 0.3); lock = 2.7; posture = 'lie'; }
              else play(posture === 'sit' ? 'sit' : posture === 'lie' ? 'lie' : 'idle');
            }
          }
          if (lock > 0) lock -= dt;
          applyOffsets(); pressApply(); dangleStep(dt);
        }
      };
      play('idle', 0);
      d.setLook({}, '');
      onReady(d);
    });
  };
})();
