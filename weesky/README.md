# 위스키 실사 모델 v5 — DogEarth 적용 안내

DogEarth의 "내 강아지" 기본 모델(dogkit 절차 생성 모델)을 실제 위스키 3D 모델로 바꾸는 묶음입니다.
이번 v5에서 **걸음 동작을 상업적으로 써도 되는 것으로 전부 교체**했고, **회전·확대**와 **동작 고르기 버튼**을 붙일 수 있는 도우미를 추가했습니다.

> 이 문서는 형의 Claude에게 그대로 넘겨도 되도록 썼습니다.
> 만든 쪽은 dogearth 저장소를 직접 보지 못했습니다. 4·5번의 "어디에 붙일지"는 앱 코드를 보고 맞춰야 합니다.

## 1. 파일

| 파일 | 크기 | 내용 |
|---|---|---|
| `weesky.glb` | 4.2MB | 위스키 본체 (뼈대 + 동작 15종) |
| `weesky_acc.glb` | 1.0MB | 목줄·하네스·반다나·목도리 (같은 뼈대로 움직임) |
| `weesky_press.json` | 0.1MB | 아이템 아래 털이 눌리는 변형 데이터 |
| `weesky_mask.png` | 7KB | 눈·코 색 바꾸기용 마스크 |
| `weesky-glb.js` | | 모델 로더 + 동작 상태 머신 + 꾸미기 적용 |
| `weesky-dogearth.js` | | dogkit 연결 (`buildDog` / `animDog` 를 감싸서 교체) |
| `weesky-view.js` | | **새로 추가** — 회전·확대 카메라, 동작 버튼 줄 |
| `demo.html` | | 단독 테스트 페이지 (회전·확대·동작 버튼 포함) |
| `LICENSE-THIRD-PARTY.txt` | | 걸음 동작 원본의 저작권 표시와 MIT 라이선스 (**앱과 함께 배포해야 함**) |

## 2. 넣는 방법

1. 이 폴더를 저장소에 `weesky/` 로 복사 (이전 버전이 있으면 통째로 덮어쓰기)
2. `index.html` 에서 **dogkit.js 다음**에 아래 순서로 추가

```html
<!-- 이미 있으면 생략. 앱이 쓰는 three.js 와 같은 버전의 GLTFLoader (r128 기준) -->
<script src="https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/loaders/GLTFLoader.js"></script>
<script src="weesky/weesky-glb.js"></script>
<script src="weesky/weesky-dogearth.js"></script>
<script src="weesky/weesky-view.js"></script>   <!-- 회전·확대·동작 버튼을 쓸 때만 -->
```

기존처럼 `buildDog(p)` → `scene.add(d.g)` → 매 프레임 `animDog(d, dt, moving, time)` 을 호출하면
"내 강아지"만 위스키로 바뀌고 다른 개는 그대로입니다.

- `buildDog` 는 기존 객체를 즉시 돌려주고, 위스키 모델은 뒤에서 로드되면 자동으로 교체됩니다 (그림자는 유지).
- `d.g` 위치 이동, `setHeading` 방향 회전은 기존 코드 그대로 동작합니다 (모델 정면 = +x).

## 3. 어떤 개를 위스키로 바꿀지

기본값은 **견종이 husky 인 개**입니다. 내 강아지만 지정하려면 스크립트 앞에 설정을 넣으세요.

```html
<script>
  window.WEESKY = {
    base: 'weesky/',                                    // 파일 폴더
    match: function (p) { return p === myDogProfile; }, // 예: 내 강아지 프로필 객체일 때만
    height: 1.3,                                        // 서 있을 때 높이 (dogkit 허스키 ≈ 1.3)
    speed: function (d) { return d.speed || 1.2; }      // m/s. <1.6 걷기, <3.5 트롯, 그 이상 달리기
  };
</script>
```

`p.weesky = true` 를 넘겨도 위스키로 바뀝니다.

## 4. 회전·확대 추가하기 (새 기능)

