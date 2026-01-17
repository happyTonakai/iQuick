# iQuick - macOS Quick Actions Utility

## Project Overview

iQuick is a macOS utility application that enhances user productivity by mapping scroll wheel gestures to various system actions based on screen region. The application runs as a menu bar app and provides accelerated scrolling, volume control, and custom keyboard shortcuts triggered by scrolling in different areas of the screen.

**Key Technologies:**
- **Language:** Swift 6.1
- **Frameworks:** SwiftUI, Cocoa, CoreAudio, AudioToolbox
- **Platform:** macOS 12.0+
- **Package Manager:** Swift Package Manager (SPM)

**Architecture:**
- Single executable target with a modular structure
- Event-driven architecture using CGEventTap for global scroll wheel monitoring
- SwiftUI-based settings interface
- UserDefaults for persistent configuration
- File-based logging system for debugging

**Core Features:**
1. **Accelerated Scrolling:** Scroll in left/right screen edges for amplified scrolling
2. **Volume Control:** Scroll in top-left corner to adjust system volume
3. **Custom Shortcuts:** Scroll in top edge for custom keyboard shortcuts (Cmd+Shift+L / Cmd+Shift+H)
4. **Configurable Settings:** Adjustable scroll multiplier, volume step, and scroll direction inversion
5. **Menu Bar Integration:** System tray icon with settings access and log viewing

## Building and Running

### Prerequisites
- macOS 12.0 or later
- Xcode 14.0+ or Swift 6.1+ command line tools
- Accessibility permissions (required for event monitoring)

### Build Commands

```bash
# Build the project
swift build

# Build for release
swift build -c release

# Run the application
swift run

# Build and create app bundle
swift build -c release
# The built executable will be in .build/release/iQuick
```

### Running the Application

1. Build the project using `swift build`
2. Run the executable: `.build/debug/iQuick` (or release variant)
3. Grant Accessibility permissions when prompted (System Settings > Privacy & Security > Accessibility)
4. The app will appear in the menu bar with a lightning bolt icon
5. Access settings via the menu bar icon

### Testing

Currently, the project does not include automated tests. Testing is performed manually by:
1. Verifying event tap functionality in different screen regions
2. Testing volume control adjustments
3. Validating accelerated scrolling behavior
4. Checking settings persistence across app restarts

## Development Conventions

### Code Style
- **SwiftUI for UI:** All user interface components use SwiftUI
- **MARK Comments:** Code is organized with `// MARK:` sections for better navigation
- **Type Safety:** Strong typing with Swift enums for screen regions and actions
- **Memory Management:** Proper use of Unmanaged for CGEvent handling
- **Concurrency:** MainActor for UI-related delegate methods, DispatchQueue for logging

### File Structure
```
Sources/
└── iQuickApp.swift    # Single-file application containing all logic
```

The application follows a single-file architecture with clear separation of concerns:
- Configuration Model (ObservableObject)
- Data Models & Action Executor
- Global Event Callback
- App & Delegate
- SwiftUI Views
- Helper code (logging, system volume)

### Key Patterns
- **Event Tap Pattern:** Global event monitoring using CGEventTap with callback function
- **Configuration Pattern:** ObservableObject with automatic UserDefaults persistence
- **Action Pattern:** Enum-based action system with centralized execution
- **Logging Pattern:** Thread-safe file logging with dedicated queue

### Permissions Handling
- The app requires Accessibility permissions to monitor scroll events globally
- Permission status is checked on launch and when opening settings
- Event tap is automatically enabled/disabled based on permission status

### Logging
- Comprehensive logging to `~/Library/Application Support/iQuick/Logs/iQuickDebug.log`
- Thread-safe logging using DispatchQueue
- Log entries include timestamps and detailed event information
- Log file path can be viewed via menu bar option

### Configuration Storage
- UserDefaults for persistent settings:
  - `scrollMultiplier`: Double (default: 20.0)
  - `volumeStep`: Float (default: 1.0/16.0)
  - `invertScroll`: Bool (default: false)
- Settings are automatically saved when modified

### Screen Region Detection
- 8 screen regions: corners (4), edges (4), and center (none)
- 10-pixel tolerance zone for edge detection
- Multi-monitor support with proper coordinate transformation

### Event Tagging
- Custom events are tagged with `iQuickEventTag` (12345) to prevent feedback loops
- Tagged events are passed through without reprocessing

## Development Notes

- The app uses `CGEvent.tapCreate` with `.listenOnly` option for event monitoring
- Custom key events are posted using `CGEvent` with proper modifier flags
- Volume control uses CoreAudio framework for direct system volume manipulation
- The app runs with `.accessory` activation policy to stay in menu bar
- Window is hidden by default and only shown for settings
