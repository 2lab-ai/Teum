# BrainGames Package Testing Guide

## Overview
The BrainGames package now has a complete independent testing environment that allows you to test UI components without running the main app.

## Testing Methods

### 1. SwiftUI Previews (Fastest)
Each view now has built-in SwiftUI previews. In Xcode:

- Open any of these files:
  - `Sources/BrainGames/Public/BrainGameView.swift`
  - `Sources/BrainGames/Public/PreviewHelpers.swift`
  - `Sources/BrainGames/Games/EightQueens/EightQueensView.swift`
  
- Press `Option+Cmd+Return` to show the preview canvas
- Click the play button for interactive previews

Available previews:
- **Brain Game Selection**: Game selection interface
- **Brain Game View - 8 Queens**: Full game experience
- **Eight Queens (Easy/Medium/Hard)**: Different difficulty levels
- **Full Experience**: Complete flow with score tracking
- **Interactive Carousel**: Navigate between all games

### 2. Example App (Most Comprehensive)

#### Quick Start
```bash
# From the BrainGames package directory
./open-example.sh
```

Or manually:
```bash
cd Example
open Package.swift
```

#### Features
- **Games Tab**: Browse and select games using BrainGameSelectionView
- **Test Tab**: Quick launch buttons for each game/difficulty combo
- **Debug Tab**: View registered games and test scenarios

#### Running
1. Select `BrainGamesExample` scheme in Xcode
2. Choose target device (simulator or real device)
3. Press `Cmd+R` to build and run

### 3. Command Line Build (CI/CD)
```bash
cd Example
swift build --product BrainGamesExample
```

Note: iOS apps require Xcode to run on simulators/devices.

## Project Structure

```
BrainGames/
├── Sources/BrainGames/
│   ├── Public/
│   │   ├── BrainGameView.swift        # Main game container (with previews)
│   │   ├── BrainGameProtocol.swift    # Game protocol definition
│   │   ├── BrainGameRegistry.swift    # Game registration system
│   │   └── PreviewHelpers.swift       # Enhanced preview containers
│   └── Games/
│       └── EightQueens/
│           └── EightQueensView.swift  # Game view (with previews)
├── Example/
│   ├── Package.swift                  # Example app package
│   ├── BrainGamesExample/
│   │   ├── BrainGamesExampleApp.swift # App entry point
│   │   └── ContentView.swift          # Test UI with 3 tabs
│   └── README.md                       # Example documentation
├── open-example.sh                    # Quick launcher script
└── TESTING.md                         # This file
```

## Testing Scenarios

### UI Testing
- [x] Light/Dark mode switching
- [x] Different difficulty levels
- [x] Game completion callbacks
- [x] Game dismissal/cancellation
- [x] Score tracking
- [x] Navigation between games

### Integration Testing
- [x] BrainGameRegistry registration
- [x] Protocol conformance
- [x] View lifecycle
- [x] State management
- [x] Memory management

### Platform Testing
- [x] iOS support
- [x] macOS support (builds, UI adjustments needed for full functionality)
- [x] SwiftUI previews on both platforms

## Tips for Testing

1. **Use Previews for Quick Iterations**: SwiftUI previews are the fastest way to test UI changes
2. **Use Example App for Integration**: The example app tests the full integration
3. **Check Console for Callbacks**: All callbacks log to console in the example app
4. **Test Different Screen Sizes**: Use different simulator devices
5. **Test State Restoration**: Background/foreground the app during games

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Preview not updating | Clean build folder (Shift+Cmd+K) |
| Example app won't build | Check Package.swift paths are correct |
| Can't see previews | Press Option+Cmd+Return in Xcode |
| Game not appearing | Check BrainGameRegistry registration |

## Future Enhancements

- [ ] Add more brain games
- [ ] Add UI tests using XCTest
- [ ] Add performance testing
- [ ] Add accessibility testing
- [ ] Create preview for iPad layouts