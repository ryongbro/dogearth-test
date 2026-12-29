type Env = Record<string, string | undefined>;
type Fetch = typeof fetch;

const APPLE = "https://appleid.apple.com";
const json = (status: number, body: unknown) => Response.json(body, { status });

/**
 * 회원 탈퇴. 사용자 자신의 토큰으로 계정을 지우고, 이어서 애플 로그인 연결을 끊는다.
 * 관리자 키를 쓰지 않으므로 이 함수로 남의 계정을 지울 수 없다.
 */
export async function deleteAccount(req: Request, env: Env, fetch: Fetch): Promise<Response> {
  const authorization = req.headers.get("authorization");
  if (req.method !== "POST" || !authorization) return json(401, { message: "unauthorized" });
  const body = await req.json().catch(() => null);

  const deleted = await fetch(`${env.SUPABASE_URL}/rest/v1/rpc/delete_my_account`, {
    method: "POST",
    headers: { authorization, apikey: req.headers.get("apikey") ?? "", "content-type": "application/json" },
    body: "{}",
  });
  await deleted.body?.cancel();
  if (deleted.status === 401 || deleted.status === 403) return json(401, { message: "unauthorized" });
  if (!deleted.ok) return json(500, { message: "delete_failed" });

  const code = body?.apple_authorization_code;
  const revoked = typeof code === "string" && code !== "" &&
    await revokeApple(code, env, fetch).catch(() => false);
  return json(200, { ok: true, apple_revoked: revoked });
}

async function revokeApple(code: string, env: Env, fetch: Fetch): Promise<boolean> {
  const { APPLE_CLIENT_ID, APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY } = env;
  if (!APPLE_CLIENT_ID || !APPLE_TEAM_ID || !APPLE_KEY_ID || !APPLE_PRIVATE_KEY) return false;
  const client = {
    client_id: APPLE_CLIENT_ID,
    client_secret: await clientSecret(APPLE_CLIENT_ID, APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY),
  };
  const exchanged = await fetch(`${APPLE}/auth/token`, {
    method: "POST",
    body: new URLSearchParams({ ...client, code, grant_type: "authorization_code" }),
  });
  if (!exchanged.ok) return false;
  const { refresh_token } = await exchanged.json();
  const revoked = await fetch(`${APPLE}/auth/revoke`, {
    method: "POST",
    body: new URLSearchParams({ ...client, token: refresh_token, token_type_hint: "refresh_token" }),
  });
  return revoked.ok;
}

async function clientSecret(clientId: string, teamId: string, keyId: string, pem: string): Promise<string> {
  const der = Uint8Array.from(atob(pem.replace(/\\n/g, "").replace(/-----[^-]+-----|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const encode = (value: unknown) => base64url(new TextEncoder().encode(JSON.stringify(value)));
  const unsigned = `${encode({ alg: "ES256", kid: keyId })}.${encode({ iss: teamId, iat: now, exp: now + 300, aud: APPLE, sub: clientId })}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

const base64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
