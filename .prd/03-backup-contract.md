# 03 · 내 기기끼리 GitHub로 메모 동기화하기

Status: in-progress

[제품](01-spec.md) · [구조](02-architecture.md) · **백업** · [검증](04-verification.md) · [메모](05-notes.md) · [위젯](06-widgets.md) · [알람](07-talk-alarm.md) · [모바일](08-mobile.md) · [아일랜드](09-islands.md)

**기준은 같은 소유자의 같은 비공개 저장소다.** iPhone에 A, Android에 B만 있을 때 두 기기를 연결하고 동기화를 마치면 양쪽 모두 A와 B를 갖는다. 첫 연결에서 빠진 항목을 삭제로 해석하지 않는다. 다른 계정이나 Teum 외 앱의 저장소를 자동으로 합치지 않는다.

## 연결과 해제

1. iOS, Android 또는 데스크톱에서 [GitHub 가입과 토큰 발급](11-release-contract.md)을 안내한다. 계정이 있으면 가입을 건너뛴다. 토큰을 붙여 넣어 계정과 저장소를 확인한다. 검색 오류와 빈 목록을 구별한다. 스토어 배포본과 공개 빌드 모두 무료다. 앱은 계정 소유의 비공개 `mono-backup-*` 저장소를 찾아 선택하거나 새 백업을 만든다. 기존 저장소는 복구 문구로 열고, 새 저장소는 생성한 20단어를 따로 보관한다. 읽기·쓰기 권한이 필요하며 새로 만들 때는 생성 권한도 필요하다.
2. 연결된 모바일에서 기기 연결 파일을 만들고 다른 **본인 기기**의 Teum에서 `.teum-link` 파일과 따로 표시된 26자 코드를 입력한다. macOS와 Linux에서도 받을 수 있다. 같은 GitHub 토큰과 복구 문구를 다시 입력할 필요가 없다. 새 설치마다 한 번 승인한다. 계정을 알 수 없는 새 기기에 대한 무인 인증은 제공하지 않는다.
3. `shared/src/pair.rs`는 저장소 경로, 토큰, 복구 문구와 발급 시각을 AES-256-GCM으로 보호한다. 앱이 인식하는 유효 시간은 600초다. 파일과 코드를 함께 가진 사람이 자격 증명을 복원할 수 있다. 두 항목을 따로 전송하고 사용 직후 폐기한다. 서버가 일회성 사용을 보증하지 않는다.
4. 기기별 저장은 iOS Keychain, Android Keystore로 보호한 로컬 저장소, macOS Keychain, Linux Secret Service를 쓴다. 연결 해제는 해당 기기의 동기화를 중단한다. 다른 기기에서 토큰을 계속 쓸 수 있다. 분실·유출 시에는 GitHub에서 토큰을 폐기하고 새 연결을 구성해야 한다.

iOS에서 기존 백업을 찾는 코드는 [GitHubBackupDetector](../ios/Packages/TeumApple/Sources/TeumApple/GitHubSync/GitHubBackupDetector.swift)다. 현재 연결 경로는 `GitHubDeviceLinkView.swift`, `GitHubConnectionStore.swift`, `Pairing.kt`, `TransferDialog.kt`, `desktop/engine/src/vault.rs`에서 대조한다.

## 새 백업과 기존 백업의 토큰 발급

- 새 백업과 기존 백업은 발급 링크를 구분한다. 본인 계정의 새 비공개 저장소를 앱에서 만들려면 해당 저장소를 포함하는 접근 범위와 Contents 쓰기, 저장소 생성 권한이 필요하다. GitHub는 생성에 Repository creation 쓰기 또는 Administration 쓰기를 허용한다. URL로 미리 채울 수 있는 권한과 GitHub에서 직접 고르는 저장소 범위를 별도로 설명한다.
- 기존 백업은 대상 저장소만 선택하고 Contents 읽기·쓰기를 허용한다. 신규용 권한을 복원에 요구하지 않는다. 토큰을 바꿔도 기존 저장소의 소유자와 복구 문구를 다시 검증한다.
- 데스크톱의 검색은 읽기만 한다. 20단어를 보관했다고 확인한 다음에만 저장소를 만든다. 권한 거절, 요청 제한, 초기화 대기, 저장소가 생긴 뒤의 실패를 구분하고 로컬 기록을 보존한다. 같은 이름의 임의 저장소에 덮어쓰지 않는다.