앱에는 지금 강아지를 돌려 보거나 확대하는 기능이 없습니다. `weesky-view.js` 의 `WeeskyView.orbit` 을 쓰면
앱의 카메라 코드는 그대로 두고 그 위에 사용자의 회전·확대만 얹을 수 있습니다.

```js
// 화면을 만들 때 한 번
var view = WeeskyView.orbit({
  element: renderer.domElement,                 // 손가락이 닿는 캔버스
  camera:  camera,                              // 그 화면의 카메라
  target:  function () {                        // 바라볼 지점 = 강아지 몸통 가운데
    return myDog.g.position.clone().setY(myDog.g.position.y + 0.65);
  }
});

// 매 프레임: 앱이 카메라 위치를 정한 다음, renderer.render(...) 바로 앞에서
view.update();
```

- 조작: 한 손가락 드래그(마우스 드래그) = 회전, 핀치·휠 = 확대, 두 손가락 드래그 = 이동, 두 번 탭 = 원위치
- 강아지는 움직이지 않고 카메라만 움직입니다. 앱이 매 프레임 카메라를 다시 놓아도, 놓지 않아도 됩니다.
- `view.enabled = false` 로 끄면 카메라가 앱에 그대로 돌아갑니다. `view.reset()` 은 원위치, `view.dispose()` 는 제거.
- 캔버스에 `touch-action: none` 을 자동으로 겁니다. 그 캔버스 위에서는 페이지 스크롤이 안 됩니다.

**붙일 곳**: "내 강아지 → 꾸미기" 미리보기처럼 강아지 한 마리를 보는 화면을 권합니다.
산책 지도 화면은 지도 드래그와 겹치므로, 그 화면에서는 만들지 않거나 `view.enabled = false` 로 두세요.

## 5. 동작 고르기 버튼 추가하기 (새 기능)

앱에는 지금 동작을 직접 고르는 기능이 없습니다. 버튼 줄을 통째로 만들어 주는 도우미가 있습니다.

```js
var bar = WeeskyView.motionBar(
  document.getElementById('dog-motions'),       // 버튼을 넣을 빈 div
  function () { return myDog; },                // buildDog() 가 돌려준 객체
  { onPick: function (id) {                     // 선택 사항
      // 걷기·트롯·달리기를 고르면 그 화면의 moving 을 켜 두면 자연스럽습니다
      previewMoving = (id === 'walk' || id === 'trot' || id === 'gallop');
  } }
);
```

- 버튼: 자동 · 대기 · 걷기 · 트롯 · 달리기 · 앉기 · 엎드리기 · 냄새 맡기 · 꼬리 흔들기 · 경계 · 소변 · 배변
- "자동"은 앱의 움직임 상태(`animDog` 의 `moving`)를 그대로 따릅니다. 소변·배변은 한 번 재생하고 자동으로 돌아갑니다.
- 가로로 스크롤되는 한 줄이고, 글꼴·글자색은 앱 것을 물려받습니다. 강조색은 `{ activeColor: '#...' }`, 버튼 목록은 `{ moves: [['sit','앉아'], ...] }` 로 바꿀 수 있습니다.
- 앱 디자인에 맞는 버튼을 직접 만들려면 도우미 없이 아래 한 줄만 호출하면 됩니다.

```js
myDog.weesky.play('sit')   // 'sit' | 'lie' | 'stand' : 전환 동작을 거쳐 그 자세로
myDog.weesky.play('wag')   // 'walk' 'trot' 'gallop' 'idle' 'alert' 'sniff' 'wag' : 반복
myDog.weesky.play('pee')   // 'pee' | 'poop' : 한 번 재생 후 자동으로 복귀
myDog.weesky.play('')      // 자동으로 복귀
```

`myDog.weesky` 는 모델 로드가 끝난 뒤에 생깁니다. 그 전에 누른 버튼은 무시됩니다.

## 6. 꾸미기

dogkit 과 **같은 `p.look` / `p.coat` 형식**을 그대로 읽습니다. 추가 작업 없음.

