import { test, after, describe } from "node:test";
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { pool, sql, call, authUser, member, agreeLocation, befriend, friends, at, spot, dog } from "./helpers.mjs";

after(() => pool.end());
const fails = (promise, message) => assert.rejects(promise, (e) => {
  assert.equal(e.message, message);
  assert.match(e.code, /^PT4\d\d$/);
  assert.ok(e.hint, "화면에 쓸 안내 문장이 있어야 함");
  return true;
});
const start = (a, viewers, mode = "walk") => call(a, "start_share", { p_viewers: viewers, p_mode: mode });
const signal = (a, share, position) => call(a, "send_signal", { p_share: share.id, p_position: position });
const see = (b) => call(b, "friend_locations");
const views = (a) => call(a, "location_views", { p_days: 30 });

describe("접근 권한", () => {
  test("앱 권한으로 테이블을 직접 읽거나 쓸 수 없다", async () => {
    const open = await sql(`
      select c.relname, r.rolname from pg_class c join pg_namespace n on n.oid = c.relnamespace
      cross join (values ('anon'), ('authenticated')) r(rolname)
      where n.nspname in ('app', 'public') and c.relkind in ('r', 'v', 'm', 'p')
        and has_schema_privilege(r.rolname, n.oid, 'usage')
        and has_table_privilege(r.rolname, c.oid, 'select, insert, update, delete')`);
    assert.deepEqual(open, []);
    const [{ usable }] = await sql("select has_schema_privilege('authenticated', 'app', 'usage') usable");
    assert.equal(usable, false);
    const noRls = await sql(`select relname from pg_class where relnamespace = 'app'::regnamespace and relkind = 'r' and not relrowsecurity`);
    assert.deepEqual(noRls, []);
  });

  test("앱에 열린 함수는 문서에 있는 것뿐이고, 로그인하지 않으면 하나도 부를 수 없다", async () => {
    const fns = await sql(`
      select p.proname, p.prosecdef, p.proconfig,
        has_function_privilege('authenticated', p.oid, 'execute') member,
        has_function_privilege('anon', p.oid, 'execute') anon
      from pg_proc p where p.pronamespace = 'public'::regnamespace order by 1`);
    assert.deepEqual(fns.filter((f) => f.member).map((f) => f.proname), [
      "accept_invite", "block_member", "blocked_members", "cancel_invites", "create_invite", "current_policies",
      "delete_dog", "delete_my_account", "export_my_data", "friend_locations", "friends", "location_views", "me",
      "preview_invite", "register", "remove_friend", "report_member", "save_dog", "send_signal",
      "set_location_consent", "start_share", "stop_share", "unblock_member", "update_nickname",
    ]);
    assert.deepEqual(fns.filter((f) => f.anon), []);
    for (const f of fns.filter((x) => x.prosecdef)) assert.deepEqual(f.proconfig, ['search_path=""'], f.proname);
  });
});

