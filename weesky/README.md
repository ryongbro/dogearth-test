# 위스키 실사 모델 — DogEarth 적용 안내

DogEarth의 "내 강아지" 기본 모델(dogkit 절차 생성 모델)을 실제 위스키 3D 모델로 바꿔 주는 묶음입니다.
**앱 코드는 거의 안 건드리고 스크립트 2줄만 추가하면 됩니다.**

## 1. 파일

| 파일 | 크기 | 내용 |
|---|---|---|
| `weesky.glb` | 3.5MB | 위스키 본체 (뼈대 + 모션 15종 포함) |
| `weesky_acc.glb` | 1.0MB | 목줄·하네스·반다나·목도리 (위스키 몸에 맞춰 제작, 같은 뼈대로 움직임) |
| `weesky_press.json` | 0.1MB | 아이템 아래 털이 눌리는 변형 데이터 |
| `weesky_mask.png` | 7KB | 눈·코 색 바꾸기용 마스크 |
| `weesky-glb.js` | | 모델 로더 + 모션 상태 머신 + 꾸미기 적용 |
| `weesky-dogearth.js` | | dogkit 연결 (buildDog / animDog 를 감싸서 교체) |
| `demo.html` | | 단독 테스트 페이지 |

## 2. 넣는 방법

1. 이 폴더를 저장소에 `weesky/` 로 복사
2. `index.html` 에서 **dogkit.js 다음**에 아래 순서로 추가

```html
<!-- 이미 있으면 생략. 앱이 쓰는 three.js 와 같은 버전의 GLTFLoader (r128 기준) -->
<script src="https://cdn.jsdelivr.net/npm/three@0.128.0/examples/js/loaders/GLTFLoader.js"></script>
<script src="weesky/weesky-glb.js"></script>
<script src="weesky/weesky-dogearth.js"></script>
```

끝입니다. 기존처럼 `buildDog(p)` → `scene.add(d.g)` → 매 프레임 `animDog(d, dt, moving, time)` / `setHeading(...)` 을 호출하면
"내 강아지"만 위스키로 바뀌고 다른 개(다른 견종)는 그대로입니다.

- `buildDog` 는 기존 객체를 즉시 돌려주고, 위스키 모델은 뒤에서 로드되면 자동으로 교체됩니다 (그림자는 유지).
- `d.g` 위치 이동, `setHeading` 방향 회전은 기존 코드 그대로 동작합니다 (모델 정면 = +x).

## 3. 어떤 개를 위스키로 바꿀지

기본값은 **견종이 husky 인 개**입니다. 내 강아지만 정확히 지정하려면 스크립트 앞에 설정을 넣으세요.

```html
<script>
  window.WEESKY = {
    base: 'weesky/',                                  // 파일 폴더
    match: function (p) { return p === myDogProfile; }, // 예: 내 강아지 프로필 객체일 때만
    height: 1.3,                                      // 서 있을 때 높이 (dogkit 허스키 ≈ 1.3 에 맞춤)
    speed: function (d) { return d.speed || 1.2; }    // m/s. <1.6 걷기, <3.5 트롯, 그 이상 달리기
  };
</script>
```

`p.weesky = true` 를 넘겨도 위스키로 바뀝니다.

## 4. 꾸미기 (내 강아지 → 꾸미기 화면)

dogkit 과 **같은 `p.look` / `p.coat` 형식**을 그대로 읽습니다. 추가 작업 없음.

| look 키 | 값 | 위스키 모델에서 |
|---|---|---|
| `collar` `harness` `bandana` `scarf` | `#rrggbb` 또는 `""` | 맞춤 제작 3D 아이템, 색은 무늬·금속은 남기고 원단만 변경, 털 눌림 표현 |
| `hat` | `beanie` `cap` `santa` `antler` | 정수리에 착용 |
| `ear` | `up` `flop` `half` `bat` | 귀 모양 |
| `tail` | `level` `curl` `sickle` `up` `plume` `down` `stub` | 꼬리 모양 |
| `eye` `nose` | `#rrggbb` | 눈·코 색 |
| `p.coat` | `#rrggbb` | 털 어두운 부분 색조 |

꾸미기 화면에서 매번 `buildDog` 를 새로 부르면 그대로 반영되고,
다시 만들지 않고 바꾸려면 `d.setLook(look, coat)` 를 호출하면 됩니다.

## 5. 동작 (자동)

`animDog(d, dt, moving)` 의 `moving` 만 보고 dogkit 과 같은 규칙으로 움직입니다.

- 이동 중: 속도에 따라 걷기 / 트롯 / 달리기
- 멈춤: 대기 → **2.4초 뒤 앉기** → **14초 뒤 엎드리기** (앉고 일어나는 전환 동작 포함)
- 다시 움직이면: 일어나서 걷기

직접 동작을 시키려면 `d.weesky.play(...)` (모델 로드 후):

```js
d.weesky.play('sit')     // 'sit' | 'lie' | 'stand' : 전환 동작을 거쳐 그 자세로
d.weesky.play('wag')     // 'walk' 'trot' 'gallop' 'idle' 'alert' 'sniff' 'wag' : 반복
d.weesky.play('pee')     // 'pee' | 'poop' : 한 번 재생 후 자동으로 복귀
d.weesky.play('')        // 자동 모드로 복귀
```

## 6. 라이선스 주의

걷기·트롯·달리기·대기·앉기·엎드리기 모션은 실제 개 모션캡처
**AI4Animation (SIGGRAPH 2018) 데이터를 옮긴 것이고 CC BY-NC 4.0 (비상업)** 입니다.
테스트·개인용은 문제없지만, 앱을 유료화하거나 광고 수익을 내면 이 모션은 교체가 필요합니다.
