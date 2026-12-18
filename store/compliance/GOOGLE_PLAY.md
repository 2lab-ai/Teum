# Google Play 제출 정보 · Teum

패키지 `ai.twolab.teum`의 [매니페스트](../../android/AndroidManifest.xml)와 사용자에게 실제 제공하는 전체 빌드의 데이터 흐름을 대조한다. [심사 접근 안내](../listings/android/app-access.txt)와 [검토자 메모](../listings/android/review-notes.txt)를 함께 사용한다.

## Data safety

| 콘솔 항목 | 답변 초안 |
| --- | --- |
| Does your app collect or share any of the required user data types? | **Yes**. 본인 저장소에 보내는 정보 중 GitHub가 읽을 수 있는 값이 있다 |
| Personal info → User IDs | **Collected**, **Optional**, **App functionality**, 비일시적. 계정과 저장소 소유자 이름이 인증 및 요청 경로에 사용된다 |
| Files and docs | **Collected**, **Optional**, **App functionality**, 비일시적. 원래 파일명, 파일 경로, 해시, 형식, 크기, 길이, 시각, 연결 관계가 저장소에 남는다 |
| App activity → Other user-generated content | 설정된 이전 백업의 이미지 글귀가 평문으로 다시 전송될 수 있다. 해당 경로가 배포본에 있으면 **Collected**, **Optional**, **App functionality**, 비일시적으로 포함한다 |
| App activity → Other actions | 백업 실행 시각과 메모 건수를 활동 정보로 처리하는지 검토한다. 포함 시 **Collected**, **Optional**, **App functionality**, 비일시적이다 |
| Encrypted in transit | 직접 전송은 GitHub HTTPS다. `usesCleartextTraffic=false`와 모든 포함 SDK의 실제 전송을 확인 후 **Yes** |
| Shared | 연결 전 받는 동의가 전송 대상·종류·용도와 백그라운드 동작을 명확히 알리고 사용자가 선택하는 모든 경로를 확인한다. Google의 명시적 동의 예외를 충족하는 전송만 **Shared**에서 제외한다. 그 외 GitHub에 전달하는 위 유형은 **Shared**, **App functionality**로 신고한다 |
| 계정과 삭제 | Teum 계정 생성 없음. GitHub는 선택적인 외부 서비스다. 사용자 직접 삭제 절차는 [정책](../site/PRIVACY.md)에 있다. 운영자가 데이터 삭제 요청을 별도로 처리하지 않는다면 삭제 요청 지원 배지를 선택하지 않는다 |

- [ ] [전송 구현](../../android/src/ai/twolab/teum/TransferGit.kt)과 합성 백업에서 원문·음성·사진·영상의 암호화 범위를 확인한다. 발신·수신 기기만 해독할 수 있는 본문과 첨부에 한해 종단간 암호화 예외를 적용한다. 예외를 입증할 수 없으면 **Other user-generated content**, **Voice or sound recordings**, **Photos**, **Videos** 중 실제 전송 항목을 추가한다. 메타데이터와 예전 백업의 글귀를 제외하지 않는다.
- [ ] 앱이 저장소를 읽고 수정하므로 외부 클라우드에 직접 저장한다는 이유만으로 수집 없음에 표시하지 않는다. [연결 안내](../../android/src/ai/twolab/teum/TransferDialog.kt)에서 새 백업, 기존 백업 병합, 기기 연결을 각각 취소했을 때 전송이 시작되지 않는지 확인한다.
- [ ] 기기에서만 처리하는 음성 인식, 알람과 위젯은 별도의 수집이 아니다. 사용자가 선택한 이미지 공유와 캘린더 편집기 전송에는 사용자 직접 동작 예외를 검토한다. 외부 공개, 광고, 분석과 개인화 목적은 없다.

## Foreground service permissions

**FOREGROUND_SERVICE_MICROPHONE → Background audio access**. Play Console에서 다음 두 답변과 로그인 없이 재생되는 시연 링크를 등록한다.

