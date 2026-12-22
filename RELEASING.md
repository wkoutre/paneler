# Releasing Paneler

Every merge to `main` that changes the app ships a release. `.github/workflows/release.yml` picks the next version from the tags, runs the tests while it builds, signs, notarizes and staples the app, publishes the GitHub Release (zip, SHA256SUMS, Homebrew cask, Sparkle appcast; publishing makes the tag), and updates the Homebrew tap. Merges that touch only docs, tests or CI (`paths-ignore`) don't release. Nobody tags or clicks anything.

It works the same way as betterlink's, and uses the same Apple credentials: the Developer ID certificate and the notarization key belong to the team, not the app. Paneler has its own Sparkle update key.

## One-time setup

Run these on the Mac that holds the Developer ID certificate, from a Paneler checkout, signed in to `gh` as the repository owner.

1. **Developer ID certificate**: export it from Keychain Access as a `.p12` with a password (betterlink's RELEASING.md part 1, step 5, says how). You can reuse the one you exported for betterlink.
2. **Notarization key**: the `AuthKey_XXXXXXXXXX.p8` from App Store Connect, its Key ID and Issuer ID (betterlink's RELEASING.md part 2). The same key works for every app on the team. If App Store Connect won't make a key (its API page errors), notarize with an Apple ID on the team and an app-specific password from account.apple.com instead: the script asks which, checks it with Apple, and stores `NOTARY_APPLE_ID` and `NOTARY_PASSWORD` in place of the three key secrets.
3. **Update key and secrets**: `bash scripts/set-release-secrets.sh`. It creates the `release` environment (main only), stores the certificate, its password, the signing identity and the notarization key, and makes Paneler's Sparkle key at `~/Desktop/paneler-update.key`. It prints the public key: put it in `Info.plist` as `SUPublicEDKey` in a PR. Save the key file in your password manager; without it no update can ever reach installed copies.
4. **Homebrew tap**: `bash scripts/set-release-secrets.sh --auto-release` adds a deploy key that can write to `wkoutre/homebrew-tap`, in its own `homebrew-tap` environment.
5. **Release bot and rulesets**: install the release bot GitHub App on this repository, then run the shared hardening script with `--repo wkoutre/paneler` (the bot's id, client id and key as for the other repos). The dependabot job merges with its token. Releases don't use it: they commit nothing to `main`.

## Cutting a release

Merge a PR. The version is the newest tag's patch plus one (`scripts/release-version.sh`), or `Info.plist`'s version when a PR raised it above every tag with `scripts/set-version.sh minor`. Nothing is committed to `main`: `Info.plist` is only a floor, so a local `make build` shows the floor, not the latest release. The build runs beside the tests and uploads a **draft** release that no installed copy sees; once both pass, the draft is published and GitHub creates the `vX.Y.Z` tag on the tested commit.

A failed run opens a `release-failure` issue with a link to it, and leaves no tag, only the draft. Fix the cause, then **Re-run failed jobs**; the rerun, or the next merge, ships the same version number and replaces the draft's files. The next release that ships closes the issue. If publishing itself was refused because `main` moved while the release changed a workflow file, a rerun keeps failing: use **Actions › release › Run workflow** with publish checked, which ships from the new tip.

## Dry run

**Actions › release › Run workflow** with **publish** unchecked builds and zips an unsigned copy, never sees the signing secrets, and publishes nothing.