| look 키 | 값 | 위스키 모델에서 |
|---|---|---|
| `collar` `harness` `bandana` `scarf` | `#rrggbb` 또는 `""` | 맞춤 3D 아이템, 원단 색만 변경, 털 눌림 표현 |
| `hat` | `beanie` `cap` `santa` `antler` | 정수리에 착용 |
| `ear` | `up` `flop` `half` `bat` | 귀 모양 |
| `tail` | `level` `curl` `sickle` `up` `plume` `down` `stub` | 꼬리 모양 |
| `eye` `nose` | `#rrggbb` | 눈·코 색 |
| `p.coat` | `#rrggbb` | 털 어두운 부분 색조 |

다시 만들지 않고 바꾸려면 `d.setLook(look, coat)` 를 호출하면 됩니다.

목도리의 술 달린 끝과 반다나의 뾰족한 끝은 몸에 붙어 있지 않고 **중력 방향으로 늘어지며, 움직이면 흔들립니다**
(가슴을 뚫고 들어가지는 않고, 가슴이 받치는 자세에서는 그 위에 얹힙니다. 앞다리가 천 아래로 나오면 천이 다리 위로 밀려 올라갑니다).
`animDog` 가 매 프레임 불리기만 하면 자동으로 동작합니다.

크리스마스 아이템(`hat: 'santa' | 'antler'`, `scarf: '#c8202b' | '#1f6f43'`)은 앱의 기존 크리스마스 버튼이 쓰는 값 그대로 동작합니다.

## 7. 자동 동작

`animDog(d, dt, moving)` 의 `moving` 만 보고 움직입니다.

- 이동 중: 속도에 따라 걷기 → 트롯 → 달리기가 끊김 없이 이어짐 (1.3~2.0 걷기↔트롯, 3.0~4.0 트롯↔달리기)
- 멈춤: 대기 → 2.4초 뒤 앉기 → 14초 뒤 엎드리기 (전환 동작 포함)
- 다시 움직이면: 일어나서 걷기

## 8. 라이선스 (앱이 수익을 내므로 꼭 확인)

- **걷기·트롯·달리기**: Tencent Robotics X 의 래브라도 모션캡처 데이터(`lifelike-agility-and-play`, **MIT 라이선스**)를
  위스키 뼈대에 옮기고 허스키 보폭·속도로 조정한 것입니다. 상업적 이용이 허용됩니다.
  조건은 하나, **저작권 표시와 라이선스 문구를 함께 배포**하는 것입니다.
  → `LICENSE-THIRD-PARTY.txt` 를 저장소에 그대로 두고, 앱의 "정보 / 오픈소스 라이선스" 화면이 있으면 그 내용을 넣어 주세요.
- **앉기·일어나기·대기·경계·냄새 맡기·꼬리 흔들기·배변과 모든 전환 동작**: 직접 만든 동작입니다.
- **소변**: 이전 v2 버전에서 가져온 동작입니다. 직접 만든 것으로 기록돼 있지만, 이번에 제작 내역을 다시 확인하지는 못했습니다.
- **엎드린 자세와 냄새 맡는 자세**: 움직임은 직접 만들었지만, 자세 한 프레임씩은 이전 버전의 비상업용 모션캡처
  (AI4Animation, CC BY-NC)에서 나온 자세를 참고했습니다. 문제 될 가능성은 낮다고 보지만 법적 판단은 아닙니다.
  완전히 깨끗하게 가려면 이 두 자세를 실제 개 사진 기준으로 다시 잡으면 됩니다.
- 이전 버전(v1·v2)의 걷기·트롯·달리기는 비상업용 모션캡처에서 온 것이라 **이 버전으로 교체해야 합니다**.

## 9. 알려진 한계

- 모델 파일이 4.2MB라 첫 로드에 시간이 걸립니다. 로드 전에는 기존 dogkit 강아지가 보이다가 바뀝니다.
- "경계" 동작에서 앞발이 바닥에서 약 0.8cm, "배변"에서 최대 1.4cm 떠 있습니다.
- 달리기는 v1보다 가슴·머리의 위아래 움직임이 작습니다.
- 만든 쪽에서는 동작을 정지 화면과 수치로만 검토했습니다. 재생 화면은 위스키 주인이 휴대폰 미리보기에서 보면서 고쳐 왔습니다.
