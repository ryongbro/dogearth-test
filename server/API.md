# DogEarth 서버 API

아이폰 앱이 부르는 요청과 응답입니다. 이 문서와 동작이 다르면 버그입니다.

## 공통

- 시각은 ISO 8601 UTC입니다. 응답은 항상 초 단위까지(`2027-01-02T11:30:00Z`)라 Swift의 `.iso8601`로 바로 읽힙니다. 보낼 때는 소수점 초도 받습니다.
- 좌표는 WGS84 위도(`lat`)·경도(`lng`), id는 UUID 소문자입니다.
- 모든 기능은 `POST {SUPABASE_URL}/rest/v1/rpc/{함수 이름}` 이고 본문은 JSON 객체입니다. 인자가 없으면 `{}`를 보냅니다.
- 헤더: `apikey: {공개용 키}`, `Authorization: Bearer {access_token}`, `Content-Type: application/json`
- `me`, `current_policies`, `register`, `export_my_data`, `delete_my_account`를 뺀 모든 함수는 가입(`register`)을 마쳐야 부를 수 있습니다.
- 성공은 HTTP 200과 JSON입니다. 돌려줄 값이 없으면 `{"ok": true}`입니다.
- 테이블은 직접 읽거나 쓸 수 없습니다.

### 오류

```json
{ "code": "PT400", "message": "nickname_invalid", "details": null, "hint": "닉네임은 1~20자로 적어 주세요." }
```

앱은 **`message`로 구분**합니다. `hint`는 화면에 그대로 써도 되는 한국어 문장입니다.

| message | HTTP | 뜻 |
|---|---|---|
| `not_registered` | 403 | 로그인은 했지만 가입 전이거나 탈퇴한 계정 |
| `already_registered` | 409 | 이미 가입함 |
| `consent_required` | 400 | 필수 동의가 빠짐 |
| `policy_outdated` | 409 | 약관이 바뀜. `current_policies`를 다시 읽고 동의를 다시 받기 |
| `nickname_invalid` | 400 | 닉네임이 1~20자가 아님 |
| `dog_invalid` | 400 | 강아지 정보가 형식에 맞지 않거나 다른 회원이 쓰는 `id` |
| `dog_limit` | 409 | 강아지는 10마리까지 |
| `not_found` | 404 | 없는 대상 |
| `invite_invalid` | 404 | 없거나, 만료됐거나, 이미 쓴 초대. 차단 관계도 이 오류로 답해 차단 사실을 숨김 |
| `invite_own` | 409 | 내가 만든 초대 |
| `invite_limit` | 429 | 살아 있는 초대가 20개를 넘음 |
| `location_consent_required` | 403 | 위치 공유 동의가 없거나 옛 버전 |
| `viewers_invalid` | 400 | 볼 사람이 비었거나 50명을 넘거나 친구가 아닌 사람이 있음 |
| `mode_invalid` | 400 | 공유 종류가 `walk`, `hour`가 아니거나 초대 종류가 `qr`, `link`가 아님 |
| `share_ended` | 410 | 끝난 공유. 앱은 위치 전송을 바로 멈춤 |
| `position_invalid` | 400 | 좌표 범위나 시각이 잘못됨 |
| `too_many_requests` | 429 | 요청이 너무 잦음. 1분에 `friend_locations` 30번, `send_signal` 60번, 1시간에 `create_invite` 60번, 하루에 `report_member` 20번까지. 권장 간격을 지키면 만나지 않음 |
| `reason_invalid` | 400 | 신고 이유가 목록에 없음 |

토큰이 없거나 만료되면 HTTP 401입니다. 토큰을 새로 받고 한 번만 다시 시도합니다.

## 로그인

애플 로그인을 Supabase Auth에 넘깁니다. `supabase-swift`의 `signInWithIdToken(provider: .apple, idToken:, nonce:)`와 같습니다.

```
POST {SUPABASE_URL}/auth/v1/token?grant_type=id_token
{ "provider": "apple", "id_token": "...", "nonce": "해시하기 전 nonce" }
→ { "access_token", "refresh_token", "expires_in", "user": { "id" } }
```

갱신은 `grant_type=refresh_token`과 `{ "refresh_token": "..." }`입니다. 이메일과 이름은 요청하지 마세요. 서버가 쓰지 않습니다.

