// 부하 시험: npm run load. 걷는 사람과 보는 사람이 10초마다 한 번씩 부르는 상황을 흉내 낸다.
// PEOPLE명이 모두 공유를 켜고, 저마다 친구 10명의 위치를 본다.
import { createHmac } from "node:crypto";
import { execFileSync } from "node:child_process";
import { pool, sql, spot } from "./helpers.mjs";

const PEOPLE = Number(process.env.PEOPLE ?? 1000);
const SECONDS = Number(process.env.SECONDS ?? 20);
const EVERY = 10;
const status = JSON.parse(execFileSync("npx", ["supabase", "status", "-o", "json"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }));
const b64 = (v) => Buffer.from(JSON.stringify(v)).toString("base64url");
const token = (sub) => {
  const body = `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ sub, role: "authenticated", aud: "authenticated", exp: Math.floor(Date.now() / 1000) + 3600 })}`;
  return `${body}.${createHmac("sha256", status.JWT_SECRET).update(body).digest("base64url")}`;
};

await sql("delete from auth.users where email like '%@load.test'");
const people = (await sql(`insert into auth.users (id, aud, role, email)
  select gen_random_uuid(), 'authenticated', 'authenticated', i || '@load.test' from generate_series(1, $1::int) i returning id`, [PEOPLE])).map((r) => r.id);
await sql("insert into app.members (id, nickname) select id, '부하' from unnest($1::uuid[]) id", [people]);
// 둥글게 앉아 앞뒤 다섯 명씩과 친구
await sql(`with p as (select id, ord - 1 as n from unnest($1::uuid[]) with ordinality t(id, ord))
  insert into app.friendships (a, b) select least(x.id, y.id), greatest(x.id, y.id)
  from p x cross join generate_series(1, 5) d join p y on y.n = (x.n + d) % $2::int on conflict do nothing`, [people, PEOPLE]);
await sql("insert into app.shares (owner, mode, expires_at) select id, 'walk', now() + interval '6 hours' from unnest($1::uuid[]) id", [people]);
await sql(`insert into app.share_viewers select s.id, case when f.a = s.owner then f.b else f.a end
  from app.shares s join app.friendships f on s.owner in (f.a, f.b) where s.owner = any($1)`, [people]);
const shares = new Map((await sql("select owner, id from app.shares where owner = any($1)", [people])).map((r) => [r.owner, r.id]));

const times = { send_signal: [], friend_locations: [] };
const errors = {};
async function hit(fn, id, body) {
  const t = performance.now();
  try {
    const res = await fetch(`${process.env.API_URL ?? status.API_URL}/rest/v1/rpc/${fn}`, {
      method: "POST", body: JSON.stringify(body),
      headers: { apikey: status.PUBLISHABLE_KEY, authorization: `Bearer ${token(id)}`, "content-type": "application/json" },
    });
    const out = await res.json();
    if (!res.ok) errors[out.message] = (errors[out.message] ?? 0) + 1;
  } catch (e) {
    errors[e.cause?.code ?? e.message] = (errors[e.cause?.code ?? e.message] ?? 0) + 1;
  }
  times[fn].push(performance.now() - t);
}

const waiting = [];
const began = performance.now();
for (let i = 0; i < (PEOPLE * SECONDS) / EVERY; i++) {
  const due = (i * EVERY * 1000) / PEOPLE - (performance.now() - began);
  if (due > 1) await new Promise((r) => setTimeout(r, due));
  const id = people[i % PEOPLE];
  waiting.push(hit("send_signal", id, { p_share: shares.get(id), p_position: spot() }), hit("friend_locations", id, {}));
}
await Promise.all(waiting);
const took = (performance.now() - began) / 1000;
for (const [fn, t] of Object.entries(times)) {
  t.sort((a, b) => a - b);
  const at = (q) => t[Math.floor((t.length - 1) * q)].toFixed(0);
  console.log(`${fn}: ${t.length}번, 절반 ${at(0.5)}ms, 95% ${at(0.95)}ms, 최대 ${at(1)}ms`);
}
console.log(`${PEOPLE}명, 초당 ${((PEOPLE / EVERY) * 2).toFixed(0)}번 목표, ${took.toFixed(1)}초 걸림, 오류 ${JSON.stringify(errors)}`);
await sql("delete from auth.users where email like '%@load.test'");
await pool.end();
