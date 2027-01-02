// 웹 시연 엔진(dog-motion.js)의 결과를 뽑아 Swift 이식이 같은 값을 내는지 비교하는 자료를 만든다
// 사용: node make-fixtures.js <dog-motion 폴더>
const fs = require('fs'), path = require('path'), src = path.resolve(process.argv[2]), {Dog} = require(src + '/dog-motion.js'), Mesh = require(src + '/dog-mesh.js'), cfg = require(src + '/dog-profiles.json');
const plain = JSON.parse(JSON.stringify(cfg)); for (const b of Object.values(plain.breeds)) if (b.rig) { delete b.rig; delete b.sniff; delete b.poses; }
const plan = [['stand', 'calm', 1], ['walk', 'calm', 3], ['trot', 'happy', 2.5], ['gallop', 'happy', 3], ['walk', 'alert', 2], ['sit', 'greet', 2.5], ['down', 'calm', 2.5], ['stand', 'tense', 1.5], ['bow', 'greet', 2], ['sniff', 'calm', 2], ['stand', 'fear', 2], ['shake', 'calm', 2], ['pee', 'calm', 6], ['poop', 'calm', 15]];
const r = x => +x.toFixed(7), runs = [];
for (const [breed, months, sex, rig] of [['husky', 36, 'M', 0], ['weesky', 36, 'M', 1], ['weesky', 2, 'F', 0], ['corgi', 5, 'M', 0], ['maltese', 150, 'F', 0], ['frenchie', 36, 'M', 0], ['pomeranian', 12, 'M', 0]]) {
  const d = new Dog(rig ? cfg : plain, breed, months, {sex}), frames = []; d.goal = .6; let n = 0, events = 0;
  for (const [move, mood, sec] of plan) { d.set({move, mood}); for (let i = 0; i < sec * 60; i++) { const o = d.step(1 / 60); events += d.events.splice(0).length; if (n++ % 47 === 0) frames.push([...o.bones.flatMap(b => [...b.p, ...b.B.x]), ...o.tail[7], ...o.nose, o.ears[0].turn, o.ears[1].flap].map(r)); } }
  runs.push({breed, months, sex, rig: !!rig, events, frames});
}
const mesh = [['husky', 36], ['corgi', 3], ['maltese', 150], ['poodle', 36], ['pomeranian', 36], ['gsd', 24], ['shiba', 36], ['beagle', 36], ['frenchie', 36]].map(([b, m]) => { const q = Mesh.build(Dog, plain, b, m), s = a => { let t = 0; for (const x of a) t += x; return t; }; return {breed: b, months: m, verts: q.pos.length / 3, tris: q.ind.length / 3, pos: s(q.pos), col: s(q.col), fur: s(q.fur), band: [s(q.band.pos), s(q.band.nor), s(q.band.sw.map((v, i) => v * q.band.si[i]))], eye: [...q.eyes[1].p, q.eyes[1].r, ...q.nose.p], ear: !q.ears.length ? [] : [s(q.ears[1].pos), s(q.ears[1].nor), s(q.ears[1].col), s(q.ears[1].fur)]}; });
fs.writeFileSync(__dirname + '/DogMotionTests/Fixtures/web-engine.json', JSON.stringify({plan, runs, mesh}));
