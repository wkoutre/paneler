# Security policy

Paneler holds the macOS Accessibility permission, which lets it move and resize other apps' windows, read their titles and controls, and press those controls (keyboard hints and `paneler ui`). Folder jumping (off by default) and `paneler folders jump` also type into macOS's Open and Save windows to send them to a folder. A bug that lets another user drive Paneler, change `paneler.json`, or make Paneler press or type in an app it protects is a security bug.

## Reporting a vulnerability

Please report it privately, through GitHub (the repository's **Security** tab, **Report a vulnerability**) or by email to nick@simplyautomated.io. Don't open a public issue.

Include the Paneler version (`paneler --version`), your macOS version, and the steps or `paneler.json` that show the problem, with anything private removed.

Expect a reply within a week. Fixes ship in the next release, and the advisory credits you unless you ask otherwise.

## Supported versions

Only the latest release gets security fixes.

## How Paneler limits what it can do

- The `paneler` command reaches the app over a Unix socket in Paneler's settings folder, created `0600`, and the app checks each caller's user id (`getpeereid`). Requests are capped in size and time.
- `paneler.json` is written atomically and `0600`. Paneler refuses to load one owned by another user or writable by anyone else.
- Keyboard hints, `paneler ui` and folder jumping never press, click or type in System Settings, permission and password prompts, Keychain Access, Passwords, the login window or Paneler itself (`ProtectedApps` in `Sources/PanelerCore/UIControls.swift`), so Paneler can't be the way a program grants itself a permission. A click is sent only when the control's own app is the one under the pointer.
- Folder jumping sends keys (⌘⇧G and Return) only while the window's app is in front and its Open or Save window has the focus (Return only while the Go to Folder field itself has the keyboard), and never presses Open, Save or Cancel. Its click watcher is listen-only and runs only while folder jumping is on.
- Chrome and Electron apps' web accessibility is turned on only while Paneler reads them and turned off again after, never left on.
- Paneler reads window titles and controls only to list them to you or your agent. It sends nothing anywhere: the only network request is Sparkle's update check, which verifies each update's EdDSA signature and Apple's notarization before installing.

## Accepted risks

Another program already running as you can talk to the socket or edit `paneler.json`, and so can move your windows, and press buttons or type in your other apps (outside the protected ones above) through `paneler ui`. That is what lets your coding agent use your apps. Such a program could do the same with its own Accessibility permission request; Paneler doesn't try to defend against your own user beyond keeping it out of the apps that guard permissions.