describe("가입과 내 정보", () => {
  test("가입 전에는 me의 member가 null이고 다른 기능은 막힌다", async () => {
    const id = await authUser();
    assert.equal((await call(id, "me")).member, null);
    await fails(call(id, "friends"), "not_registered");
  });

  test("가입하면 닉네임이 저장되고 위치 공유는 동의하지 않은 상태다", async () => {
    const me = await call(await member("  위스키네 "), "me");
    assert.equal(me.member.nickname, "위스키네");
    assert.equal(me.location_consent, false);
    assert.equal(me.share, null);
    assert.deepEqual(me.dogs, []);
    assert.match(me.member.created_at, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/);
  });

  test("필수 동의, 약관 버전, 닉네임, 중복 가입을 확인한다", async () => {
    const id = await authUser();
    const p = await call(id, "current_policies");
    const ok = { p_nickname: "보리네", p_terms: p.terms, p_privacy: p.privacy, p_over_14: true };
    await fails(call(id, "register", { ...ok, p_over_14: false }), "consent_required");
    await fails(call(id, "register", { ...ok, p_terms: null }), "consent_required");
    await fails(call(id, "register", { ...ok, p_terms: "옛 버전" }), "policy_outdated");
    await fails(call(id, "register", { ...ok, p_nickname: "  " }), "nickname_invalid");
    await fails(call(id, "register", { ...ok, p_nickname: "가".repeat(21) }), "nickname_invalid");
    await call(id, "register", ok);
    await fails(call(id, "register", ok), "already_registered");
  });

  test("닉네임을 바꾼다", async () => {
    const id = await member();
    assert.equal((await call(id, "update_nickname", { p_nickname: "콩이네" })).member.nickname, "콩이네");
    await fails(call(id, "update_nickname", { p_nickname: "" }), "nickname_invalid");
    await fails(call(id, "update_nickname", { p_nickname: "\u200b\u202e\n" }), "nickname_invalid");
    assert.equal((await call(id, "update_nickname", { p_nickname: "\u202e콩이\u200b네 👨‍👩‍👧" })).member.nickname, "콩이네 👨‍👩‍👧");
  });

  test("강아지를 저장하고 고치고 지운다", async () => {
    const id = await member();
    const d = dog();
    assert.deepEqual(await call(id, "save_dog", { p_dog: d }), d);
    await call(id, "save_dog", { p_dog: { ...d, name: "콩이" } });
    assert.deepEqual((await call(id, "me")).dogs, [{ ...d, name: "콩이" }]);
    await call(id, "delete_dog", { p_dog: d.id });
    assert.deepEqual((await call(id, "me")).dogs, []);
    await fails(call(id, "delete_dog", { p_dog: d.id }), "not_found");
  });

  test("강아지 개월 수는 저장한 뒤 지난 달만큼 늘어난다", async () => {
    const id = await member();
    const d = dog({ age_months: 5 });
    await call(id, "save_dog", { p_dog: d });
    await sql("update app.dogs set saved_at = now() - interval '3 months 2 days' where id = $1", [d.id]);
    assert.equal((await call(id, "me")).dogs[0].age_months, 8);
  });

  test("잘못된 강아지 정보와 11번째 강아지를 거절한다", async () => {
    const id = await member();
    for (const bad of [{ id: "x" }, { name: "" }, { name: null }, { age_months: -1 }, { age_months: 361 }, { age_months: "많음" },
      { breed: "가".repeat(41) }, { outfit: [] }, { outfit: { a: "가".repeat(3000) } }]) {
      await fails(call(id, "save_dog", { p_dog: dog(bad) }), "dog_invalid");
    }
    for (let i = 0; i < 10; i++) await call(id, "save_dog", { p_dog: dog() });
    await fails(call(id, "save_dog", { p_dog: dog() }), "dog_limit");
  });

  test("남의 강아지는 고치거나 지울 수 없다", async () => {
    const [a, b] = [await member(), await member()];
    const d = dog();
    await call(a, "save_dog", { p_dog: d });
    await fails(call(b, "save_dog", { p_dog: { ...d, name: "가로채기" } }), "dog_invalid");
    await fails(call(b, "delete_dog", { p_dog: d.id }), "not_found");
    assert.equal((await call(a, "me")).dogs[0].name, "위스키");
  });
});

