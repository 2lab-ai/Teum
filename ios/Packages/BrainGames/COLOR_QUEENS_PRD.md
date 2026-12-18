# Color Queens - Product Requirements Document

## 1. Overview

Color Queens is an innovative puzzle game that combines the strategic challenge of N-Queens with the logical constraints of Sudoku-style colored regions. Players must place queens on a grid such that exactly one queen appears in each row, column, and colored region, while ensuring no two queens can attack each other.

## 2. Game Rules

### Core Rules
1. **One Queen Per Row**: Each row must contain exactly one queen
2. **One Queen Per Column**: Each column must contain exactly one queen  
3. **One Queen Per Region**: Each colored region must contain exactly one queen
4. **No Attacks**: No two queens can attack each other (horizontally, vertically, or diagonally)

### Interaction Rules
- **Single Tap**: Place an X mark (indicating "queen cannot go here")
- **Double Tap**: Place a queen
- **Tap on Queen/X**: Remove the piece
- **Long Press**: Show possible positions for queens (hint system)

## 3. Difficulty Levels

### Easy (6x6 Grid)
- **Board Size**: 6x6
- **Regions**: 6 colored regions (regular shapes)
- **Pre-placed Queens**: 2-3 queens already placed
- **Hints Available**: Unlimited
- **Auto-validation**: Shows conflicts immediately
- **Target Audience**: Beginners, children

### Medium (7x7 Grid)
- **Board Size**: 7x7
- **Regions**: 7 colored regions (slightly irregular shapes)
- **Pre-placed Queens**: 1-2 queens already placed
- **Hints Available**: 3 hints
- **Auto-validation**: Shows conflicts after placement
- **Target Audience**: Casual players

### Hard (8x8 Grid)
- **Board Size**: 8x8
- **Regions**: 8 colored regions (irregular shapes)
- **Pre-placed Queens**: 0-1 queens placed
- **Hints Available**: 1 hint
- **Auto-validation**: Only shows if solution is complete
- **Target Audience**: Experienced puzzle solvers

### Expert (9x9 Grid)
- **Board Size**: 9x9
- **Regions**: 9 colored regions (complex irregular shapes)
- **Pre-placed Queens**: 0 queens placed
- **Hints Available**: 0 hints
- **Auto-validation**: No validation until submission
- **Target Audience**: Puzzle experts

## 4. Visual Design

### Color Palette
- **Regions**: 9 distinct, colorblind-friendly colors
  - Purple (#B19CD9)
  - Orange (#FF9B7A)
  - Green (#90EE90)
  - Yellow (#FFFF9F)
  - Blue (#87CEEB)
  - Pink (#FFB6C1)
  - Beige (#F5DEB3)
  - Gray (#C0C0C0)
  - Peach (#FFDAB9)

### Board Appearance
- **Grid Lines**: Bold black lines (2px) for region boundaries
- **Cell Lines**: Thin gray lines (1px) for cell boundaries
- **Queens**: Crown emoji (♛) with appropriate color contrast
- **X Marks**: Light red X for blocked cells
- **Highlighting**: 
  - Valid move: Green glow
  - Invalid move: Red glow
  - Selected cell: Yellow highlight

## 5. Game Features

### Core Features
1. **Puzzle Generation**: Algorithmic generation ensuring unique solutions
2. **Solution Validation**: Real-time or on-demand based on difficulty
3. **Undo/Redo**: Stack-based move history
4. **Reset**: Clear all user-placed pieces
5. **Timer**: Track solving time (optional)

### Hint System
1. **Show Conflicts**: Highlight attacking queens
2. **Suggest Cell**: Show a valid cell for next queen
3. **Eliminate Cell**: Mark cells where queens cannot go
4. **Show Region Status**: Highlight regions missing queens

### Progress Tracking
- **Completion Rate**: Percentage of correctly placed queens
- **Move Counter**: Track number of moves made
- **Best Times**: Store fastest completion times per difficulty
- **Achievement System**: Unlock achievements for various accomplishments

## 6. Technical Implementation

### Data Structure
```swift
struct ColorQueensBoard {
    let size: Int
    let regions: [[Int]] // Region ID for each cell
    var queens: Set<Position>
    var marks: Set<Position> // X marks
    var prePlaced: Set<Position> // Initial queens
}
```

### Puzzle Generation Algorithm
1. Generate valid region partitioning
2. Use backtracking to find valid queen placement
3. Remove queens based on difficulty level
4. Ensure unique solution exists
5. Rate puzzle difficulty based on solving complexity

### Validation Algorithm
1. Check row constraints
2. Check column constraints  
3. Check region constraints
4. Check attack constraints (diagonal, horizontal, vertical)
5. Return specific violation details for user feedback

## 7. User Experience Flow

### Game Start
1. Select difficulty level
2. Display board with pre-placed queens (if any)
3. Show brief tutorial for first-time players
4. Start timer (optional)

### During Play
1. Tap to place/remove pieces
2. Visual feedback for valid/invalid moves
3. Access hint system
4. Track progress indicator
5. Undo/redo as needed

### Game End
1. Validate complete solution
2. Show completion animation
3. Display statistics (time, moves, hints used)
4. Offer next puzzle or difficulty change

## 8. Accessibility

- **Colorblind Mode**: Use patterns/symbols in addition to colors
- **High Contrast Mode**: Increase visibility for low vision users
- **Sound Effects**: Optional audio feedback for actions
- **VoiceOver Support**: Full screen reader compatibility
- **Adjustable Font Size**: For instruction text

## 9. Success Metrics

- **Engagement**: Average session length > 10 minutes
- **Retention**: 40% of players return within 7 days
- **Completion Rate**: 70% of started puzzles are completed
- **Difficulty Progression**: 30% of players advance to harder levels
- **User Satisfaction**: 4.5+ star rating

## 10. Future Enhancements

1. **Daily Challenges**: New puzzle every day
2. **Multiplayer Mode**: Race against others
3. **Custom Puzzles**: User-created challenges
4. **Tutorial Mode**: Interactive learning experience
5. **Statistics Dashboard**: Detailed performance analytics
6. **Theme Customization**: Different visual themes
7. **Cloud Sync**: Progress across devices