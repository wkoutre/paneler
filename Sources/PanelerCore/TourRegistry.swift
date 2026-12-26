// Generated from Tour/tour.json by scripts/gen-tour.py. Do not edit.
// Change the steps there and run `make tour`.

// The names the steps use. The app draws each control, reads each status and
// colours each tile with a switch over these, so a name the app doesn't know
// yet stops the build instead of showing an empty step.

/// What a step gives the person to act on: a button, a switch, a small form.
public enum TourControl: String, CaseIterable, Sendable {
    case allowAccessibility
    case readyMade
    case newPosition
    case openAtLogin
    case agentSetup
    case installSkill
    case saveLayout
    case saveLayoutShortcut
    case displayMoveShortcuts
    case nameDisplays
    case dropZones
    case restoreOnDrag
    case snapAnimation
    case textSize
    case hintsShortcut
    case agentControls
    case folderJump
    case updates
    case syncFolder
    case openHealth
    case importBTT
}

/// What a step shows as done or not yet: a permission, a setting, a connection.
public enum TourProbe: String, CaseIterable, Sendable {
    case accessibility
    case openAtLogin
}

/// What this Mac needs for a step to apply.
public enum TourCondition: String, CaseIterable, Sendable {
    case severalDisplays
}

/// A picture a step shows instead of a control, when it has nothing to set.
public enum TourFigure: String, CaseIterable, Sendable {
    case ideas
}

/// The colour behind a topic's symbol, by its name in Design/tokens.json.
public enum TourTile: String, CaseIterable, Sendable {
    case tileSky
    case tileRose
    case tileTeal
    case tileNeutral
    case tileViolet
    case success
}

