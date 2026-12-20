# Teum 고객지원

[English](#teum-support) · [개인정보 처리방침](PRIVACY.md) · [2lab.ai](https://2lab.ai)

**[Teum에 문의하기](https://github.com/2lab-ai/Teum/issues/new)** · 오류나 사용 방법이 궁금하면 기기 종류, 운영체제와 앱 버전, 문제를 재현하는 순서를 알려주세요. GitHub 로그인이 필요하며 게시물은 공개됩니다. 비공개 문의는 z@2lab.ai로 보내세요. 실제 메모, 스크린샷 속 개인정보, 토큰, 복구 문구, 백업, 연결 파일과 코드는 보내지 마세요.

## 예전 GitHub 백업을 열고 싶어요

Teum의 모든 기능은 무료입니다. GitHub 동기화를 사용하려면 본인의 GitHub 계정이 필요합니다.

1. 기존 기기에만 남은 메모를 먼저 안전한 곳에 내보냅니다. 앱을 지우거나 전체 교체를 선택하면 기기에만 있는 메모를 잃을 수 있습니다.
2. iOS, Android 또는 데스크톱의 GitHub 설정에서 원래 계정의 본인 소유 비공개 저장소에 접근할 수 있는 토큰으로 백업을 찾습니다. 목록에 없으면 토큰의 만료일, 대상 저장소와 Contents 읽기·쓰기 권한을 확인합니다.
3. 이전에 사용한 `mono-backup-*` 저장소를 고르고 원래 복구 문구 20단어를 입력해 메모를 합칩니다. 새 저장소를 만들면 예전 기록이 열리지 않습니다. 앱 소스 저장소에 개인 기록을 올리지 마세요.

## 새 기기에서 자동 동기화가 안 돼요

연결된 휴대폰에서 기기 연결 파일을 만들고 새 기기의 Teum에서 엽니다. 따로 표시되는 26자 코드를 10분 안에 입력하세요. 파일과 코드를 따로 전달한 뒤 둘 다 폐기하세요. 기기마다 한 번씩 승인해야 합니다. 연결된 기기도 복구 문구도 없으면 2lab.ai는 백업을 복호화할 수 없습니다.

두 기기에서 저장소 소유자와 이름이 같은지 확인합니다. 두 앱을 열고 먼저 작성한 기기에서 동기화를 실행한 뒤 다른 기기에서 다시 시도하세요. 절전 모드, 네트워크, 첨부 크기나 토큰 만료로 늦어질 수 있습니다. 같은 글을 두 곳에서 동시에 고치면 사본이 생길 수 있습니다. 삭제하기 전에 두 내용을 비교하세요.

## 녹음과 전사

iOS, Android, Mac에서는 녹음 중에 파형이 움직이는지 확인하세요. 부분 전사는 기기에서 지원하는 모델과 권한이 필요합니다. MacBook은 덮개를 닫으면 내장 마이크가 꺼집니다. 덮개를 열거나 Teum의 마이크 옆 메뉴에서 다른 장치를 선택하고 새로 녹음하세요.

- iPhone에서는 단축어에 Teum 녹음 동작을 추가할 수 있습니다. Android에서는 빠른 설정 타일이나 홈 화면 바로가기를 사용하세요. macOS와 Linux에서는 상단 패널의 마이크를 누릅니다.
- 마이크 권한과 여유 공간을 확인하고 녹음을 중지해 저장합니다. 전사에 실패해도 먼저 원본이 재생되는지 확인하세요. 지원되는 언어 모델과 음성 인식 권한이 필요할 수 있습니다.
- Android에서는 Android 13 이상과 기기 내 인식기가 필요합니다. macOS에서는 한국어 인식 가능 여부를 확인하세요. Linux에서는 [Vosk와 음성 모델 설정](https://github.com/2lab-ai/Teum/blob/main/desktop/linux/README.md)을 확인하세요.

## 사진, 공유와 일정

사진 자체를 복사한 뒤 메모 편집기에서 붙여넣고 미리보기를 확인합니다. 웹 주소만 복사하면 사진이 붙지 않습니다. 반대로 글을 이미지로 공유하려면 메모의 이미지 복사 기능을 사용한 뒤 게시할 앱에 붙여넣습니다. 게시 전 이미지에 개인정보가 없는지 확인하세요.

메모를 일정에 추가하면 메모 링크가 들어갑니다. 링크를 열 기기에 Teum이 설치되어 있고 같은 메모가 있어야 합니다. 데스크톱에서 저장한 일정 파일은 원하는 캘린더로 가져오세요.

## 삭제와 보안

메모를 지운 뒤 휴지통에서 영구 삭제할 수 있습니다. 다른 기기에 삭제가 반영되길 원하면 연결을 끊기 전에 동기화를 확인하세요. 백업 전체와 별도의 사본을 없애려면 [보관과 삭제 안내](PRIVACY.md#보관-삭제와-동의-철회)를 확인하세요. GitHub 계정 설정은 GitHub에서 관리합니다.

토큰을 노출했다면 GitHub의 [세분화된 토큰](https://github.com/settings/personal-access-tokens) 또는 [기존 토큰](https://github.com/settings/tokens) 목록에서 즉시 폐기하세요. 취약점은 [보안 신고 안내](https://github.com/2lab-ai/Teum/security/policy)에 따라 비공개로 알려주세요. 공개 게시물에 재현 방법을 남기지 마세요.

# Teum Support

[한국어](#teum-고객지원) · [Privacy policy](PRIVACY.md#teum-privacy-policy) · [2lab.ai](https://2lab.ai)

**[Contact Teum](https://github.com/2lab-ai/Teum/issues/new)** · For a question or bug report, include your device type, OS and app versions, and steps to reproduce. GitHub requires sign-in and posts are public. For private support, email z@2lab.ai. Never send real entries, identifying screenshots, tokens, recovery words, backups, link files or codes.

## Open an existing GitHub backup

All Teum features are free. GitHub sync requires your own GitHub account.

1. First export any local-only entries to safe storage. Removing the app or replacing all data can lose entries that exist only on this device.
2. In GitHub settings on iOS, Android or desktop, look for backups with a token for the original account and a private repository you own. If the list is empty, check token expiry, repository access and read/write permission for Contents.
3. Select the original `mono-backup-*` repository and enter its 20 recovery words to merge notes. A new repository will not open the old records. Never put personal records in the app’s source repository.

## Sync another device

Create a device link file on a connected phone. Open it in Teum on the new device and enter the separately displayed 26-character code within 10 minutes. Transfer the file and code separately and discard both after use. Approve each device once. Without a linked device or your recovery words, 2lab.ai cannot decrypt your backup.

Check that the repository owner and name match on both devices. Open both apps, sync from the device where you last made changes, then try the other one. Power saving, connectivity, attachment size and expired tokens can delay sync. Concurrent edits can create a second copy. Compare both before deleting either.

## Record and transcribe

Check the waveform while recording on iOS, Android or Mac. Live text needs a supported local model and permission. Closing a MacBook lid disconnects its built-in microphone. Open the lid or choose another input next to the microphone in Teum and record again.

- Add the Teum recording action in Shortcuts on iPhone, or use a Quick Settings tile or home screen shortcut on Android. On macOS and Linux, select the microphone in the top panel.
- Check microphone access and free space. Stop to save the recording. If transcription fails, first check that the original plays. You may need speech recognition permission and a supported language model.
- Android requires Android 13 or later and an on-device recognizer for transcription. Check Korean recognition availability on macOS. On Linux, check [Vosk and language model setup](https://github.com/2lab-ai/Teum/blob/main/desktop/linux/README.md).

## Photos, sharing and calendars

Copy the image itself, paste it into the editor and check the preview. Copying a web address will not paste the photo. To share text as an image, use the note’s image copy action and paste it into the destination app. Check the image for personal details before posting.

Calendar events include a note link. Opening one requires Teum and the corresponding note on that device. On desktop, import the saved calendar file into your preferred calendar.

## Deletion and security

Move entries to Trash, then permanently delete them there. To propagate deletions, check sync before disconnecting other devices. See [retention and deletion](PRIVACY.md#retention-deletion-and-withdrawal) to remove a full backup and separate copies. Manage your GitHub account on GitHub.

If a token leaks, revoke it immediately under [fine-grained tokens](https://github.com/settings/personal-access-tokens) or [classic tokens](https://github.com/settings/tokens) on GitHub. For a vulnerability, follow the [private security reporting instructions](https://github.com/2lab-ai/Teum/security/policy). Keep reproduction details out of public posts.
