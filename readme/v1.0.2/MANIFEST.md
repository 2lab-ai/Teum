# Teum 1.0.2 demo: what is on screen and how it was made

The app screens come from builds of Teum 1.0.2 (18) made on 22 December 2026, running on four platforms. Fixes made after that day do not change the screens shown. The film follows one person through one Tuesday, 15 December 2026. Each device has its own notes. Nothing was synced between them, and the end card says so.

## Scenes

| Film time | Scene | Device and app | What happened in the recording |
|---|---|---|---|
| 0:00–0:09 | 아침 8:05 | iPhone 17 Pro simulator, iOS 26.5 | Touches on the on-screen Korean keyboard typed `오늘 하원은 내가. 5시 40분까지`. Send was tapped and the note landed in today's list. |
| 0:09–0:18 | 점심 12:20 | Android 16 emulator | Touches on the on-screen Korean keyboard typed `견적서 금요일까지 보내기`. The note was saved, copied as an image, and opened in Android's share sheet, which shows the card Teum made. Nothing was sent. |
| 0:18–0:25.5 | 퇴근길 마트 5:12 | The same iPhone | A picture was pasted with the app's paste button, `주차 지하 3층 B17` was typed, and the note was saved and shown with its photo. |
| 0:25.5–0:33 | 저녁 8:40 | Mac | The top panel opened, recording started, and on-device Korean dictation wrote text live while a synthetic voice played. The text was saved as a note. |
| 0:33–0:38.5 | 저녁 8:41 | The same Mac journal | `식빵` was searched. One note from 21 November matched and was opened. |
| 0:38.5–0:48 | 자기 전 11:10 | Linux, XFCE desktop | Mouse and keyboard added the D-Day `치과 예약`, picked 18 December in the date popup and saved it. The home view shows D-3. |
| 0:48–0:53 | End card | – | Icon, one line, install command. |

`iphone.gif` shows the morning recording, `android.gif` the lunch recording, `mac.gif` the dictation recording and `linux.gif` the D-Day recording. `hero.jpg` shows a morning frame and a lunch frame.

## Synthetic or staged

- **Notes, voice and photo.** All notes are invented. The voice is the macOS voice Yuna. The parking photo is a generated image. No account, token, microphone or personal data was used.
- **Clocks.** Each app ran with its clock set to 15 December 2026 at the scene's time.
- **Phones, laptops and rooms.** The devices are 3D models made for this film. The iPhone model is 71.9 × 150.0 × 8.75 mm and the Android model is a generic 72 × 153 × 8.6 mm phone. Room backgrounds and the wood and linen textures are generated images.
- **Mac desktop.** The wallpaper, menu bar strip, notch and pointer are staged. The Teum panel is the app.
- **Linux desktop.** The desktop, taskbar and pointer are real XFCE. The wallpaper is a generated image. Close-ups are framed inside the panel, because its soft outer edge drew too dark in the recording.
- **Timing.** Waiting time was cut or shortened, and typing speed was adjusted. The photo scene skips the "pasted from" banner that iOS shows. The lunch scene cuts straight from the dialog to the share sheet.
- **Android camera hole.** The emulator drew its cut-out in the wrong place in the status bar. That spot was filled with the plain background around it, and the hole was modelled on the phone.

## Recording setup

- **iPhone.** A simulator build that can load the invented notes. Live transcription on the iPhone is not shown, because the simulator has no on-device Korean speech model.
- **Mac.** A recording build that reads the voice from a file instead of the microphone and saves each frame of the panel. Dictation ran in real time at about 18 frames per second. The search scene was stepped one film frame at a time.
- **Android and Linux.** The packaged apps, unchanged. Linux ran in a container on a Mac, with the x86-64 engine under emulation.
- **Install command.** `brew install 2lab-ai/tap/teum` is shown on the end card. It was not run for this film.