describe("친구", () => {
  test("초대를 수락하면 양쪽 친구 목록에 서로 보인다", async () => {
    const [a, b] = [await member("위스키네"), await member("보리네")];
    const d = dog();
    await call(a, "save_dog", { p_dog: d });
    const invite = await call(a, "create_invite", { p_kind: "link" });
    const preview = await call(b, "preview_invite", { p_token: invite.token });
    assert.deepEqual(preview, { nickname: "위스키네", dogs: [d], expires_at: invite.expires_at });
    const friend = await call(b, "accept_invite", { p_token: invite.token });
    assert.equal(friend.id, a);
    assert.equal(friend.share, null);
    assert.deepEqual(friend.dogs, [d]);
    assert.deepEqual((await call(a, "friends")).map((f) => f.nickname), ["보리네"]);
    assert.deepEqual(await call(b, "friends"), [friend]);
  });

  test("초대는 QR 10분, 링크 24시간 동안 유효하다", async () => {
    const a = await member();
    for (const [kind, minutes] of [["qr", 10], ["link", 1440]]) {
      const i = await call(a, "create_invite", { p_kind: kind });
      assert.ok(Math.abs(new Date(i.expires_at) - Date.now() - minutes * 60000) < 5000);
    }
    await fails(call(a, "create_invite", { p_kind: "public" }), "mode_invalid");
  });

  test("만료됐거나 취소했거나 없는 초대는 쓸 수 없다", async () => {
    const [a, b] = [await member(), await member()];
    const one = await call(a, "create_invite", { p_kind: "qr" });
    await sql("update app.invites set expires_at = now() where inviter = $1", [a]);
    await fails(call(b, "accept_invite", { p_token: one.token }), "invite_invalid");
    const two = await call(a, "create_invite", { p_kind: "qr" });
    await call(a, "cancel_invites");
    await fails(call(b, "preview_invite", { p_token: two.token }), "invite_invalid");
    await fails(call(b, "accept_invite", { p_token: two.token }), "invite_invalid");
    await fails(call(b, "accept_invite", { p_token: "없는 토큰" }), "invite_invalid");
    assert.deepEqual(await call(a, "friends"), []);
  });

  test("같은 초대를 동시에 여럿이 수락해도 한 명만 친구가 된다", async () => {
    const a = await member();
    const others = await Promise.all([1, 2, 3, 4, 5].map(() => member()));
    const { token } = await call(a, "create_invite", { p_kind: "link" });
    const results = await Promise.allSettled(others.map((o) => call(o, "accept_invite", { p_token: token })));
    assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
    assert.equal((await call(a, "friends")).length, 1);
  });

  test("내 초대는 내가 수락할 수 없고 초대는 소모되지 않는다", async () => {
    const [a, b] = [await member(), await member()];
    const { token } = await call(a, "create_invite", { p_kind: "qr" });
    await fails(call(a, "accept_invite", { p_token: token }), "invite_own");
    await call(b, "accept_invite", { p_token: token });
  });

  test("이미 친구면 다시 수락해도 그대로 친구다", async () => {
    const [a, b] = await friends();
    assert.equal((await befriend(a, b)).id, a);
    assert.equal((await call(a, "friends")).length, 1);
  });

  test("살아 있는 초대는 20개까지다", async () => {
    const a = await member();
    for (let i = 0; i < 20; i++) await call(a, "create_invite", { p_kind: "link" });
    await fails(call(a, "create_invite", { p_kind: "link" }), "invite_limit");
  });

  test("초대 토큰의 원문은 서버에 남지 않는다", async () => {
    const a = await member();
    const { token } = await call(a, "create_invite", { p_kind: "link" });
    const rows = await sql("select i::text t from app.invites i where inviter = $1", [a]);
    assert.ok(!rows[0].t.includes(token));
  });

  test("차단하면 친구가 끊기고, 차단당한 쪽은 초대 오류로만 보인다", async () => {
    const [a, b] = await friends();
    await call(a, "block_member", { p_member: b });
    assert.deepEqual(await call(a, "friends"), []);
    assert.deepEqual(await call(b, "friends"), []);
    assert.deepEqual((await call(a, "blocked_members")).map((m) => m.nickname), ["보리네"]);
    assert.deepEqual(await call(b, "blocked_members"), []);
    await fails(befriend(a, b), "invite_invalid");
    await fails(befriend(b, a), "invite_invalid");
    await call(a, "unblock_member", { p_member: b });
    assert.deepEqual(await call(a, "friends"), []);
    await befriend(a, b);
  });

  test("없는 사람이나 나를 차단·신고할 수 없다", async () => {
    const a = await member();
    await fails(call(a, "block_member", { p_member: a }), "not_found");
    await fails(call(a, "block_member", { p_member: randomUUID() }), "not_found");
    await fails(call(a, "remove_friend", { p_member: randomUUID() }), "not_found");
    await fails(call(a, "report_member", { p_member: a, p_reason: "other" }), "not_found");
  });

  test("신고를 남긴다", async () => {
    const [a, b] = await friends();
    await fails(call(a, "report_member", { p_member: b, p_reason: "그냥" }), "reason_invalid");
    await call(a, "report_member", { p_member: b, p_reason: "harassment", p_detail: "내용" });
    const rows = await sql("select reason, detail, reported_nickname from app.reports where reporter = $1", [a]);
    assert.deepEqual(rows, [{ reason: "harassment", detail: "내용", reported_nickname: "보리네" }]);
  });
});