## 가입과 내 정보

### `current_policies` `{}`
```json
{ "terms": "2027-01-draft", "privacy": "2027-01-draft", "location": "2027-01-draft", "location_notice": "2027-01-draft" }
```

### `register`
```json
{ "p_nickname": "위스키네", "p_terms": "2027-01-draft", "p_privacy": "2027-01-draft", "p_over_14": true }
```
`me`와 같은 응답입니다.

### `me` `{}`
```json
{
  "member": { "id": "…", "nickname": "위스키네", "created_at": "…" },
  "location_consent": false,
  "dogs": [ Dog ],
  "share": null
}
```
가입 전이면 `member`가 `null`입니다. `share`는 지금 켜 둔 공유(Share)이고, 앱을 다시 켰을 때 이어 가는 데 씁니다.

### `update_nickname` `{ "p_nickname": "…" }` → `me`와 같은 응답

### `save_dog` `{ "p_dog": Dog }` → Dog
같은 `id`를 다시 보내면 고칩니다. `id`는 앱이 만듭니다.
```json
{ "id": "…", "name": "위스키", "breed": "corgi", "coat": "red_white", "outfit": {"collar": "navy"}, "age_months": 38 }
```
`name` 1~20자, `breed`·`coat` 40자까지의 문자열, `outfit` 2KB까지의 JSON 객체(생략하면 `{}`), `age_months` 0~360. 개월 수는 저장한 날부터 서버가 달마다 늘려서 돌려줍니다. 생일은 보내지 않습니다.

### `delete_dog` `{ "p_dog": "강아지 id" }` → ok

### `set_location_consent`
```json
{ "p_agreed": true, "p_location": "2027-01-draft", "p_location_notice": "2027-01-draft" }
```
`location`은 고른 친구에게 위치를 제공하는 동의, `location_notice`는 열람 알림을 모아서 받는 동의입니다. 처음 공유를 켤 때 따로 받습니다. `{ "p_agreed": false }`이면 철회이고, 공유를 끝내고 위치와 열람 기록을 지웁니다. 응답은 `me`와 같습니다.

### `export_my_data` `{}`
서버에 있는 내 정보 전부를 JSON 하나로 돌려줍니다. 화면에서 해석하지 말고 그대로 파일로 저장하게 하면 됩니다.

## 친구

Friend:
```json
{ "id": "…", "nickname": "보리네", "since": "…", "dogs": [ Dog ],
  "share": { "id": "…", "started_at": "…", "expires_at": "…" } }
```
`share`는 그 친구가 **지금 나에게** 공유 중일 때만 있고 아니면 `null`입니다. 좌표가 없어 열람으로 기록되지 않습니다.

| 함수 | 본문 | 응답 |
|---|---|---|
| `friends` | `{}` | `[Friend]` |
| `create_invite` | `{ "p_kind": "qr" }` 또는 `"link"` | `{ "token": "…", "kind": "qr", "expires_at": "…" }` |
| `preview_invite` | `{ "p_token": "…" }` | `{ "nickname": "…", "dogs": [Dog], "expires_at": "…" }` |
| `accept_invite` | `{ "p_token": "…" }` | Friend |
| `cancel_invites` | `{}` | ok. 살아 있는 내 초대를 모두 없앰 |
| `remove_friend` | `{ "p_member": "…" }` | ok |
| `block_member` | `{ "p_member": "…" }` | ok |
| `unblock_member` | `{ "p_member": "…" }` | ok. 친구 관계는 돌아오지 않음 |
| `blocked_members` | `{}` | `[{ "id", "nickname", "blocked_at" }]` |
| `report_member` | `{ "p_member": "…", "p_reason": "…", "p_detail": "…" }` | ok |

- 초대는 한 번만 쓸 수 있습니다. `qr`은 10분, `link`는 24시간 뒤 만료됩니다. 토큰은 만들 때 한 번만 받을 수 있습니다.
- QR 내용과 링크 주소는 앱이 `token`으로 만듭니다. 링크를 열면 `preview_invite`로 누구인지 보여 준 뒤 `accept_invite`를 부릅니다.
- 이미 친구인 사람의 초대를 수락하면 초대만 소모되고 그 친구를 돌려줍니다.
- 끊기와 차단은 양쪽의 공유를 바로 멈춥니다. 상대에게 알리지 않습니다.
- 신고 이유: `harassment`, `unwanted_tracking`, `impersonation`, `other`. `p_detail`은 생략할 수 있고 1000자까지입니다. 신고해도 자동으로 차단되지는 않으니 화면에서 함께 권합니다.