public enum TourRegistry {
    /// Every topic and step, in the order the tour shows them.
    public static let topics: [TourTopic] = [
        TourTopic(id: "welcome", title: "Welcome",
                  summary: "What Paneler does.",
                  symbol: "macwindow", tile: .tileSky, tier: .essential, page: nil, steps: [
            TourStep(id: "welcome", revision: 3,
                     title: "Windows exactly where you want them",
                     body: "Paneler moves the window you're using to a place you chose, with a keyboard shortcut. Each place knows where to go on each of your displays, and pressing a shortcut again moves the window to its next place.",
                     changed: "Perch is now called Paneler. Your positions, layouts and shortcuts came with it, and the command is now paneler.", symbol: "macwindow", figure: .ideas,
                     status: nil, control: nil, requires: nil,
                     cli: nil, cliWhy: nil),
        ]),
        TourTopic(id: "accessibility", title: "Permission",
                  summary: "The one thing macOS has to allow.",
                  symbol: "lock.open.fill", tile: .tileRose, tier: .essential, page: "health", steps: [
            TourStep(id: "accessibility", revision: 1,
                     title: "Allow Paneler to move windows",
                     body: "Paneler needs Accessibility to see and move other apps' windows and to press their buttons for you. It asks for nothing else: no screen recording, no reading your keystrokes, no network. macOS shows its Privacy settings, where you turn Paneler on. This step updates by itself.",
                     changed: nil, symbol: "lock.open.fill", figure: nil,
                     status: .accessibility, control: .allowAccessibility, requires: nil,
                     cli: nil, cliWhy: "macOS lets only you allow this, in System Settings."),
        ]),
        TourTopic(id: "ready-made", title: "Ready-made positions",
                  summary: "Halves, thirds, quarters and maximize, with shortcuts.",
                  symbol: "rectangle.split.2x1.fill", tile: .tileSky, tier: .essential, page: "positions", steps: [
            TourStep(id: "ready-made", revision: 1,
                     title: "Start with ready-made positions",
                     body: "A position is a place for a window, with a shortcut. These work on every display, at any resolution. Pick the sets you want and add them. Change or remove any of them later on the Positions page.",
                     changed: nil, symbol: "rectangle.split.2x1.fill", figure: nil,
                     status: nil, control: .readyMade, requires: nil,
                     cli: "paneler positions presets add halves,maximize", cliWhy: nil),
        ]),
        TourTopic(id: "positions", title: "Your own positions",
                  summary: "Save a window's exact place, with a shortcut.",
                  symbol: "macwindow.badge.plus", tile: .tileTeal, tier: .essential, page: "positions", steps: [
            TourStep(id: "your-own", revision: 1,
                     title: "Save a window's place as your own",
                     body: "Put a window exactly where you like it, for example your browser on the left two thirds of your big display. Paneler saves that exact place, and puts any window there with your shortcut. A small panel names the window it will save, live, as you click around.",
                     changed: nil, symbol: "macwindow.badge.plus", figure: nil,
                     status: nil, control: .newPosition, requires: nil,
                     cli: "paneler positions capture browser --name Browser", cliWhy: nil),
        ]),
        TourTopic(id: "login", title: "Open at login",
                  summary: "Shortcuts work only while Paneler is open.",
                  symbol: "power", tile: .tileNeutral, tier: .essential, page: "general", steps: [
            TourStep(id: "open-at-login", revision: 2,
                     title: "Open Paneler at login",
                     body: "Your shortcuts work only while Paneler is open, so start it when you log in. If Paneler ever quits unexpectedly, macOS opens it again by itself. macOS lists it under Login Items in System Settings, where you can turn it off again.",
                     changed: "Open at login now also reopens Paneler by itself if it ever quits unexpectedly. macOS may say once that Paneler added a background item.", symbol: "power", figure: nil,
                     status: .openAtLogin, control: .openAtLogin, requires: nil,
                     cli: "paneler login set on", cliWhy: nil),
        ]),
        TourTopic(id: "agent", title: "Your AI agent",
                  summary: "Everything in Paneler is also a paneler command.",
                  symbol: "terminal.fill", tile: .tileViolet, tier: .essential, page: "agents", steps: [
            TourStep(id: "agent", revision: 3,
                     title: "Or let your AI agent set it up",
                     body: "Everything in Paneler is also a paneler command, so Claude Code, Codex or any agent can arrange your positions for you. Install the command, then give your agent the prompt below.",
                     changed: "Your agent now has its own Agents page, with things to ask it.", symbol: "terminal.fill", figure: nil,
                     status: nil, control: .agentSetup, requires: nil,
                     cli: "paneler command install", cliWhy: nil),
        ]),
        TourTopic(id: "skill", title: "Agent skill",
                  summary: "Teach your coding agents the paneler command, once.",
                  symbol: "book.closed.fill", tile: .tileViolet, tier: .more, page: "agents", steps: [
            TourStep(id: "skill", revision: 1,
                     title: "Give your agent the Paneler skill",
                     body: "The Paneler skill teaches a coding agent the paneler command, and has it install Paneler first on a Mac without it. Install Skill adds it for every coding agent found on this Mac, such as Claude Code, Codex or Cursor.",
                     changed: nil, symbol: "book.closed.fill", figure: nil,
                     status: nil, control: .installSkill, requires: nil,
                     cli: "paneler agent-skill install", cliWhy: nil),
        ]),
        TourTopic(id: "layouts", title: "Layouts",
                  summary: "Put every app back where it goes, with one shortcut.",
                  symbol: "rectangle.3.group", tile: .tileTeal, tier: .more, page: "layouts", steps: [
            TourStep(id: "layouts", revision: 1,
                     title: "Bring back a whole desk",
                     body: "A layout remembers where each of your apps goes on the displays you have now, like your browser on the left of the big display and Messages on the laptop. One shortcut puts every window back, and Paneler can do it by itself when those displays connect.",
                     changed: nil, symbol: "rectangle.3.group", figure: nil,
                     status: nil, control: .saveLayout, requires: nil,
                     cli: "paneler layouts save desk --shortcut ctrl+opt+cmd+d", cliWhy: nil),
            TourStep(id: "save-layout", revision: 1,
                     title: "Save or update a layout from anywhere",
                     body: "Give saving a shortcut of its own. Press it wherever you are and a small panel offers to update one of your layouts with your windows as they are now, or save them as a new layout. It says what moved before anything is saved.",
                     changed: nil, symbol: "rectangle.3.group", figure: nil,
                     status: nil, control: .saveLayoutShortcut, requires: nil,
                     cli: "paneler shortcuts set save-layout ctrl+opt+cmd+s", cliWhy: nil),
        ]),
        TourTopic(id: "display-moves", title: "Next display",
                  summary: "Send a window to your other display with a shortcut.",
                  symbol: "rectangle.2.swap", tile: .tileViolet, tier: .more, page: "displays", steps: [
            TourStep(id: "display-moves", revision: 1,
                     title: "Move a window to the next display",
                     body: "Two shortcuts send the window you're using to the next or previous display, left to right. It keeps its place and its share of the screen, so a left half stays a left half. Click a box below, then press the keys you want.",
                     changed: nil, symbol: "rectangle.2.swap", figure: nil,
                     status: nil, control: .displayMoveShortcuts, requires: .severalDisplays,
                     cli: "paneler shortcuts set next-display ctrl+opt+cmd+right", cliWhy: nil),
        ]),
        TourTopic(id: "displays", title: "Displays",
                  summary: "Name a display once, and its positions follow it.",
                  symbol: "display.2", tile: .tileViolet, tier: .more, page: "displays", steps: [
            TourStep(id: "name-displays", revision: 1,
                     title: "Name your displays",
                     body: "Give a display a short name like studio, and positions follow it across docks, restarts and other Macs. Paneler knows it by its id and serial number, so two displays of the same model stay apart.",
                     changed: nil, symbol: "display.2", figure: nil,
                     status: nil, control: .nameDisplays, requires: nil,
                     cli: "paneler displays name main --as studio", cliWhy: nil),
        ]),
        TourTopic(id: "drop-zones", title: "Drag to snap",
                  summary: "Drop a window at a screen edge or on a zone.",
                  symbol: "rectangle.dashed", tile: .tileSky, tier: .more, page: "zones", steps: [
            TourStep(id: "drop-zones", revision: 1,
                     title: "Snap a window by dropping it",
                     body: "Drag a window by its title bar and let go at a screen edge, and it snaps there: halves at the sides, maximize at the top, quarters in the corners. Hold Shift while you drag to see your own drop zones. While macOS's own tiling is on, Paneler leaves the edges macOS tiles to it.",
                     changed: nil, symbol: "rectangle.dashed", figure: nil,
                     status: nil, control: .dropZones, requires: nil,
                     cli: "paneler zones set --enabled on", cliWhy: nil),
            TourStep(id: "restore-on-drag", revision: 1,
                     title: "Drag a snapped window back to its size",
                     body: "After a shortcut, an edge or a drop zone snaps a window, drag it by its title bar and it goes back to the size it had before, right under the pointer. This works with drag to snap turned off too.",
                     changed: nil, symbol: "rectangle.dashed", figure: nil,
                     status: nil, control: .restoreOnDrag, requires: nil,
                     cli: "paneler zones set --restore on", cliWhy: nil),
        ]),
        TourTopic(id: "animation", title: "Snap animation",
                  summary: "Let snapped windows glide to their place.",
                  symbol: "wind", tile: .tileSky, tier: .more, page: "general", steps: [
            TourStep(id: "snap-animation", revision: 1,
                     title: "Watch windows glide into place",
                     body: "Turn this on and a window you snap slides to its new place instead of jumping there. Pick how long it takes and how it eases on the General page. Moves to another display and whole layouts stay instant, as does everything while Reduce Motion is on.",
                     changed: nil, symbol: "wind", figure: nil,
                     status: nil, control: .snapAnimation, requires: nil,
                     cli: "paneler animation set --enabled on", cliWhy: nil),
        ]),
        TourTopic(id: "text-size", title: "Text size",
                  summary: "Larger or smaller words everywhere Paneler shows them.",
                  symbol: "textformat.size", tile: .tileNeutral, tier: .more, page: "general", steps: [
            TourStep(id: "text-size", revision: 1,
                     title: "Choose how large the words are",
                     body: "Pick a text size, and this window changes at once, along with Settings, messages and keyboard hints. Buttons, rows and icons are drawn to match the words. The choice is kept on this Mac only.",
                     changed: nil, symbol: "textformat.size", figure: nil,
                     status: nil, control: .textSize, requires: nil,
                     cli: "paneler text-size set --size large", cliWhy: nil),
        ]),
        TourTopic(id: "hints", title: "Keyboard hints",
                  summary: "Press any button in any app from the keyboard.",
                  symbol: "keyboard", tile: .tileNeutral, tier: .more, page: "hints", steps: [
            TourStep(id: "hints", revision: 1,
                     title: "Press any button from the keyboard",
                     body: "Keyboard hints put a short label on every button, link and field in the window you're using. Type a label and Paneler presses that control, or puts the cursor in that field. Click the box below, then press the keys you want.",
                     changed: nil, symbol: "keyboard", figure: nil,
                     status: nil, control: .hintsShortcut, requires: nil,
                     cli: "paneler shortcuts set show-hints ctrl+opt+space", cliWhy: nil),
            TourStep(id: "agent-controls", revision: 1,
                     title: "Let your agent press buttons too",
                     body: "Your coding agent reads the same controls as text, with no screenshot: each one's label, kind and place. It presses one by its label or types into a field, with the permission Paneler already has.",
                     changed: nil, symbol: "keyboard", figure: nil,
                     status: nil, control: .agentControls, requires: nil,
                     cli: "paneler ui list --app Finder", cliWhy: nil),
        ]),
        TourTopic(id: "folders", title: "Folder jumping",
                  summary: "Send Open and Save windows straight to your folders.",
                  symbol: "folder", tile: .tileTeal, tier: .more, page: "folders", steps: [
            TourStep(id: "folder-jump", revision: 1,
                     title: "Jump to a folder when you open or save",
                     body: "While an app shows an Open or Save window, click a Finder window and the Open or Save window goes to that folder. A shortcut lists your open, favorite and recent folders to pick from instead. It works in apps that use macOS's own Open and Save windows, and it is off until you turn it on.",
                     changed: nil, symbol: "folder", figure: nil,
                     status: nil, control: .folderJump, requires: nil,
                     cli: "paneler folders set --enabled on", cliWhy: nil),
        ]),
        TourTopic(id: "updates", title: "Updates",
                  summary: "Paneler keeps itself up to date.",
                  symbol: "arrow.down.circle.fill", tile: .success, tier: .more, page: "general", steps: [
            TourStep(id: "auto-update", revision: 1,
                     title: "Updates install by themselves",
                     body: "Paneler looks for a new version every hour, downloads it in the background and restarts into it once nobody has used the Mac for two minutes. Your shortcuts keep working. Turn it off to be asked first.",
                     changed: nil, symbol: "arrow.down.circle.fill", figure: nil,
                     status: nil, control: .updates, requires: nil,
                     cli: "paneler updates set --install on", cliWhy: nil),
        ]),
        TourTopic(id: "changelog", title: "Changelog",
                  summary: "What changed in each release.",
                  symbol: "clock.arrow.circlepath", tile: .tileNeutral, tier: .more, page: "changelog", steps: [
            TourStep(id: "changelog", revision: 1,
                     title: "See what changed in each release",
                     body: "The Changelog page lists every release, newest first: the day it shipped and what it changed, each line linked to the pull request behind it. It is built from Paneler's release history, so it never falls behind.",
                     changed: nil, symbol: "clock.arrow.circlepath", figure: nil,
                     status: nil, control: nil, requires: nil,
                     cli: "paneler changelog list --limit 3", cliWhy: nil),
        ]),
        TourTopic(id: "sync", title: "Sync between Macs",
                  summary: "Share your positions through a folder you sync.",
                  symbol: "arrow.triangle.2.circlepath", tile: .tileNeutral, tier: .more, page: "general", steps: [
            TourStep(id: "sync", revision: 1,
                     title: "Share your positions between Macs",
                     body: "Everything Paneler knows is in one file, paneler.json. Pick a folder your sync service keeps, like iCloud Drive or Dropbox, and every Mac that picks the same folder shares your positions and layouts. macOS shows a folder picker.",
                     changed: nil, symbol: "arrow.triangle.2.circlepath", figure: nil,
                     status: nil, control: .syncFolder, requires: nil,
                     cli: "paneler sync folder ~/Dropbox/Paneler", cliWhy: nil),
        ]),
        TourTopic(id: "health", title: "Health",
                  summary: "What can stop a shortcut, and how to fix it.",
                  symbol: "stethoscope", tile: .tileRose, tier: .more, page: "health", steps: [
            TourStep(id: "health", revision: 1,
                     title: "When a shortcut does nothing",
                     body: "Health checks everything that can stop a shortcut: the permission, paneler.json, shortcuts another app holds, displays with no name, and positions with no place on a display. Each problem comes with the button or command that fixes it.",
                     changed: nil, symbol: "stethoscope", figure: nil,
                     status: nil, control: .openHealth, requires: nil,
                     cli: "paneler doctor", cliWhy: nil),
        ]),
        TourTopic(id: "import", title: "Import from BetterTouchTool",
                  summary: "Bring your window actions over, with their shortcuts.",
                  symbol: "square.and.arrow.down.fill", tile: .tileNeutral, tier: .more, page: "positions", steps: [
            TourStep(id: "import-btt", revision: 1,
                     title: "Bring your BetterTouchTool snapping over",
                     body: "Paneler turns the window actions in a BetterTouchTool preset into positions, with their shortcuts, and lists what it skipped. Export a preset from BetterTouchTool, then choose it here. The command can also ask BetterTouchTool directly, and macOS asks once whether your terminal may.",
                     changed: nil, symbol: "square.and.arrow.down.fill", figure: nil,
                     status: nil, control: .importBTT, requires: nil,
                     cli: "paneler import btt", cliWhy: nil),
        ]),
    ]

    /// What a Mac that finished the welcome before the tour existed has seen:
    /// step id to revision (Tour/tour.json's seenBeforeTour).
    public static let seenBeforeTour: [String: Int] = [
        "welcome": 1,
        "accessibility": 1,
        "ready-made": 1,
        "your-own": 1,
        "agent": 1,
        "open-at-login": 1,
        "layouts": 1,
        "name-displays": 1,
        "sync": 1,
        "health": 1,
        "import-btt": 1,
    ]
}