describe("위치 공유", () => {
  test("동의하기 전에는 공유를 켤 수 없다", async () => {
    const [a, b] = [await member(), await member()];
    await befriend(a, b);
    await fails(start(a, [b]), "location_consent_required");
    assert.equal((await agreeLocation(a)).location_consent, true);
    await start(a, [b]);
  });

  test("약관이 바뀌면 다시 동의해야 한다", async () => {
    const [a, b] = await friends();
    await sql("update app.consents set version = '옛 버전' where member_id = $1 and kind = 'location'", [a]);
    assert.equal((await call(a, "me")).location_consent, false);
    await fails(start(a, [b]), "location_consent_required");
  });

  test("고른 친구에게만 보인다", async () => {
    const [a, b] = await friends();
    const c = await member("고르지 않은 친구");
    const stranger = await member("모르는 사람");
    await befriend(a, c);
    const share = await start(a, [b]);
    assert.deepEqual(share.viewers, [b]);
    const p = spot();
    await signal(a, share, p);
    const [seen, ...rest] = await see(b);
    assert.equal(rest.length, 0);
    assert.equal(seen.friend_id, a);
    assert.equal(seen.position.lat, p.lat);
    assert.equal(seen.position.lng, p.lng);
    assert.deepEqual(await see(c), []);
    assert.deepEqual(await see(stranger), []);
    assert.deepEqual(await see(a), []);
    assert.equal((await call(b, "friends"))[0].share.id, share.id);
    assert.equal((await call(c, "friends"))[0].share, null);
    assert.equal((await call(a, "me")).share.id, share.id);
  });

  test("친구가 아닌 사람, 빈 목록, 모르는 종류로는 켤 수 없다", async () => {
    const [a, b] = await friends();
    const stranger = await member();
    await fails(start(a, [b, stranger]), "viewers_invalid");
    await fails(start(a, []), "viewers_invalid");
    await fails(start(a, null), "viewers_invalid");
    await fails(start(a, [a]), "viewers_invalid");
    await fails(start(a, [b], "forever"), "mode_invalid");
    assert.equal((await call(a, "me")).share, null);
  });

  test("이번 산책은 최대 6시간, 시간 선택은 1시간이다", async () => {
    const [a, b] = await friends();
    for (const [mode, hours] of [["walk", 6], ["hour", 1]]) {
      const s = await start(a, [b], mode);
      assert.ok(Math.abs(new Date(s.expires_at) - Date.now() - hours * 3600000) < 5000);
    }
  });

  test("다시 켜면 앞선 공유는 끝난다", async () => {
    const [a, b] = await friends();
    const c = await member();
    await befriend(a, c);
    const first = await start(a, [b]);
    await signal(a, first, spot());
    const second = await start(a, [c]);
    assert.deepEqual(await see(b), []);
    await fails(signal(a, first, spot()), "share_ended");
    await signal(a, second, spot());
    assert.equal((await see(c)).length, 1);
  });

  test("동시에 두 번 켜도 켜진 공유는 하나다", async () => {
    const [a, b] = await friends();
    await Promise.all([start(a, [b]), start(a, [b]), start(a, [b])]);
    const [{ n }] = await sql("select count(*)::int n from app.shares where owner = $1 and ended_at is null", [a]);
    assert.equal(n, 1);
  });

  test("친구 둘이 동시에 서로에게 공유를 켜도 둘 다 켜진다", async () => {
    const [a, b] = await friends();
    await agreeLocation(b);
    for (let i = 0; i < 15; i++) await Promise.all([start(a, [b]), start(b, [a])]);
    assert.ok((await call(a, "me")).share && (await call(b, "me")).share);
  });

  test("공유를 켜는 도중에 끊긴 친구는 볼 사람으로 남지 않는다", async () => {
    const [a, b] = await friends();
    const c = await member();
    await befriend(a, c);
    // 끊기가 아직 저장되기 전에 공유를 켠다.
    const client = await pool.connect();
    try {
      await client.query("begin");
      await client.query("delete from app.friendships where $1::uuid in (a, b) and $2::uuid in (a, b)", [a, b]);
      const starting = start(a, [b, c]).then(() => "켜짐", (e) => e.message);
      await new Promise((r) => setTimeout(r, 200));
      await client.query("commit");
      assert.equal(await starting, "viewers_invalid");
    } finally {
      client.release();
    }
  });

  test("현재 좌표는 백업과 변경 기록에 남지 않는 표에 둔다", async () => {
    assert.deepEqual(await sql("select relpersistence p from pg_class where oid = 'app.positions'::regclass"), [{ p: "u" }]);
  });

  test("끄면 바로 안 보이고 좌표가 지워진다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot());
    await call(a, "stop_share");
    assert.deepEqual(await see(b), []);
    assert.deepEqual(await sql("select * from app.positions where share_id = $1", [s.id]), []);
    await fails(signal(a, s, spot()), "share_ended");
    await call(a, "stop_share");
  });

  test("시간이 지나면 정리 작업이 돌기 전에도 보이지 않는다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b], "hour");
    await signal(a, s, spot());
    await sql("update app.shares set expires_at = now() where id = $1", [s.id]);
    assert.deepEqual(await see(b), []);
    assert.equal((await call(b, "friends"))[0].share, null);
    await fails(signal(a, s, spot()), "share_ended");
  });

  test("10분 동안 신호가 없으면 끝나고, 늦은 신호로 되살아나지 않는다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot());
    await sql("update app.shares set last_signal_at = now() - interval '9 minutes' where id = $1", [s.id]);
    assert.equal((await see(b)).length, 1);
    await sql("update app.shares set last_signal_at = now() - interval '10 minutes' where id = $1", [s.id]);
    assert.deepEqual(await see(b), []);
    await fails(signal(a, s, spot()), "share_ended");
    assert.equal((await call(a, "me")).share, null);
  });

  test("집 근처 신호는 직전 좌표를 지우고 공유는 유지한다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot());
    await signal(a, s, null);
    assert.equal((await see(b))[0].position, null);
    const [row] = await sql("select lat, lng, accuracy from app.positions where share_id = $1", [s.id]);
    assert.deepEqual(row, { lat: null, lng: null, accuracy: null });
    await signal(a, s, spot({ recorded_at: at(-30) }));
    assert.equal((await see(b))[0].position, null, "숨기기 전에 잰 좌표가 늦게 와도 보이면 안 됨");
    await signal(a, s, spot({ recorded_at: at(1) }));
    assert.equal((await see(b))[0].position.lat, 37.59);
  });

  test("오래된 좌표와 공유를 켜기 전 좌표는 버린다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot({ lat: 1, recorded_at: at(-3600) }));
    assert.equal((await see(b))[0].position, null);
    await signal(a, s, spot({ lat: 2, recorded_at: at(5) }));
    await signal(a, s, spot({ lat: 3, recorded_at: at(2) }));
    assert.equal((await see(b))[0].position.lat, 2);
  });

  test("잘못된 좌표를 거절한다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    for (const bad of [{ lat: 91 }, { lng: -181 }, { lat: "NaN" }, { lat: null }, { accuracy: -1 }, { recorded_at: "어제" },
      { recorded_at: null }, { recorded_at: at(300) }]) {
      await fails(signal(a, s, spot(bad)), "position_invalid");
    }
  });

  test("정확도는 null이거나 없어도 된다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot({ accuracy: null }));
    assert.equal((await see(b))[0].position.accuracy, null);
    await signal(a, s, spot({ lat: 1, accuracy: undefined }));
    assert.equal((await see(b))[0].position.lat, 1);
  });

  test("남의 공유에 좌표를 보낼 수 없다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await fails(signal(b, s, spot()), "share_ended");
  });

  for (const [name, act] of [
    ["보는 사람이 차단하면", (a, b) => call(b, "block_member", { p_member: a })],
    ["공유한 사람이 차단하면", (a, b) => call(a, "block_member", { p_member: b })],
    ["친구를 끊으면", (a, b) => call(a, "remove_friend", { p_member: b })],
    ["보는 사람이 탈퇴하면", (a, b) => call(b, "delete_my_account")],
  ]) {
    test(`${name} 그 사람만 빠지고, 볼 사람이 없으면 공유가 끝난다`, async () => {
      const [a, b] = await friends();
      const c = await member();
      await befriend(a, c);
      const s = await start(a, [b, c]);
      await signal(a, s, spot());
      await act(a, b);
      assert.equal((await see(c)).length, 1);
      assert.deepEqual((await call(a, "me")).share.viewers, [c]);
      await call(a, "remove_friend", { p_member: c });
      await fails(signal(a, s, spot()), "share_ended");
      assert.deepEqual(await sql("select * from app.positions where share_id = $1", [s.id]), []);
    });
  }

  test("친구를 끊었다 다시 맺어도 전에 켠 공유는 보이지 않는다", async () => {
    const [a, b] = await friends();
    const c = await member();
    await befriend(a, c);
    const s = await start(a, [b, c]);
    await signal(a, s, spot());
    await call(b, "remove_friend", { p_member: a });
    await befriend(a, b);
    assert.deepEqual(await see(b), []);
  });
});