[GitHub 토큰 템플릿](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/managing-your-personal-access-tokens#pre-filling-fine-grained-personal-access-token-details-using-url-parameters) · [신규 저장소 권한](https://docs.github.com/en/rest/repos/repos#create-a-repository-for-the-authenticated-user)

## 저장과 전송 시점

| 환경 | 동기화 시도 | 호출부 |
|---|---|---|
| iOS | 변경 대기열이 약 1.3초간 조용해지면 전송을 요청한다. 활성화 시와 전경에서 약 10초마다 확인한다. 백그라운드 요청은 5분 이후부터 OS가 실행 시점을 정한다. | [예약](../ios/Packages/TeumApple/Sources/TeumApple/GitHubSync/Queue/QueueBasedSyncScheduler.swift) |
| Android | 저장 약 1.3초 후, 전경 복귀와 네트워크 복구 시, 전경 약 10초 주기로 확인한다. 백그라운드에서는 15분 주기 작업을 요청한다. | [변경 감시](../android/src/ai/twolab/teum/TransferWatch.kt) |
| macOS · Linux | 열 때와 변경 약 1.3초 후에 시도한다. 패널을 펼치면 약 10초, 접으면 약 5분 주기로 확인한다. | [패널](../desktop/ui/app.js) · [전송](../desktop/engine/src/sync.rs) |

연결된 각 기기는 GitHub의 최신 커밋을 조건부 요청으로 확인한다. 보낼 변경이 없고 원격 커밋도 그대로면 전체 병합을 건너뛴다. 따라서 다른 기기의 표시 시점은 첫 기기의 업로드와 다음 기기의 변경 확인, 첨부 전송 시간에 달려 있다. 10초는 확인 간격이며 실시간 전달 기한을 보장하지 않는다.

기기 저장은 먼저 끝낸다. 네트워크가 불안정해도 메모를 열 수 있어야 한다. 주기는 앱이 요청하는 간격이다. OS 절전·백그라운드 제약, 인증 만료, GitHub 응답에 따라 늦어질 수 있다. 연결 완료와 첨부 복원 완료를 별도로 판정한다.

## UUID별 병합

`shared/src/sync.rs`의 `plan`은 마지막으로 양쪽이 일치한 지문, 현재 기기, 원격 기록을 비교한다. Swift의 `NoteSyncPlan`, Kotlin의 `TransferSync.kt`와 데스크톱의 `reconcile`이 같은 판정을 적용한다. 지문은 기기 내부의 변경 감지 값이다. 기기마다 같은 지문 계산식을 가져야 할 필요는 없다.

| 관찰 | 적용 | 다시 동기화한 결과 |
|---|---|---|
| 첫 연결에서 한쪽에만 존재 | 없는 쪽에 추가 | 같은 UUID 하나 |
| 한쪽만 수정 | 변경한 내용을 반영 | 같은 본문 |
| 같은 UUID를 양쪽이 다르게 수정 | 원격은 원래 UUID, 로컬은 별도 UUID에 보존 | 두 글 모두 남고 사본이 더 늘지 않음 |
| 동기화했던 글을 한쪽에서만 삭제 | 상대가 그대로일 때 삭제를 반영한다. 원격 삭제는 기기 휴지통으로 옮긴다. | 사용자가 복원하면 다시 추가 |
| 한쪽에서 삭제하고 다른 쪽에서 수정 | 수정한 글을 살린다. | 변경 보존 |
| 잘못된 복구 문구, 해석 불가, 중복 ID, 불완전한 목록 | 해당 동기화 중단 | 빈 목록으로 취급하지 않음 |
| 읽은 뒤 다른 기기가 먼저 전송 | 원격 이력을 강제로 바꾸지 않는다. 다음 시도에서 다시 읽는다. | 충돌 판정 재실행 |

변경 기준과 커밋은 `GitHubRevision.swift`, `GitHubSyncCoordinator.swift`, `TransferGit.kt`, `desktop/engine/src/sync.rs`에서 관리한다. 네트워크와 로컬 파일 시스템을 하나의 트랜잭션으로 묶지 않는다. 첨부 캐시가 남거나 반영을 다시 시도할 수 있다. 데스크톱은 동시 수정된 사진을 별도 사본에 연결한다. 처리할 수 없는 복수 녹음은 불완전한 상태로 덮어쓰지 않는다.

## 저장소의 파일과 노출 범위

복구 문구와 파일 형식은 `shared/src/backup.rs` 및 `ios/contract/vectors/backup.json`을 따른다. HMAC-SHA256을 10만 회 사용해 32바이트 키를 유도한다. 12바이트 nonce, SHA-256과 원문을 함께 암호화한 데이터, 16바이트 인증 태그를 사용한다. 키 불일치·변조·잘린 데이터는 거부한다. 파일별 형식 식별자는 기존 백업을 그대로 읽는 데 필요하다.

| 경로 | 내용 | 읽을 수 있는 범위 |
|---|---|---|
| `.2lab-backup.json` | 복구 키 확인과 저장소 식별 | 암호화 |
| `notes/YYYY/MM/<uuid>.enc` | 한 메모의 시각·본문·첨부 ID·전사문·사진 글귀 | 내용 암호화. 경로에서 월과 식별자가 보인다. |
| `audio/YYYY/MM/<noteId>/` | 녹음 원본과 녹음별 JSON | 원본은 암호화. JSON의 파일명·크기·길이 등은 보인다. 새 자동 전송에서는 별도 JSON의 전사문을 비운다. |
| `media/YYYY/MM/<hash>.<ext>` | 사진·영상 원본 | 내용 암호화. 해시·확장자가 보인다. |
| `.2lab-manifest.json`, `metadata.json` | 미디어 연결·해시·파일명과 동기화 시각·건수 | 평문. 기존 공개 주석과 Git 이력에 남은 정보는 자동으로 지워지지 않는다. |

파일 경로는 [PathBuilder](../ios/Packages/TeumApple/Sources/TeumApple/ExternalAPIs/GitHub/FileTransfer/PathBuilder.swift), 첨부 처리는 [iOS](../ios/Packages/TeumApple/Sources/TeumApple/GitHubSync/SyncAttachments.swift), [Android](../android/src/ai/twolab/teum/TransferGit.kt), [데스크톱](../desktop/engine/src/audio.rs) 구현에서 확인한다. GitHub 자동 동기화 대상은 목록에 보이는 메모와 연결된 첨부다. **알람·D-Day·기기 설정·휴지통 이력은 로컬에 둔다.** 휴지통에서 지운 글도 Git 이력이나 기존 첨부에 남을 수 있다.

## 수동 복원과 인수 조건

데이터를 전부 교체하는 수동 복원에는 로컬 전용 메모와 휴지통을 잃을 위험이 있다. 먼저 ZIP으로 내보낸다. Android의 ‘백업으로 전체 교체’는 메모 목록을 검증한 뒤 적용한다. 새 기기를 추가할 때는 위의 연결 절차로 충분하다.

| ID | 입력 | 판정 |
|---|---|---|
| B01 | 미연결 상태에서 GitHub 설정 진입 | 모든 빌드에서 결제 화면 없이 토큰 입력 및 기기 연결 경로 표시 |
| B02 | 기기마다 다른 메모를 둔 채 처음 연결 | 양쪽에 두 글이 보인다. 재시도해도 중복되지 않는다. |
| B03 | 본문은 두고 전사문과 사진 글귀만 각각 수정 후 지움 | 암호문 안에서 값이 바뀐다. 새 평문 메타데이터에 테스트 문자열이 없다. |
| B04 | 기기에 A를 두고 원격에 정상 B와 손상된 C를 둔다. | 일부만 읽고 A를 교체하지 않는다. |
| B05 | 녹음 원본 또는 메타데이터를 누락시킨다. | 복원 결과와 실제 재생 가능 여부를 별도로 확인한다. |
| B06 | Swift ↔ Kotlin에서 한글·이모지·바이너리 왕복 | 원문 일치, 키 불일치와 변조 거부 |
| B07 | 마지막 메모까지 삭제한다. | 정상적으로 확인한 0건과 조회 실패를 구분한다. |
| B08 | 다른 날 사진을 한 장씩 추가한 뒤 새 기기를 연결한다. | 모바일에서 두 사진을 모두 열 수 있다. |
| B09 | 양쪽 동시 편집과 삭제·수정 경합을 각각 만든다. | 두 사본 보존과 수정 우선 규칙이 적용된다. |

테스트용 저장소로 [기기별 검증 절차](04-verification.md)를 진행한다.

## 녹음 충돌과 저장소 변경

서로 다른 기기가 같은 녹음 메모를 수정하면 충돌 사본의 메모 ID와 녹음 ID를 각각 새로 만든다. 파일명과 오디오 JSON이 새 녹음 ID를 가리켜야 한다. 세 번째 기기에 복원해 두 글·녹음·전사문이 남고 다시 동기화해도 추가 쓰기가 없는지 검사한다. 모바일 오디오 JSON의 길이는 데스크톱에서 로컬로 보존한다. 새 저장소에 처음 보내는 녹음은 원본과 JSON을 함께 올린다. 데스크톱에서 여러 트랙이 있는 메모는 본문 편집과 첫 지원 트랙 재생을 허용하고 트랙 선택이 필요한 전사문 수정과 삭제는 모바일에서 처리한다.
