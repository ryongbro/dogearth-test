import { test } from "node:test";
import assert from "node:assert/strict";
import { generateKeyPairSync, createPublicKey, verify } from "node:crypto";
import { deleteAccount } from "../supabase/functions/delete-account/handler.ts";

const { privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const env = {
  SUPABASE_URL: "http://supabase",
  APPLE_CLIENT_ID: "com.example.dogearth", APPLE_TEAM_ID: "TEAM", APPLE_KEY_ID: "KEY",
  APPLE_PRIVATE_KEY: privateKey.export({ type: "pkcs8", format: "pem" }),
};
const request = (body = { apple_authorization_code: "code" }, headers = { authorization: "Bearer user", apikey: "public" }) =>
  new Request("http://fn", { method: "POST", headers, body: typeof body === "string" ? body : JSON.stringify(body) });

/** 바깥 서버(애플, 데이터베이스)만 흉내 낸다. */
function outside({ remove = 200, token = 200, revoke = 200 } = {}) {
  const calls = [];
  const fetch = async (url, init) => {
    calls.push({ url: String(url), init });
    if (String(url).endsWith("/rpc/delete_my_account")) return Response.json({ ok: true }, { status: remove });
    if (String(url).endsWith("/auth/token")) return Response.json({ refresh_token: "refresh" }, { status: token });
    return new Response(null, { status: revoke });
  };
  return { fetch, calls };
}

test("계정을 지운 다음 애플 연결을 끊는다", async () => {
  const { fetch, calls } = outside();
  const res = await deleteAccount(request(), env, fetch);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true, apple_revoked: true });
  assert.deepEqual(calls.map((c) => c.url), [
    "http://supabase/rest/v1/rpc/delete_my_account", "https://appleid.apple.com/auth/token", "https://appleid.apple.com/auth/revoke"]);
  assert.equal(calls[0].init.headers.authorization, "Bearer user");
  assert.equal(calls[0].init.headers.apikey, "public");
  const exchange = calls[1].init.body;
  assert.equal(exchange.get("code"), "code");
  assert.equal(exchange.get("grant_type"), "authorization_code");
  assert.equal(calls[2].init.body.get("token"), "refresh");
  assert.equal(calls[2].init.body.get("token_type_hint"), "refresh_token");

  const [head, claims, signature] = exchange.get("client_secret").split(".");
  assert.deepEqual(JSON.parse(Buffer.from(head, "base64url")), { alg: "ES256", kid: "KEY" });
  const c = JSON.parse(Buffer.from(claims, "base64url"));
  assert.deepEqual([c.iss, c.sub, c.aud], ["TEAM", "com.example.dogearth", "https://appleid.apple.com"]);
  assert.ok(c.exp > c.iat && c.exp - c.iat <= 600);
  assert.ok(verify("sha256", Buffer.from(`${head}.${claims}`), { key: createPublicKey(privateKey), dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "base64url")));
});

for (const [name, options, body, settings] of [
  ["애플이 코드를 거절해도", { token: 400 }, undefined, env],
  ["애플 연결 끊기가 실패해도", { revoke: 500 }, undefined, env],
  ["코드가 없어도", {}, {}, env],
  ["본문이 비어 있어도", {}, "", env],
  ["애플 키를 아직 넣지 않았어도", {}, undefined, { SUPABASE_URL: "http://supabase" }],
]) {
  test(`${name} 탈퇴는 끝난다`, async () => {
    const res = await deleteAccount(request(body), settings, outside(options).fetch);
    assert.deepEqual([res.status, await res.json()], [200, { ok: true, apple_revoked: false }]);
  });
}

test("로그인하지 않았거나 토큰이 틀리면 애플에 아무것도 보내지 않는다", async () => {
  const none = outside();
  assert.equal((await deleteAccount(request({}, {}), env, none.fetch)).status, 401);
  assert.equal(none.calls.length, 0);
  const bad = outside({ remove: 401 });
  const res = await deleteAccount(request(), env, bad.fetch);
  assert.deepEqual([res.status, await res.json()], [401, { message: "unauthorized" }]);
  assert.equal(bad.calls.length, 1);
});

test("계정을 지우지 못하면 실패로 답하고 애플 연결은 그대로 둔다", async () => {
  const { fetch, calls } = outside({ remove: 500 });
  const res = await deleteAccount(request(), env, fetch);
  assert.deepEqual([res.status, await res.json()], [500, { message: "delete_failed" }]);
  assert.equal(calls.length, 1);
});
