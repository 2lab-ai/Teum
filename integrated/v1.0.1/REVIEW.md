# Teum 1.0.1 product film independent review

Date 2026-12-21

## Evidence reviewed

- Movie `out/Teum-1.0.1-product-film-r1.mp4`
- 1920×1080, 30 fps, 1320 frames, 44.000 s
- 88 independent stills extracted every 15 frames from frame 0 through 1319
- Additional inspection at both sides of each cut. Contact sheets `review/all.jpg` and `review/frames/contact-dense-*.jpg`
- Audio receipt `sound/refinement/receipt.json` reports WAV -14.00 LUFS / -3.00 dBTP and AAC -14.01 LUFS / -2.88 dBTP
- Audience brief `../teum-product-demo/audience.md`

## Privacy scan

No readable host name, internal domain, private repository, personal ID, token, or user-named path appeared in the reviewed frames. The visible records are synthetic ride and D-Day records. The GitHub installation command is public. The sample phrase, timestamps, ride card and D-Day title are the authored test records.

## Must-fix checks

- Privacy. PASS. No private identifiers observed in the 88-frame scan or cut-side frames.
- Wrong story. PASS. iOS shows typing and saving the ride note, Android shows the real image-copy prompt and pasted result, macOS shows the recorded `노을` search and result, and Linux shows the D-Day entry and resulting D-7. No cross-device sync claim is made.
- Requested content hidden. PASS. The typed Korean sentence and 18.6 km card are readable at frames 105–255. Android’s prompt and attached note are readable at frames 390–555. The Mac search and matching result are readable around frames 1125–1185. Linux’s D-Day title, date and D-7 result are visible around frames 990–1155.
- Broken frames. PASS. The black frames are intentional title cards and end-card space. No half-rendered page, flash of an unrelated card, or broken cut was observed.

## Per-shot review

| Frames | Viewer understanding | Result |
|---|---|---|
| 0–44 | The film opens with a restrained Teum title. | Clear, beat-aligned. |
| 45–179 | iOS is used to enter the Korean ride sentence. | The line grows across the composer and stays within a readable focus band. |
| 180–254 | The saved iOS note contains the 18.6 km ride card. | The card and sentence resolve clearly before the next title. |
| 255–299 | Android title introduces image reuse. | Clear transition. |
| 300–374 | Android stores the sentence and image-copy action is shown. | The real share prompt is legible. |
| 375–434 | Android returns to the note after the prompt. | The note remains identifiable. |
| 435–494 | Android pastes and saves the image-backed note. | The input line and attachment are visible. |
| 495–584 | Android attachment is opened and the stored image is shown. | The source phrase remains readable. |
| 585–629 | macOS search title. | Clear transition. |
| 630–659 | macOS island opens. | The native island is recognizable and centered. |
| 660–704 | macOS home panel. | Real desktop surface, no invented controls. |
| 705–794 | `노을` is entered and the matching note is shown. | Search field and matching line resolve clearly at the end of the shot. |
| 795–854 | macOS opens the matching result. | The sentence is readable in the editor. |
| 855–899 | Linux title. | Clear transition. |
| 900–944 | Linux calendar leads into D-Day. | The panel is identifiable while focus racks. |
| 945–1034 | D-Day title is typed. | `한강 자전거 여행` and the date field are readable. |
| 1035–1094 | D-Day is saved. | The saved D-7 result is visible. |
| 1095–1169 | Linux home view confirms the D-7 result with the note. | The home state is readable at the end. |
| 1170–1319 | Teum end card and installation command. | The line `오늘의 한 줄을 다시 만나요.` and `brew install 2lab-ai/tap/teum` land cleanly. |

## Should-fix checks

- Focus cuts a line mid-word. PASS. The sentence and search result use wide or rectangular focus bands.
- Page edge visible. PASS. No distracting plane edge appears.
- Busy background. PASS. Background cards remain defocused and secondary.
- Cut reads as a jump. PASS. Black title cards and soft rack transitions separate platform beats.
- Inconsistent treatment. PASS. The same roll and monochrome treatment are used across platforms.
- Unreadable text in focus. PASS for required text. Background text is intentionally defocused, while the action text resolves.
- Off the beat. PASS. Titles and transitions follow the 120 BPM edit structure.
- Audio. PASS. The measured master and AAC preview meet -14 LUFS ±1 and the true-peak ceiling.

## Verdict

**8.5/10 — SHIP**

The film meets the rubric’s must-fix checks and tells one honest, coherent journey across the four real captures. The remaining softness is a deliberate depth-of-field treatment in secondary UI. No blocking defect was found in the independent frame review.
