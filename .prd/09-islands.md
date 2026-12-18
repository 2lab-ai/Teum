# 09 · 녹음 중인 iPhone과 화면 상단의 데스크톱 앱

Status: in-progress

[제품](01-spec.md) · [구조](02-architecture.md) · [동기화](03-backup-contract.md) · [검증](04-verification.md) · [모바일](08-mobile.md) · **아일랜드**

## iPhone에서 다른 앱을 쓰며 녹음을 끝낸다

빠른 메모와 편집기에서 녹음이 시작되면 현재 녹음 ID로 Live Activity를 시작한다. 잠금 화면과 지원 기기의 다이내믹 아일랜드에 경과 시간과 상태를 표시한다. 접힌 화면과 최소 표시는 작은 아이콘과 시간 등으로 압축하고 확장 화면에 동작을 둔다. [홈 화면 위젯 묶음](../ios/Widget/WidgetBundle.swift)에 `RecordingLiveActivity`를 등록한다.

| 조작 또는 사건 | 표시와 결과 |
|---|---|
| 마이크 사용을 허용하고 녹음 시작 | 녹음 중 표시와 시계가 시작된다. 거절되면 활성 녹음으로 표시하지 않는다. |
| 일시 정지 | 시간 표시를 멈춘다. 재개하면 실제 녹음 상태를 따른다. |
| 정지·저장을 누름 | 현재 녹음의 종료 절차를 한 번 호출한다. 이전 녹음 ID와 중복 누름은 무시한다. |
| 저장 처리 | 저장 중 표시 뒤 성공·미저장·실패를 구별한다. 화면에서 성공을 본 뒤 실제 메모와 재생을 확인한다. |
| 빠른 메모 선택 | `teum://quicknote`로 앱의 입력 경로를 연다. |
| Live Activity를 사용할 수 없는 경우 | 앱 내부 녹음과 정지 경로를 유지한다. |

녹음 생명주기는 `ios/App/Views/Notes/Quick/Components/RecordingIsland.swift`, 상태 모델과 `StopRecordingIntent`는 `RecordingActivityAttributes.swift`, 잠금 화면과 Dynamic Island 구성은 `ios/Widget/RecordingLiveActivity.swift`에서 확인한다. 앱·확장 양쪽에 의도가 등록됐는지 `make verify-packages`로 검사한다.

## macOS와 Linux에서 같은 패널을 사용한다

두 운영체제에서 [패널의 모양과 전환](../desktop/ui/app.js), [화면 구성](../desktop/ui/index.html), [스타일](../desktop/ui/style.css)을 공유한다. 화면 상단 중앙에 검은 패널을 두고, 패널을 펼치면 메모·녹음·검색·날짜 화면을 표시한다. 디자인 참조와 라이선스는 [NOTICE](../desktop/NOTICE)에 있다.

- 접힌 폭은 기본 240에 노치 너비를 더한다. 높이는 38과 상단 안전 영역 중 큰 값이다. 펼칠 때 창은 최대 662 × 460이며 화면 크기로 제한한다. 상단 곡선은 6에서 19, 아래쪽은 14에서 24로 변한다.
- 300ms 머물거나 클릭하면 열린다. 클릭해 고정하지 않았고 입력 중이 아니면 벗어난 뒤 500ms에 접는다. 전체 전환은 열기 225ms, 닫기 175ms다. 모션 줄이기 설정을 따른다. Esc와 접기 동작을 제공한다.
- 같은 `desktop/ui/index.html`, `style.css`, `app.js`를 두 앱에 넣는다. 메모 작성·편집, 달력, 검색, 휴지통, D-Day, 녹음·재생과 GitHub 기기 연결을 같은 화면에서 처리한다. 모바일에서 보낸 연결 파일은 설정에서 불러온다.
- 접힌 패널의 마이크를 눌러 녹음한다. 펼친 패널에서도 같은 녹음 상태를 보여 준다. 정지해 저장한 뒤 macOS는 [Apple Speech](../desktop/mac/LocalTranscriber.swift), Linux는 [한국어 Vosk 모델](../desktop/linux/audio.py)로 전사를 시도한다. 모델이 없거나 소리를 인식할 수 없을 때도 저장한 오디오를 다시 재생할 수 있어야 한다.
- 메모 편집기에서 이미지 복사와 일정 파일 만들기를 제공한다. [캘린더로 내보내는 정보](05-notes.md)를 확인한다. GitHub에 연결한 뒤 패널이 열린 동안에는 약 10초마다 [원격 변경](03-backup-contract.md)을 확인한다.
- macOS는 AppKit 패널과 WKWebView를, Linux는 GTK 3과 WebKitGTK 4.1을 사용한다. Wayland에서 Layer Shell을 지원하지 않으면 창 위치는 창 관리자가 결정한다. 실제 글꼴과 음성 코덱도 호스트에 따라 다르다.
- `desktop/engine/src/main.rs`가 로컬 파일을 잠그고 저장·검색한다. `sync.rs`는 GitHub 통신을 맡는다. 기기 연결 후 화면에 토큰과 복구 문구를 돌려주지 않는다. 데스크톱에서도 이미지를 붙여 넣고, 사진만 저장하고, 첨부를 확대하거나 삭제할 수 있다. 녹음은 지원하는 첫 트랙을 재생한다. 복수 녹음 편집과 음성 알람은 모바일에서 한다.

같은 파일을 패키징했는지와 각 창에서 같은 모양으로 보이는지는 별도 판정한다. 두 화면에서 짧은 메모, 긴 한글, 줄바꿈, 녹음, 키보드 이동, 펼침 중 화면 전환을 확인하고, 다른 화면 해상도와 노치 유무에 따라 클릭 영역이 잘리지 않는지 확인한다.