### Feature description

> The user taps the microphone in Teum or opens the recording shortcut and grants microphone access. Teum records a voice note while the user switches apps or turns off the screen. The app shows an elapsed timer and posts a recording notification with a Stop and save action. Stopping releases the microphone. The recording is saved locally. On supported devices, speech recognition runs on the device.

### Impact if deferred or interrupted

> A voice note captures a specific moment. Delaying recording misses the beginning. Interrupting it when the user switches apps or locks the screen can lose the rest of the recording. This audio cannot be recovered by running a scheduled task later.

### 심사 영상과 권한 확인

[마이크 포그라운드 서비스 시연 영상](https://raw.githubusercontent.com/2lab-ai/Teum/store-media/android/microphone.mp4) · [실행 소스](https://github.com/2lab-ai/Teum/commit/43271dd44fd64cc7695df85d11d97a3afc35d099)

합성 데이터만 있는 Android 15 에뮬레이터에서 진행한 무음 화면 녹화다. 저장 뒤 앱을 재시작해 카드의 길이를 검사하고 저장 파일을 디코딩했다. 영상에 사용한 앱은 검사에 필요한 파일을 읽을 수 있도록 디버그 가능하게 빌드했으며 Play 배포 파일에서는 디버깅을 비활성화한다.

- [ ] 사용자가 버튼을 눌러 실제 녹음을 시작하는 모습과 진행 상태가 보여야 한다. [녹화 작업](../../.github/workflows/play-capture.yml)은 권한을 미리 허용한 에뮬레이터에서 [녹음 및 알림 저장](../../tools/play/record-mic.py)을 실행한다. 성공 후 `store-media` 브랜치의 `android/source.txt`와 `android/microphone.mp4`를 확인하고 비로그인으로 열리는 영상 URL만 등록한다. 릴리스 빌드에서 권한 요청, 홈 전환 중 녹음, 알림의 **Stop and save**, 녹음 재생도 별도로 검증한다.
- [ ] [녹음 서비스](../../android/src/ai/twolab/teum/Recording.kt)가 화면에 보이는 활동에서 `RECORD_AUDIO` 승인 후 실행되는지, 녹음을 중지·취소할 때 마이크를 해제하는지, 전사 중 장시간 마이크 전용 서비스를 유지하지 않는지 확인한다. 재부팅과 동기화 시 녹음을 시작하지 않는다.
- [ ] 알림 거절 시 앱에서 녹음을 종료할 수 있어야 한다. `POST_NOTIFICATIONS`는 녹음·알림 표시에, `RECEIVE_BOOT_COMPLETED`는 예약 복구에 사용한다. `SCHEDULE_EXACT_ALARM`을 거절하면 [일반 예약](../../android/src/ai/twolab/teum/Alarms.kt)으로 대체한다.
- [ ] 출시 AAB의 병합된 매니페스트를 확인한다. 현 소스에는 `USE_EXACT_ALARM`, 전체 화면 인텐트, 광범위한 사진·동영상 접근, 위치, 연락처, 캘린더 읽기 권한이 없다. 없는 권한의 선언을 추가하지 않는다.

## App content

Ads는 **No**, 개인 기록 앱으로 콘텐츠 등급 설문을 작성한다. 공개 게시판·사용자 간 채팅·도박·게임·광고 기능은 없다. 대상 연령은 실제 마케팅 대상에 맞춰 정하고 IARC 결과를 확인한다. 심사자는 로그인 없이 기록할 수 있으나 동기화 검토에는 격리된 테스트 접근 정보가 필요하다.

[Data safety 정의 및 유형](https://support.google.com/googleplay/android-developer/answer/10787469?hl=en) · [사용자 데이터 및 동의](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en) · [서비스 선언과 영상](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en) · [Android 마이크 서비스](https://developer.android.com/develop/background-work/services/fgs/service-types#microphone) · [IARC 등급](https://support.google.com/googleplay/android-developer/answer/9859655?hl=en)