describe("열람 기록", () => {
  test("좌표를 받은 사람과 횟수를 공유한 사람만 본다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await see(b);
    assert.deepEqual(await views(a), [], "좌표를 받지 않았으면 기록하지 않음");
    await signal(a, s, spot());
    await call(b, "friends");
    assert.deepEqual(await views(a), []);
    await see(b);
    await see(b);
    const [v] = await views(a);
    assert.equal(v.viewer_id, b);
    assert.equal(v.nickname, "보리네");
    assert.equal(v.share_id, s.id);
    assert.equal(v.purpose, "friend_map");
    assert.equal(v.count, 2);
    assert.deepEqual(await views(b), []);
    const cols = await sql("select column_name c from information_schema.columns where table_schema = 'app' and table_name = 'view_log'");
    assert.ok(!cols.some(({ c }) => /lat|lng/.test(c)));
  });

  test("같은 1분 안의 열람은 한 줄에 횟수로 모은다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot());
    for (let i = 0; i < 5; i++) await see(b);
    await sql("update app.view_log set minute = minute - interval '5 minutes', first_at = first_at - interval '5 minutes', last_at = last_at - interval '5 minutes' where share_id = $1", [s.id]);
    for (let i = 0; i < 5; i++) await see(b);
    const [{ n, total }] = await sql("select count(*)::int n, sum(count)::int total from app.view_log where share_id = $1", [s.id]);
    assert.equal(total, 10);
    assert.ok(n >= 2 && n <= 4, "시험 도중 분이 바뀌면 한 줄씩 늘 수 있음");
    const [v] = await views(a);
    assert.equal(v.count, 10);
    assert.ok(new Date(v.last_viewed_at) - new Date(v.first_viewed_at) >= 299000);
  });

  test("본 사람이 탈퇴해도 내 열람 기록은 남는다", async () => {
    const [a, b] = await friends();
    await signal(a, await start(a, [b]), spot());
    await see(b);
    await call(b, "delete_my_account");
    assert.equal((await views(a))[0].nickname, "보리네");
  });

  test("동의를 철회하면 공유가 끝나고 위치와 열람 기록이 지워진다", async () => {
    const [a, b] = await friends();
    await signal(a, await start(a, [b]), spot());
    await see(b);
    const me = await call(a, "set_location_consent", { p_agreed: false });
    assert.equal(me.location_consent, false);
    assert.equal(me.share, null);
    assert.deepEqual(await see(b), []);
    assert.deepEqual(await views(a), []);
    await fails(start(a, [b]), "location_consent_required");
  });

  test("위치 동의는 두 가지를 현재 버전으로 모두 받아야 한다", async () => {
    const a = await member();
    const p = await call(a, "current_policies");
    await fails(call(a, "set_location_consent", { p_agreed: true, p_location: p.location }), "consent_required");
    await fails(call(a, "set_location_consent", { p_agreed: true, p_location: p.location, p_location_notice: "옛" }), "policy_outdated");
  });
});