## 위치 공유

Share:
```json
{ "id": "…", "mode": "walk", "started_at": "…", "expires_at": "…", "viewers": ["친구 id"] }
```

### `start_share` `{ "p_viewers": ["친구 id"], "p_mode": "walk" }` → Share
- `hour`는 1시간, `walk`(이번 산책)는 **최대 6시간**입니다. 둘 다 산책이 끝나면 앱이 `stop_share`를 부릅니다.
- 이미 켜 둔 공유가 있으면 그것을 끝내고 새로 시작합니다.

### `send_signal` → `{ "expires_at": "…" }`
```json
{ "p_share": "…", "p_position": { "lat": 37.59, "lng": 127.02, "accuracy": 8.5, "recorded_at": "…" } }
```
- 집 200m 안에서는 `"p_position": null`로 보냅니다. 서버는 직전 좌표도 지웁니다.
- **10분 동안 신호가 없으면 공유가 끝납니다.** 움직이지 않아도 1분에 한 번은 보내 주세요. 권장 간격은 걷는 동안 10초입니다.
- `accuracy`는 `null`이거나 없어도 됩니다.
- 이미 받은 것보다 오래된 좌표는 버리고 신호로만 셉니다. 2분 넘게 미래인 시각은 `position_invalid`입니다.
- `share_ended`를 받으면 위치 전송을 멈추고 공유 상태를 끕니다.
- 집 숨김 원은 중심을 집에서 무작위로 조금 옮겨 두세요. 집이 정확히 중심이면 위치가 사라지는 지점들로 집을 짐작할 수 있습니다.

### `stop_share` `{}` → ok
내 공유를 모두 끕니다. 켜 둔 것이 없어도 성공합니다.

### `friend_locations` `{}`
```json
[ { "friend_id": "…", "share_id": "…", "expires_at": "…",
    "position": { "lat": 37.59, "lng": 127.02, "accuracy": 8.5, "recorded_at": "…" } } ]
```
- 부를 때마다 서버가 권한을 다시 확인하고, 좌표를 준 친구마다 열람 기록을 남깁니다. **친구 지도가 화면에 보일 때만** 부르고, 권장 간격은 10초입니다.
- `position`이 `null`이면 숨김 중이거나 첫 좌표 전입니다. "집 근처"라고 쓰지 말고 "잠시 숨김"처럼 표시해 주세요.
- 목록에서 빠진 친구는 공유가 끝난 것이니 지도에서 바로 지웁니다.

### `location_views` `{ "p_days": 30 }`
```json
[ { "viewer_id": "…", "nickname": "보리네", "share_id": "…", "purpose": "friend_map",
    "first_viewed_at": "…", "last_viewed_at": "…", "count": 42 } ]
```
내 위치를 본 사람을 공유 한 번마다 묶어 최근 순으로 줍니다. `p_days`는 1~180입니다. 기록은 6개월 뒤 지웁니다. 닉네임은 본 당시의 것입니다.

## 회원 탈퇴

```
POST {SUPABASE_URL}/functions/v1/delete-account
{ "apple_authorization_code": "..." }
→ { "ok": true, "apple_revoked": true }
```
탈퇴 직전에 애플 로그인을 한 번 더 받아 새 `authorizationCode`를 보냅니다. 코드가 없어도 탈퇴는 됩니다. `apple_revoked`가 `false`이면 아이폰 설정에서 Apple로 로그인 연결을 직접 끊는 방법을 안내합니다. 이 주소가 응답하지 않을 때는 `rpc/delete_my_account` `{}`를 불러도 계정이 지워집니다(애플 연결은 남음). 서버의 회원 정보, 강아지, 친구 관계, 공유, 내 위치 열람 기록이 바로 지워지며 되돌릴 수 없습니다. 친구가 받는 열람 기록에는 탈퇴한 사람이 본 당시 닉네임으로 최대 6개월 남습니다. 탈퇴 화면에 함께 안내해 주세요.

오류는 `{ "message": "unauthorized" }`(401) 또는 `{ "message": "delete_failed" }`(500)입니다.
