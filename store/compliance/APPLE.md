# Apple 제출 정보 · iOS 및 macOS

## App Privacy

Apple은 개발자 또는 앱에 코드를 포함한 제휴사가 요청을 처리하는 데 필요한 시간보다 길게 읽을 수 있는 형태로 보관하는지 묻는다. 사용자가 선택한 기능도 포함한다. 같은 App Store 레코드에 여러 플랫폼이 있으면 모든 플랫폼의 수집 범위를 반영한다.

| 항목 | 답변 초안과 확인 근거 |
| --- | --- |
| Tracking, advertising | No. 광고, 기기 간 광고 식별, 데이터 중개 코드 없음 |
| 기기 전용 기능 | 글쓰기, 녹음, 전사, 사진, 위젯, 공휴일 표시 자체는 수집에 포함하지 않는다. iOS의 `SpeechRecognitionService.swift`와 Mac의 `LocalTranscriber.swift`는 기기 내 인식만 요청한다 |
| Data collection | 2lab.ai의 수집 서버 및 광고·분석 SDK 없음. GitHub는 이용자의 계정으로 REST API에 직접 연결한다. 아래 외부 전송 검증 후 개발자와 제휴사가 읽을 수 있는 자료를 보관하지 않는 경우에만 **Data Not Collected** 선택 |
| GitHub 자동 동기화 | 계정 식별자, 경로, 파일명, 크기, 시각, 건수, 첨부 관계 등은 저장소에 남는다. 사업자 또는 제휴사가 접근·보관한다면 **User ID**, **Other User Content**, 이용 기록에 해당하는 경우 **Product Interaction**을 선택한다. 목적은 **App Functionality**, 계정과 결합되는 항목은 **Linked to User**, 추적은 **No** |
| 본문과 첨부 | 새 백업은 기기에서 암호화한다. 평문으로 접근 가능한 전사문·글귀·기존 이력, 미디어가 수집되는 경로가 있는지 확인한다. 해당되는 항목은 **Other User Content**, **Photos or Videos**, **Audio Data**로 신고한다 |
| 웹 링크 | iOS의 원격 미리보기는 기본 해제다. 활성화하면 URL과 IP가 외부 호스트로 전송될 수 있다. 외부 브라우저에서 사용자가 여는 링크와 구분해 목적, 보관, 제휴사 여부를 확인한다. URL이 수집에 해당하면 실제 용도에 따라 **Browsing History** 또는 **Other User Content**를 검토한다 |

- [ ] Xcode Organizer에서 제출용 아카이브의 Privacy Report를 생성한다. [iOS 앱](../../ios/App/PrivacyInfo.xcprivacy), [위젯](../../ios/Widget/PrivacyInfo.xcprivacy), [Mac](../../desktop/mac/PrivacyInfo.xcprivacy) 및 포함된 라이브러리의 수집 항목과 필수 사유 API를 대조한다. 빈 수집 목록만으로 콘솔 응답을 확정하지 않는다.
- [ ] 마이크와 음성 인식을 허용·거절한 경우를 확인한다. iOS에서 사진 선택, 공휴일 달력 접근, 일정 편집기 취소, 백그라운드 녹음 종료와 잠금 화면 표시를 확인한다. macOS에서는 App Sandbox 환경의 마이크, 파일 선택, 네트워크, Keychain을 확인한다.
- [ ] 테스트 저장소에 연결해 개인 기록 없이 전송 및 해제를 확인한다. 필요 시 [공개 정책](../site/PRIVACY.md), 앱 고지와 Privacy Report를 함께 수정한다.

## 수출 관련 암호화 신고

**Uses encryption = Yes.** iOS와 macOS 모두 운영체제 밖의 암호화 구현을 포함한다. 제출 전 App Information → App Encryption Documentation에서 분류를 확인한다. 다음은 검토자에게 전달할 기술 설명이다.

> Teum is a free personal journal. Optional GitHub backup encrypts note bodies and attachment contents on the device using Rust AES-256-GCM. Recovery words feed an HMAC-SHA-256 derivation with 100,000 rounds and an eight-byte big-endian block index for compatibility. Device pairing derives a key using SHA-256 and encrypts the credentials with AES-256-GCM. Repository paths and some metadata remain readable. GitHub traffic uses HTTPS. The macOS engine also includes rustls.

- [ ] [백업](../../shared/src/backup.rs) 키 파생은 표준 PBKDF2의 4바이트 인덱스와 다르다. [연결 파일](../../shared/src/pair.rs), [Mac TLS 의존성](../../desktop/engine/Cargo.lock)도 검토한다. 공개된 구현과 배포 지역을 바탕으로 표준·비표준 분류와 면제 근거를 확인한다. 임의로 OS 기본 암호화만 사용하거나 면제된 것으로 답하지 않는다.
- [ ] Apple이 요구하는 자료를 제출한다. OS 밖에서 구현한 표준 알고리즘을 포함하고 프랑스에 배포하는 경우 프랑스 암호화 신고가 필요할 수 있다. Apple이 독자 암호 알고리즘으로 분류하면 미국 CCATS와 해당 시 프랑스 신고를 준비한다. 승인 후 지정된 키와 값을 적용한다. 분류 전에는 `ITSAppUsesNonExemptEncryption=false`를 고정하지 않는다.

## 연령과 콘텐츠 권리

- [ ] 설문에서 광고, 채팅, 공개 피드, 사용자 콘텐츠의 광범위한 배포, 무제한 앱 내 웹 브라우징, 도박, 자체 제공 성인·폭력 콘텐츠는 현재 기능상 없음. 외부 공유와 개인 백업은 앱 내부의 공개 게시 기능과 구분한다. 임의의 연령 등급을 미리 정하지 않는다.
- [ ] **Content Rights**는 GitHub API, iOS 웹 미리보기·이미지 표시 및 이용약관을 검토한다. 외부 콘텐츠 접근·표시 권한이 확인된 경우에만 권리 보유를 선택한다. 배포 라이브러리의 [라이선스 고지](../../THIRD_PARTY_NOTICES.md)와 스토어 이미지·시연용 자료 사용 권한도 대조한다.

[App Privacy](https://developer.apple.com/app-store/app-privacy-details/) · [심사 지침 1.5, 5.1, 5.2](https://developer.apple.com/app-store/review/guidelines/) · [암호화 분류](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) · [필요 서류](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) · [서류 등록](https://developer.apple.com/help/app-store-connect/manage-app-information/determine-and-upload-app-encryption-documentation/) · [연령 등급 정의](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/)
