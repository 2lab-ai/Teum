# Teum for Linux

x86-64 Linux용입니다. 압축을 푼 폴더에서 `./Teum`을 실행하세요. 실행 권한이 사라졌다면 `chmod +x Teum teum-engine`으로 복구할 수 있습니다. 파일과 ui 폴더를 함께 두세요.

- Python 3.9 이상, PyGObject, GTK 3, WebKitGTK 4.1을 사용합니다.
- X11에서는 작업 영역의 상단 중앙에 표시합니다. Wayland에서 GTK Layer Shell을 지원하면 같은 위치에 오버레이로 표시하고, 지원하지 않는 환경에서는 창 관리자가 위치를 정합니다.
- GitHub 연결을 사용하려면 libsecret-tools의 `secret-tool`과 로그인 세션의 Secret Service 키 저장소가 필요합니다.
- 음성 메모에는 GStreamer, WAV 인코더, 마이크 입력 장치가 필요합니다. 다른 기기에서 만든 M4A 메모를 재생하려면 AAC 디코더도 필요합니다.
- 숨긴 창은 같은 폴더에서 `./Teum`을 다시 실행해 열 수 있습니다. 종료하려면 창 안에서 Ctrl+Q를 누르세요.
- 기록은 기본적으로 `$XDG_DATA_HOME/teum`에 저장됩니다. XDG 설정을 바꾸지 않았다면 `~/.local/share/teum`입니다.

## Debian 12 또는 Ubuntu 24.04의 패키지 예시

```sh
sudo apt install libsecret-tools python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1 \
  gir1.2-gtklayershell-0.1 gir1.2-gstreamer-1.0 \
  gstreamer1.0-plugins-base gstreamer1.0-plugins-good \
  gstreamer1.0-pulseaudio gstreamer1.0-libav
./Teum
```

Rust 엔진은 별도 설치 없이 같은 폴더의 실행 파일을 사용합니다. 운영체제의 기본 Python에 PyGObject를 설치했다면 `/usr/bin/python3 ./Teum`으로 실행할 수 있습니다.

## 녹음과 기기 내 전사

녹음은 직접 정지할 때까지 이어집니다. 저장 공간과 WAV 파일의 크기 한도를 확인하세요. 큰 파일은 로컬에 남아도 GitHub 전송 한도를 넘을 수 있습니다.

자동 전사는 선택 설치한 Python `vosk`와 한국어 모델을 사용합니다. 압축을 푼 모델 디렉터리를 `~/.local/share/teum/vosk-ko`에 두거나 `TEUM_VOSK_MODEL` 환경 변수에 모델 디렉터리의 절대 경로를 지정하세요. 모델 폴더 바로 아래에 `am/final.mdl`이 있어야 합니다. 앱은 모델을 내려받거나 음성을 외부 전사 서비스에 보내지 않습니다. 이 기기에서 녹음한 WAV를 저장한 다음 전사를 시도합니다. 실패하면 메모의 ‘기기 전사’를 눌러 다시 시도할 수 있습니다. GitHub 동기화를 사용 중이면 녹음과 전사문도 동기화 대상입니다.

메모의 ‘이미지 복사’를 누르면 시스템 클립보드에 PNG가 복사됩니다. ‘캘린더’는 .ics 파일을 선택한 위치에 저장하고 연결된 일정 앱을 엽니다. 일정 추가는 해당 앱에서 확인합니다.
