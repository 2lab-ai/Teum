# Teum 스토어 등록 문구

세 앱은 계정 없이 기록을 시작할 수 있다. 배포 가격은 모두 무료이며 앱 내 구입은 없다. GitHub 동기화를 선택한 경우에만 별도 GitHub 계정이 필요하다. [catalog.json](catalog.json)에 앱 식별자, 카테고리 제안, 가격, 고객지원 및 개인정보 처리방침 주소를 정리했다. 기존 앱을 업데이트할 때는 개발자 계정에 등록된 앱과 식별자가 일치하는지 먼저 확인한다.

| 등록 대상 | 한국어 | 미국 영어 | 심사용 절차 |
| --- | --- | --- | --- |
| iOS App Store | [ko.json](ios/ko.json) | [en-US.json](ios/en-US.json) | [App Review Notes](ios/review-notes.txt) |
| Mac App Store | [ko.json](macos/ko.json) | [en-US.json](macos/en-US.json) | [App Review Notes](macos/review-notes.txt) |
| Google Play | [ko-KR.json](android/ko-KR.json) | [en-US.json](android/en-US.json) | [App access](android/app-access.txt) · [기능 확인 순서](android/review-notes.txt) |

Mac 앱은 화면과 기기 내 음성 인식이 한국어로 제공된다. 영어 소개문과 심사 절차에도 이 조건을 표시했다. Apple의 두 앱은 번들 ID가 달라 이름과 설명을 구분했다. 이름의 등록 가능 여부와 기존 앱의 기본 언어는 각 콘솔에서 확인한다.

## 문구 검증 및 복사

저장소 루트에서 Python 3.9 이상으로 실행한다. 첫 명령은 등록 문구, 코드의 앱 식별자, Mac 카테고리와 로컬 정책 문서 경로를 검사한다. 이후 명령은 줄바꿈을 복원한 입력값을 출력한다. Mac에서는 출력 명령 뒤에 ` | pbcopy`를 붙이면 클립보드에 복사된다.

```sh
python3 store/listings/validate.py
python3 store/listings/validate.py --field ios ko description
python3 store/listings/validate.py --field macos en-US keywords
python3 store/listings/validate.py --field android ko-KR short_description
python3 store/listings/validate.py --play-notes
```

| 입력란 | App Store Connect | Play Console |
| --- | --- | --- |
| 이름 | `name` 2~30자 | `title` 30자 |
| 부제 또는 간단한 설명 | `subtitle` 30자 | `short_description` 80자 |
| 설명 | `description` 4,000자 | `full_description` 4,000자 |
| 홍보 문구 | `promotional_text` 170자 | 해당 없음 |
| 키워드 | `keywords` 항목당 3자 이상, 쉼표 포함 UTF-8 100바이트 | 해당 없음 |
| 업데이트 안내 | `whats_new` 4,000자 | `release_notes` 언어별 500자 |

Apple 첫 출시에는 `whats_new`를 생략한다. 업데이트할 때는 실제로 배포된 직전 빌드와 변경점을 대조한다. Apple 심사 메모는 연락처와 별도이며 UTF-8 4,000바이트 이내다. Google Play의 출시 노트는 `--play-notes`로 출력한 언어별 태그를 포함해 입력한다. 콘솔에서 제공하는 언어 태그가 다르면 해당 언어의 본문만 복사한다.

## 심사 전 접근 권한 준비

심사 문구에는 인증 정보가 없다. 로컬 기능은 바로 검토할 수 있다. 선택 기능도 재현할 수 있도록 심사 전 다음 항목을 준비한다.

1. 각 심사 환경에는 별도 테스트 계정이 소유하는 비공개 `mono-backup-*` 저장소를 사용한다. Teum에서 만든 예시 메모만 두고, 깨끗한 기기에서 같은 백업을 확인한다. 연결하면 그 기기의 로컬 메모와 첨부 파일이 저장소에 올라간다.
2. 기존 테스트 저장소 하나에만 Contents 읽기·쓰기를 허용한 전용 토큰과 해당 백업의 복구 문구 20단어를 준비한다. 심사 기간과 재검토 중 별도 승인이나 일회용 코드 없이 작동하는지 확인한다. 개인 계정의 토큰, 실제 백업, 조직 전체 권한은 사용하지 않는다. 테스트 접근 정보는 스토어의 비공개 심사 입력란에만 제공한다. 공개 문서, 릴리스 노트, 스크린샷에 넣지 않는다.
3. iOS에서는 설정 → GitHub → 내 백업 찾기에서 테스트 백업을 선택해 문구 확인 후 메모 합치기를 실행한다. Android에서는 설정 → GitHub 백업 → GitHub로 연결 → 백업 찾기 → 연결 및 병합 순서로 확인한다. Android의 앱 액세스 안내는 영어로 제공한다. 기존 메모 전체 교체는 필요 없다.
4. Mac의 동기화에는 같은 테스트 저장소에 연결한 모바일 Teum이 필요하다. 심사자가 이용 가능한 모바일 앱과 연결 절차를 비공개 심사 자료에 명시한다. 모바일에서 다른 기기 연결을 눌러 직접 새 파일을 만들고 Mac 설정에서 파일과 별도의 26자리 코드를 10분 안에 입력한다. 미리 만든 파일과 코드는 만료되므로 심사에 사용할 수 없다. 검토자가 새 연결을 만들 수 있는지 먼저 확인한다.
5. Google Play 공개 지원 이메일은 z@2lab.ai다. 심사 담당자의 실명·이메일·전화번호는 각 콘솔의 비공개 입력란에 등록한다. 등록할 정책 및 고객지원 URL이 로그인 없이 열리는지 확인한다. 스크립트는 외부 접근, 계정 설정, 이름 예약, 기기 동작, 제출 여부를 확인하지 않는다.

## 공식 입력 기준

- Apple [앱 정보](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information/) · [버전 및 심사 정보](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/) · [카테고리](https://developer.apple.com/app-store/categories/) · [원활한 심사를 위한 준비와 2.1항](https://developer.apple.com/app-store/review/guidelines/)
- Google Play [스토어 등록정보](https://support.google.com/googleplay/android-developer/answer/9859152?hl=ko) · [출시 노트](https://support.google.com/googleplay/android-developer/answer/9859348?hl=ko) · [카테고리](https://support.google.com/googleplay/android-developer/answer/9859673?hl=ko) · [테스트 접근 권한](https://support.google.com/googleplay/android-developer/answer/15748846?hl=ko)
