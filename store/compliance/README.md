# Teum 스토어 제출 전 확인

이 문서는 심사 콘솔의 답변 초안이다. 개발자 계정에 입력하거나 심사를 요청한 기록이 아니다. 제출할 빌드와 공개된 모든 배포본의 실제 동작을 확인한 뒤 답변을 확정한다.

- [App Store Connect · iOS 및 macOS](APPLE.md)
- [Google Play · Data safety 및 마이크 서비스](GOOGLE_PLAY.md)
- [공개 개인정보 처리방침](../site/PRIVACY.md) · [고객지원](../site/SUPPORT.md) · [스토어 주소와 가격](../listings/catalog.json)

## 공통 설정

| 항목 | 입력 또는 확인 |
| --- | --- |
| 앱 및 가격 | Teum, Productivity, 무료, 광고 없음, 인앱 구매 없음 |
| 계정 | Teum 계정 생성·외부 가입 유도 없음. GitHub는 본인의 비공개 백업 연결에만 사용. Teum 계정 삭제 항목은 해당 없음 |
| 삭제 | 기기 휴지통에서 영구 삭제 가능. 미삭제분은 30일 이후 정리 대상. 기기별 연결 해제, GitHub 토큰 폐기, 백업 저장소와 다른 사본 삭제는 별개 |
| 고객지원 | 공개 GitHub 이슈에는 민감한 정보를 받지 않는다. 실제 운영할 지원 이메일은 Play Console에 따로 등록한다. 심사 담당자 이름·전화·이메일도 각 콘솔에서만 입력한다 |
| 심사 접근 | 로그인 없이 기록 가능. 동기화 심사용으로 격리된 비공개 테스트 저장소와 가상 기록만 쓴다. 최소 권한의 테스트 자격 증명은 심사 콘솔에서만 전달하고 심사 종료 후 폐기한다 |

## 최종 확인

- [ ] 제출할 앱에서 개인정보와 지원 링크를 탭한다. 비로그인 창에서 두 언어와 삭제 안내가 읽히고 문의 창구가 활성화되는지 확인한다. Play 정책 URL은 공개·읽기 전용 웹 페이지여야 한다. 표시한 개발자명, 연락처와 지역별 고지는 실제 판매자 정보와 대조한다.
- [ ] 네트워크를 끊고 작성·재생한다. 권한을 거절해도 글쓰기가 가능한지 확인한다. iOS 미리보기와 GitHub를 끈 상태, 켠 상태, 연결을 해제한 상태에서 합성 자료로 전송 대상을 확인한다.
- [ ] 두 시험 기기에서 생성·병합·삭제를 확인한다. 백업 저장소의 복호화 전 파일명, 메타데이터, 예전 이력과 기기 내보내기를 살핀다. 비공개 저장소의 실제 내용은 검증 자료나 이슈에 첨부하지 않는다.
- [ ] 제출 빌드의 지역·연령·권리·암호화 답변과 공개 고지가 일치하는지 검토한다. 판매자 및 대상 국가가 정해지면 해당 지역의 개인정보, 국외 이전 및 녹음 관련 고지 요건을 별도로 확인한다.

## 공개 페이지 관리

앱은 GitHub에서 렌더링한 두 Markdown 문서를 연다. 정적 호스팅용 HTML도 같은 내용으로 제공한다. 문구를 수정하면 저장소 루트에서 아래 명령을 실행한다. 생성기는 로컬 링크와 언어별 이동 위치를 검사한다. 실제 서비스의 HTTP 접근성은 배포 후 확인한다.

```sh
python3 store/compliance/build_site.py
python3 store/compliance/build_site.py --check
```

[Apple 계정 삭제](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion) · [Google 계정 삭제](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en) · [Google 사용자 데이터 정책](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en)
