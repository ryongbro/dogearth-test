/* Weesky GLB adapter for dogearth  (three.js r128 + examples/js/loaders/GLTFLoader.js)
 *
 *   loadWeesky('weesky_rig.glb', d => { scene.add(d.g); d.setLook(dog.look, dog.coat); }, { mask: 'weesky_mask.png' })
 *   every frame:  d.update(dt, moving, speed)      // speed in m/s: <1.6 walk, <3.5 trot, else gallop
 *   d.play('sit' | 'lie' | 'stand')   // go to that posture with the real transition
 *   d.play('walk' | 'trot' | 'gallop' | 'wag' | 'alert' | 'idle' | 'sniff')   // loops
 *   d.play('pee' | 'poop')   // plays once (~7 s), then returns to automatic   // force a clip; d.play('') returns to automatic
 *   d.setLook(look, coat)  // same look object as dogkit: ear, tail, eye, nose, collar, harness, bandana, scarf, hat
 *
 * Clips: idle walk trot gallop sit_down sit stand_up lie_down lie lie_up sniff pee poop wag alert
 * idle/walk/trot/gallop/sit/stand_up/lie: real dog motion capture (AI4Animation, SIGGRAPH 2018, CC BY-NC 4.0), retargeted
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
        var L = d.look || {}, coat = d.coat || '', eye = L.eye || '', nose = L.nose || '', eyeA = L.eyeR || eye, eyeB = L.eyeL || eye; // 오드아이: 마스크 R=오른쪽 눈(+z), G=왼쪽 눈, B=코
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
          var ec = mr >= mg ? ea : eb, mm = me; if (ec && mm > 0) { var k2 = 0.45 + lum * 1.3; r += (ec[0] * k2 - r) * mm; gg += (ec[1] * k2 - gg) * mm; b += (ec[2] * k2 - b) * mm; }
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
            var sk = new THREE.Skeleton(o.skeleton.bones.map(function (b) { return bones[b.name.replace(/[._]/g, '')]; }), o.skeleton.boneInverses);
            var mm = o.material; mm.envMapIntensity = 0.6; if (mm.map) mm.map.anisotropy = 4;
            if (!mm.map) { mm.metalness = mm.color.r > 0.5 ? 0.9 : 0; mm.roughness = mm.color.r > 0.5 ? 0.3 : 0.5; }
            var m = new THREE.SkinnedMesh(o.geometry, mm); m.name = nm; m.frustumCulled = false; m.visible = false;
            m.bind(sk, skinned.bindMatrix); skinned.parent.add(m); (fit[nm] = fit[nm] || []).push(m);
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
            var old = skinned.geometry; skinned.geometry = gm; skinned.updateMorphTargets(); old.dispose(); go();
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
      function play(n, fade) {
        var a = acts[n]; if (!a || cur === a) return;
        a.reset().setEffectiveWeight(1).play(); if (cur) cur.crossFadeTo(a, fade == null ? 0.25 : fade, false);
        cur = a; curName = n;
      }
      var d = {
        g: g, model: model, mixer: mixer, acts: acts, bones: bones, look: null, coat: '',
        get clip() { return curName; },
        play: function (n) {   // 'sit' | 'lie' | 'stand' walk the dog there through the real transitions
          forced = ''; goal = '';
          if (n === 'sit' || n === 'lie' || n === 'stand') goal = n;
          else if (n) { forced = n; posture = 'stand'; play(n, 0.3); if (n === 'pee' || n === 'poop') { once = acts[n] ? acts[n].getClip().duration : 0; } }
        },
        setLook: function (look, coat) {
          d.look = Object.assign({}, look || {}); d.coat = coat || '';
          var L = d.look; if (!L.tail || L.tail === 'auto') L.tail = 'level'; if (!L.ear || L.ear === 'auto') L.ear = 'up';
          buildOffsets(L); buildAccessories(L); recolor();
        },
        update: function (dt, moving, speed) {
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
              else play(speed > 3.5 ? 'gallop' : speed > 1.6 ? 'trot' : 'walk');
            } else {
              still += dt;
              if (posture === 'stand' && still > 2.4) { play('sit_down', 0.25); lock = 2.2; posture = 'sit'; }
              else if (posture === 'sit' && still > 14) { play('lie_down', 0.3); lock = 2.7; posture = 'lie'; }
              else play(posture === 'sit' ? 'sit' : posture === 'lie' ? 'lie' : 'idle');
            }
          }
          if (lock > 0) lock -= dt;
          applyOffsets(); pressApply();
        }
      };
      play('idle', 0);
      d.setLook({}, '');
      onReady(d);
    });
  };
})();
