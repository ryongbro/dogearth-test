# DogEarth 서버

로그인, 친구 관계, 위치 공유만 담당합니다. 산책 경로, 일기, 건강 메모, 사진, 집 위치는 서버에 오지 않습니다.
앱이 부르는 형식은 [API.md](API.md)에 있습니다.

## 구조

- `supabase/migrations/…_tables.sql`: 데이터 표. 모두 `app` 스키마에 있어 앱에서 직접 닿을 수 없습니다.
- `supabase/migrations/…_functions.sql`: 앱에 여는 함수와 공유 규칙. 볼 수 있는지는 `app.visible_shares` 한 곳에서 판단합니다.
- `supabase/functions/delete-account`: 회원 탈퇴와 애플 로그인 연결 끊기.
- `supabase/config.jsonc`: 애플 로그인만 켜고 실시간 채널, 파일 저장소는 끕니다.

1분마다 도는 `app.sweep()`이 끝난 공유의 좌표, 지난 초대, 6개월 지난 열람 기록을 지웁니다. 현재 좌표를 두는 표는 백업에서 빠집니다. 이 작업이 늦어도 끝난 공유는 조회 조건에서 바로 빠집니다.

## 내 컴퓨터에서 시험

Docker와 Node 22.18 이상이 필요합니다. 계정은 필요 없습니다.

```
npm ci
export APPLE_CLIENT_ID=com.example.dogearth
npm start
npm test
```

`npm run load`는 1,000명이 동시에 위치를 나누는 부하 시험입니다. `PEOPLE=3000`처럼 인원을 바꿀 수 있습니다. Docker의 포트 연결 프로그램이 부하를 못 견뎌 `ECONNREFUSED`가 나올 수 있습니다. 그때는 `API_URL=http://<supabase_kong_dogearth 컨테이너 IP>:8000`으로 서버에 바로 연결합니다.

## 실제 서버에 올리기

Supabase 계정이 생기면 한 번만 합니다.

1. 서울 지역(ap-northeast-2)으로 프로젝트를 만듭니다.
2. `npx supabase login`, `npx supabase link --project-ref <프로젝트>`
3. `APPLE_CLIENT_ID`를 앱의 번들 ID로 두고 `npx supabase config push`, `npx supabase db push`
4. `npx supabase secrets set`으로 `APPLE_CLIENT_ID`, `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`를 넣고 `npx supabase functions deploy delete-account`
5. 앱에는 프로젝트 주소와 공개용 키(publishable key)만 넣습니다.

비밀 키와 애플 키 파일(`.p8`)은 저장소에 올리지 않습니다. 저장소가 공개되어 있습니다.

## 출시 전 확인

- `app.policies`의 약관 버전은 임시값(`2027-01-draft`)입니다. 약관이 확정되면 새 마이그레이션으로 바꿉니다. 바꾸면 위치 공유 동의를 다시 받습니다.
- 열람 기록을 6개월 보관하고 동의 철회 때 바로 지우는 것은 위치정보법 조문을 읽고 정한 값입니다. 변호사 검토가 필요합니다.
- 신고는 `app.reports`에 쌓이기만 합니다. 출시 전에 확인하고 답할 방법을 정해야 합니다.
