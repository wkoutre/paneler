# Security policy

Perch holds the macOS Accessibility permission, which lets it move and resize other apps' windows and read their titles. A bug that lets another program or user drive Perch, change `perch.json`, or make Perch do anything beyond moving windows is a security bug.

## Reporting a vulnerability

Please report it privately, through GitHub (the repository's **Security** tab, **Report a vulnerability**) or by email to nick@simplyautomated.io. Don't open a public issue.

Include the Perch version (`perch --version`), your macOS version, and the steps or `perch.json` that show the problem, with anything private removed.

Expect a reply within a week. Fixes ship in the next release, and the advisory credits you unless you ask otherwise.

## Supported versions

Only the latest release gets security fixes.

## How Perch limits what it can do

- The `perch` command reaches the app over a Unix socket in Perch's settings folder, created `0600`, and the app checks each caller's user id (`getpeereid`). Requests are capped in size and time.
- `perch.json` is written atomically and `0600`. Perch refuses to load one owned by another user or writable by anyone else.
- Perch reads window titles only to list them to you or your agent. It sends nothing anywhere: the only network request is Sparkle's update check, which verifies each update's EdDSA signature and Apple's notarization before installing.

## Accepted risks

Another program already running as you can talk to the socket or edit `perch.json`, and so can move your windows. That program could do the same with its own Accessibility permission request; Perch doesn't try to defend against your own user.
