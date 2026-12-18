# Teum 개인정보 처리방침

[English](#teum-privacy-policy) · [도움말](SUPPORT.md) · 2lab.ai · 2026년 12월 18일 시행

**틈(Teum)은 계정 없이 기기에 기록을 저장합니다.** 2lab.ai는 기록을 받는 자체 서버를 운영하지 않습니다. 이 앱에는 광고나 이용자 추적을 위한 분석 도구가 없습니다. 아래 기능을 사용할 때 어떤 정보가 기기를 벗어나는지 확인하세요.

## 기기에서 처리하는 정보

메모, 사진·영상, 녹음, 전사문, D-Day, 알람과 환경설정을 기기에 저장합니다. 기록한 날과 연속 녹음 일수는 기기에서 계산합니다. 위젯, 알림, 잠금 화면 또는 다이내믹 아일랜드에 기록의 일부나 녹음 상태가 보일 수 있습니다. 기기 설정에서 표시 범위와 권한을 바꿀 수 있습니다.

녹음을 시작하면 마이크를 사용합니다. 다른 앱으로 전환해도 녹음이 계속될 수 있습니다. 녹음 화면에서 중지하고, Android에서는 녹음 알림에서도 중지할 수 있습니다. 지원 기기와 언어에서는 기기의 음성 인식 기능으로 전사합니다. 음성 인식을 쓸 수 없으면 녹음만 남을 수 있습니다.

## GitHub 백업과 기기 연결

연결을 선택하면 앱이 HTTPS로 GitHub에 직접 접속합니다. 토큰으로 계정과 저장소를 확인하고, 선택한 비공개 저장소를 통해 메모와 첨부를 자동으로 주고받습니다. 연결한 뒤에는 앱이 화면에 없을 때도 동기화할 수 있습니다. GitHub는 계정, 접속 정보, 저장소 및 변경 이력을 처리합니다. [GitHub 개인정보 처리방침](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)이 적용됩니다.

새 자동 백업은 본문, 전사문, 사진 글귀와 첨부 파일 내용을 기기에서 암호화한 뒤 전송합니다. **저장소에 접근할 수 있는 사람은 일부 정보를 볼 수 있습니다.** 파일명과 경로, 식별자, 해시, 파일 형식과 크기, 녹음 길이, 날짜와 시각, 개수, 메모와 첨부의 연결 관계가 여기에 해당합니다. 예전 백업과 Git 이력에는 전사문이나 글귀가 그대로 남아 있을 수 있습니다. 기기에 저장된 원본과 직접 내보낸 파일에는 이 백업 암호화가 적용되지 않습니다.

토큰과 복구 문구는 기기의 보안 저장소를 이용해 보호합니다. 기기 연결 파일에는 이 정보와 저장소 정보가 암호화되어 들어 있습니다. 파일과 코드를 모두 가진 사람은 자격 증명을 복원할 수 있습니다. 본인의 기기에만 따로 전달하고 사용 직후 폐기하세요. 노출이 의심되면 GitHub에서 토큰을 폐기하세요.

## 다른 앱과 서비스

- 사진을 추가하거나 붙여넣으면 선택한 미디어가 메모에 복사됩니다. 복사, 공유, 내보내기를 선택하면 클립보드, 다른 앱 또는 지정한 저장소로 내용이 전달됩니다. 해당 앱과 기기의 동기화 설정에 따라 사본이 더 생길 수 있습니다.
- 메모를 일정에 연결하면 캘린더 편집기나 일정 파일에 일반 제목, 시간과 메모 식별자가 포함된 링크를 전달합니다. 본문과 첨부는 넣지 않습니다. D-Day를 일정 파일로 내보내면 제목과 날짜가 들어갑니다. 공유 캘린더에서는 다른 사람도 일정을 볼 수 있습니다. iOS에서 공휴일을 표시하도록 허용하면 공휴일로 표시된 기기 달력에서 일정 날짜와 제목을 읽어 표시할 수 있습니다.
- iOS 설정에서 웹 링크 미리보기를 켜면 해당 사이트와 이미지 제공 서버가 요청한 주소와 IP 주소를 받을 수 있습니다. 비공개 링크에는 인증 정보가 포함될 수 있습니다.
- 앱에서 외부 링크를 열면 해당 사이트의 방침이 적용됩니다.

## 보관, 삭제와 동의 철회

기록은 직접 지우거나 앱 데이터를 제거할 때까지 기기에 남습니다. 휴지통의 메모는 영구 삭제할 수 있고 30일이 지나면 정리 대상이 됩니다. 첨부 캐시, 기기 백업, 내보낸 파일, 캘린더 일정과 다른 기기의 사본은 별도로 확인하세요.

GitHub 연결 해제는 해당 기기의 동기화를 중지합니다. 원격 저장소와 다른 기기의 연결은 그대로 남습니다. 메모를 삭제하면 동기화된 다른 기기에도 반영될 수 있지만 Git 이력이나 첨부 파일까지 사라지지는 않습니다. 전체 백업을 지우려면 모든 기기에서 연결을 해제하고 GitHub에서 [세분화된 토큰](https://github.com/settings/personal-access-tokens) 또는 [기존 토큰](https://github.com/settings/tokens)을 폐기한 뒤 해당 저장소와 별도 사본을 확인해 삭제하세요. 저장소 삭제는 복구가 어려울 수 있습니다. GitHub가 보관하는 정보에는 GitHub의 보관 정책이 적용됩니다.

## 개인정보 문의

별도로 삭제할 Teum 계정은 없습니다. [Teum 문의 창구](https://github.com/2lab-ai/Teum/issues/new)는 공개됩니다. 개인정보를 밝히지 않고 일반적인 질문을 하거나 비공개 상담 경로를 요청하세요. 게시물은 GitHub에서 직접 수정하거나 삭제를 요청할 때까지 공개될 수 있습니다. **실제 기록, 백업, 토큰, 복구 문구와 연결 파일·코드를 올리지 마세요.** [데이터 관리와 보안 문제 신고](SUPPORT.md)

# Teum Privacy Policy

[한국어](#teum-개인정보-처리방침) · [Support](SUPPORT.md#teum-support) · 2lab.ai · Effective December 18, 2026

**Teum stores your journal on your device without a Teum account.** 2lab.ai does not run a server that receives your entries. The app has no ads or tracking analytics. The features below determine which information can leave your device.

## On your device

Teum stores notes, photos and videos, recordings, transcripts, countdowns, alarms and preferences locally. It calculates days logged and recording streaks on your device. Widgets, notifications, the lock screen and Dynamic Island may display parts of your records or recording status. Adjust visibility and permissions in system settings.

Starting a recording uses the microphone. Recording may continue while you use another app. Stop from the recording screen or, on Android, from the recording notification. Supported devices and languages use on-device speech recognition. If recognition is unavailable, you may have audio without a transcript.

## GitHub backup and device linking

If you connect GitHub, Teum uses your token over HTTPS to verify your account and repositories directly with GitHub. It syncs notes and attachments automatically through your chosen private repository, including when the app is in the background. GitHub processes account and connection information, repository data and change history under its [privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

New automatic backups encrypt note text, transcripts, captions and attachment contents on your device before upload. **People with repository access can still see some information.** This includes file names and paths, identifiers, hashes, formats, sizes, recording lengths, dates and times, counts and links between notes and attachments. Older backups and Git history may contain readable transcripts or captions. This backup encryption does not cover local originals or files you export yourself.

Teum uses your device’s secure storage to protect the token and recovery words. A device link file contains encrypted credentials and repository details. Anyone with the file and its code can recover those credentials. Transfer them separately to your own device and discard both after use. Revoke the GitHub token if you suspect exposure.

## Other apps and services

- Adding or pasting media copies the selection into your entry. Copy, share and export actions send content to the clipboard, another app or your chosen storage. Other apps and system sync settings can create more copies.
- Linking a note to a calendar sends a generic title, a time and a link containing the note identifier to an event editor or calendar file. It omits the note text and attachments. Exporting a countdown includes its title and date. Other people can see events on shared calendars. On iOS, with permission, Teum can read and display dates and event titles from calendars named for holidays on your device.
- If you enable web previews in iOS settings, loading them may send the requested address and your IP address to the site and image hosts. Private links may contain credentials.
- Opening external links is subject to the destination’s policies.

## Retention, deletion and withdrawal

Records stay on your device until you delete them or remove app data. You can permanently delete notes in Trash. They become eligible for cleanup after 30 days. Check cached attachments, device backups, exports, calendar events and copies on other devices separately.

Disconnecting stops sync on that device. It leaves the repository and other devices connected to it intact. Deleting a note can propagate to other synced devices, but Git history and attachments may remain. To remove the entire backup, disconnect all devices, revoke the [fine-grained](https://github.com/settings/personal-access-tokens) or [classic](https://github.com/settings/tokens) token on GitHub, then check and delete the relevant repository and separate copies. Repository deletion can be difficult to reverse. GitHub’s retention policies apply to data it holds.

## Privacy inquiries

There is no separate Teum account to delete. [Teum inquiries](https://github.com/2lab-ai/Teum/issues/new) are public. Ask a general question or request a private contact channel without including personal details. Posts may stay public until edited or removed through GitHub. **Never post personal entries, backups, tokens, recovery words, link files or codes.** [Data management and security reporting](SUPPORT.md#teum-support)