describe("요청 속도 제한", () => {
  const flood = async (n, run) => {
    for (let i = 0; i < n; i++) await run();
  };

  test("친구 위치는 1분에 30번까지 볼 수 있고, 시간이 지나면 풀린다", async () => {
    const [a, b] = await friends();
    await signal(a, await start(a, [b]), spot());
    await flood(30, () => see(b));
    await fails(see(b), "too_many_requests");
    assert.equal((await views(a))[0].count, 30, "막힌 요청은 좌표도 기록도 없음");
    assert.deepEqual(await see(a), [], "다른 사람에게는 영향이 없음");
    await sql("update app.rates set window_start = now() - interval '1 minute' where member_id = $1", [b]);
    assert.equal((await see(b)).length, 1);
  });

  test("위치 신호는 1분에 60번까지다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await flood(60, () => signal(a, s, null));
    await fails(signal(a, s, null), "too_many_requests");
    await call(a, "stop_share");
  });

  test("초대는 1시간에 60개, 신고는 하루에 20건까지다", async () => {
    const [a, b] = await friends();
    await flood(59, async () => {
      await call(a, "create_invite", { p_kind: "qr" });
      await call(a, "cancel_invites");
    });
    await fails(call(a, "create_invite", { p_kind: "qr" }), "too_many_requests");
    const report = () => call(a, "report_member", { p_member: b, p_reason: "other" });
    await flood(20, report);
    await fails(report(), "too_many_requests");
  });

  test("지난 속도 기록은 정리 작업이 지운다", async () => {
    const a = await member();
    await see(a);
    await sql("update app.rates set window_start = now() - interval '2 days' where member_id = $1", [a]);
    await sql("select app.sweep()");
    assert.deepEqual(await sql("select 1 from app.rates where member_id = $1", [a]), []);
  });
});

