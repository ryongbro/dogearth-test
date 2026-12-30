// 실제 앱처럼 HTTP로 부른다. 애플 로그인만 시험용 토큰으로 대신한다.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createHmac } from "node:crypto";
import { execFileSync } from "node:child_process";
import { pool, sql, authUser, member, friends, spot, at } from "./helpers.mjs";

after(() => pool.end());
const status = JSON.parse(execFileSync("npx", ["supabase", "status", "-o", "json"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }));
const b64 = (v) => Buffer.from(JSON.stringify(v)).toString("base64url");
const token = (sub, seconds = 3600) => {
  const now = Math.floor(Date.now() / 1000);
  const body = `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ sub, role: "authenticated", aud: "authenticated", iat: now - 7200, exp: now + seconds })}`;
  return `${body}.${createHmac("sha256", status.JWT_SECRET).update(body).digest("base64url")}`;
};
async function post(path, body, jwt) {
  const res = await fetch(status.API_URL + path, {
    method: "POST",
    headers: { apikey: status.PUBLISHABLE_KEY, "content-type": "application/json", ...(jwt && { authorization: `Bearer ${jwt}` }) },
    body: JSON.stringify(body),
  });
  return { status: res.status, body: await res.json().catch(() => null) };
}
const rpc = (fn, body, jwt) => post(`/rest/v1/rpc/${fn}`, body, jwt);

test("가입부터 위치 확인까지 HTTP로 이어진다", async () => {
  const [a, b] = await friends();
  const [ta, tb] = [token(a), token(b)];
  const share = await rpc("start_share", { p_viewers: [b], p_mode: "walk" }, ta);
  assert.equal(share.status, 200);
  const sent = await rpc("send_signal", { p_share: share.body.id, p_position: spot() }, ta);
  assert.deepEqual(sent, { status: 200, body: { expires_at: share.body.expires_at } });
  const seen = await rpc("friend_locations", {}, tb);
  assert.equal(seen.body[0].position.lat, 37.59);
  await rpc("send_signal", { p_share: share.body.id, p_position: null }, ta);
  assert.equal((await rpc("friend_locations", {}, tb)).body[0].position, null);
  assert.equal((await rpc("location_views", { p_days: 30 }, ta)).body[0].count, 1);
  await rpc("stop_share", {}, ta);
  const late = await rpc("send_signal", { p_share: share.body.id, p_position: spot({ recorded_at: at() }) }, ta);
  assert.equal(late.status, 410);
  assert.equal(late.body.message, "share_ended");
  assert.equal(late.body.hint, "위치 공유가 끝났어요.");
});

test("문서의 HTTP 오류 번호와 한국어 안내가 그대로 온다", async () => {
  const id = await authUser();
  const res = await rpc("friends", {}, token(id));
  assert.deepEqual(res, { status: 403, body: { code: "PT403", message: "not_registered", details: null, hint: "먼저 가입을 마쳐 주세요." } });
});

test("토큰이 없거나 만료되거나 위조되면 401이다", async () => {
  const a = await member();
  assert.equal((await rpc("me", {})).status, 401);
  assert.equal((await rpc("me", {}, token(a, -3600))).status, 401);
  assert.equal((await rpc("me", {}, token(a).slice(0, -6) + "AAAAAA")).status, 401);
});

test("테이블은 주소로 열리지 않는다", async () => {
  const a = await member();
  for (const path of ["members", "positions", "live_shares"]) {
    for (const schema of ["public", "app"]) {
      const res = await fetch(`${status.API_URL}/rest/v1/${path}`, {
        headers: { apikey: status.PUBLISHABLE_KEY, authorization: `Bearer ${token(a)}`, "accept-profile": schema },
      });
      assert.ok([404, 406].includes(res.status), `${schema}.${path} ${res.status}`);
    }
  }
});

test("애플이 아닌 방법으로는 가입할 수 없다", async () => {
  const settings = await (await fetch(`${status.API_URL}/auth/v1/settings`, { headers: { apikey: status.PUBLISHABLE_KEY } })).json();
  const on = Object.keys(settings.external).filter((k) => settings.external[k]);
  assert.deepEqual(on, ["apple"]);
  const email = await post("/auth/v1/signup", { email: "test@example.com", password: "password123" });
  assert.ok(email.status >= 400);
  const forged = await post("/auth/v1/token?grant_type=id_token", { provider: "apple", id_token: token(await authUser()) });
  assert.ok(forged.status >= 400);
});

test("탈퇴 주소로 내 계정만 지워진다", async () => {
  const [a, b] = await friends();
  assert.equal((await post("/functions/v1/delete-account", {})).status, 401);
  assert.equal((await post("/functions/v1/delete-account", {}, token(a, -3600))).status, 401);
  const res = await post("/functions/v1/delete-account", {}, token(a));
  assert.deepEqual(res, { status: 200, body: { ok: true, apple_revoked: false } });
  assert.deepEqual(await sql("select id from auth.users where id = any($1)", [[a, b]]), [{ id: b }]);
});
