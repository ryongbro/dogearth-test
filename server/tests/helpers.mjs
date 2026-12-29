import pg from "pg";
import { randomUUID } from "node:crypto";

export const pool = new pg.Pool({
  connectionString: process.env.DB_URL ?? "postgresql://postgres:postgres@127.0.0.1:54322/postgres",
  max: 8,
});

/** 관리자 권한으로 실행. 시간을 앞당기거나 저장된 값을 확인할 때만 쓴다. */
export const sql = async (text, params = []) => (await pool.query(text, params)).rows;

/** 앱이 부르는 것과 같은 권한(authenticated)으로 함수를 부른다. */
export async function call(uid, fn, args = {}, role = "authenticated") {
  const client = await pool.connect();
  try {
    await client.query("begin");
    await client.query("select set_config('request.jwt.claims', $1, true)", [
      JSON.stringify(uid ? { sub: uid, role } : { role }),
    ]);
    await client.query(`set local role ${role}`);
    const keys = Object.keys(args);
    const list = keys.map((k, i) => `${k} => $${i + 1}`).join(", ");
    const values = keys.map((k) => {
      const v = args[k];
      return v !== null && typeof v === "object" && !Array.isArray(v) ? JSON.stringify(v) : v;
    });
    const { rows } = await client.query(`select public.${fn}(${list}) as r`, values);
    await client.query("commit");
    return rows[0].r;
  } catch (e) {
    await client.query("rollback");
    throw e;
  } finally {
    client.release();
  }
}

export async function authUser() {
  const id = randomUUID();
  await sql("insert into auth.users (id, aud, role) values ($1, 'authenticated', 'authenticated')", [id]);
  return id;
}

export async function member(nickname = "위스키네") {
  const id = await authUser();
  const p = await call(id, "current_policies");
  await call(id, "register", { p_nickname: nickname, p_terms: p.terms, p_privacy: p.privacy, p_over_14: true });
  return id;
}

export async function agreeLocation(id) {
  const p = await call(id, "current_policies");
  return call(id, "set_location_consent", {
    p_agreed: true, p_location: p.location, p_location_notice: p.location_notice,
  });
}

export async function befriend(a, b) {
  const { token } = await call(a, "create_invite", { p_kind: "qr" });
  return call(b, "accept_invite", { p_token: token });
}

/** 친구 둘. a는 위치 공유에 동의한 상태. */
export async function friends() {
  const a = await member("위스키네");
  const b = await member("보리네");
  await agreeLocation(a);
  await befriend(a, b);
  return [a, b];
}

export const at = (seconds = 0) => new Date(Date.now() + seconds * 1000).toISOString();
export const spot = (over = {}) => ({ lat: 37.59, lng: 127.02, accuracy: 8.5, recorded_at: at(), ...over });
export const dog = (over = {}) => ({
  id: randomUUID(), name: "위스키", breed: "corgi", coat: "red_white",
  outfit: { collar: "navy" }, age_months: 38, ...over,
});