describe("정리와 탈퇴", () => {
  test("정리 작업이 끝난 공유의 좌표, 지난 초대, 6개월 지난 기록을 지운다", async () => {
    const [a, b] = await friends();
    const s = await start(a, [b]);
    await signal(a, s, spot());
    await see(b);
    await sql("update app.shares set expires_at = now() - interval '1 minute' where id = $1", [s.id]);
    await call(a, "create_invite", { p_kind: "qr" });
    await sql("update app.invites set expires_at = now() - interval '1 minute' where inviter = $1", [a]);
    await sql("select app.sweep()");
    const [row] = await sql("select end_reason, ended_at = expires_at as on_time from app.shares where id = $1", [s.id]);
    assert.deepEqual(row, { end_reason: "expired", on_time: true });
    assert.deepEqual(await sql("select 1 from app.positions where share_id = $1", [s.id]), []);
    assert.deepEqual(await sql("select 1 from app.invites where inviter = $1", [a]), []);
    assert.equal((await views(a)).length, 1);
    await sql("update app.shares set ended_at = now() - interval '6 months 1 day' where id = $1", [s.id]);
    await sql("select app.sweep()");
    assert.deepEqual(await views(a), []);
  });

  test("정리 작업이 1분마다 예약되어 있다", async () => {
    const jobs = await sql("select schedule from cron.job where command like '%app.sweep()%' and active");
    assert.deepEqual(jobs, [{ schedule: "* * * * *" }]);
  });

  test("정리 작업의 실행 기록은 7일만 남긴다", async () => {
    await sql(`insert into cron.job_run_details (jobid, runid, command, status, start_time, end_time)
      values (0, -1, '시험', 'succeeded', now() - interval '8 days', now() - interval '8 days'),
             (0, -2, '시험', 'succeeded', now(), now()) on conflict do nothing`);
    await sql("select app.sweep()");
    assert.deepEqual(await sql("select runid::int from cron.job_run_details where command = '시험'"), [{ runid: -2 }]);
  });

  test("내 정보를 한 번에 내보내고 남의 좌표는 넣지 않는다", async () => {
    const [a, b] = await friends();
    const d = dog();
    await call(a, "save_dog", { p_dog: d });
    const s = await start(a, [b]);
    await signal(a, s, spot());
    await see(b);
    const out = await call(a, "export_my_data");
    assert.equal(out.member.nickname, "위스키네");
    assert.deepEqual(out.dogs, [d]);
    assert.deepEqual(out.consents.map((c) => c.kind).sort(), ["location", "location_notice", "over_14", "privacy", "terms"]);
    assert.deepEqual(out.friends.map((f) => f.nickname), ["보리네"]);
    assert.equal(out.shares[0].id, s.id);
    assert.equal(out.current_position.lat, 37.59);
    assert.equal(out.location_views[0].nickname, "보리네");
    assert.equal((await call(b, "export_my_data")).current_position, null);
    assert.equal((await call(await authUser(), "export_my_data")).member, null);
  });

  test("탈퇴하면 로그인 계정까지 모두 지워진다", async () => {
    const [a, b] = await friends();
    await call(a, "save_dog", { p_dog: dog() });
    await signal(a, await start(a, [b]), spot());
    await see(b);
    await call(b, "report_member", { p_member: a, p_reason: "other" });
    await call(a, "delete_my_account");
    assert.deepEqual(await sql("select 1 from auth.users where id = $1", [a]), []);
    for (const [table, column] of [["members", "id"], ["consents", "member_id"], ["dogs", "member_id"], ["invites", "inviter"], ["shares", "owner"]]) {
      assert.deepEqual(await sql(`select 1 from app.${table} where ${column} = $1`, [a]), [], table);
    }
    assert.deepEqual(await call(b, "friends"), []);
    assert.deepEqual(await see(b), []);
    await fails(call(a, "friends"), "not_registered");
    const p = await call(b, "current_policies");
    await fails(call(a, "register", { p_nickname: "부활", p_terms: p.terms, p_privacy: p.privacy, p_over_14: true }), "not_registered");
  });
});
