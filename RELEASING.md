# Releasing Paneler

Every merge to `main` that changes the app ships a release. `.github/workflows/release.yml` runs the tests, bumps the version, tags it, builds, signs, notarizes and staples the app, publishes the GitHub Release (zip, SHA256SUMS, Homebrew cask, Sparkle appcast), and updates the Homebrew tap. Merges that touch only docs, tests or CI (`paths-ignore`) don't release. Nobody tags or clicks anything.

It works the same way as betterlink's, and uses the same Apple credentials: the Developer ID certificate and the notarization key belong to the team, not the app. Paneler has its own Sparkle update key.

## One-time setup

Run these on the Mac that holds the Developer ID certificate, from a Paneler checkout, signed in to `gh` as the repository owner.

1. **Developer ID certificate**: export it from Keychain Access as a `.p12` with a password (betterlink's RELEASING.md part 1, step 5, says how). You can reuse the one you exported for betterlink.
2. **Notarization key**: the `AuthKey_XXXXXXXXXX.p8` from App Store Connect, its Key ID and Issuer ID (betterlink's RELEASING.md part 2). The same key works for every app on the team. If App Store Connect won't make a key (its API page errors), notarize with an Apple ID on the team and an app-specific password from account.apple.com instead: the script asks which, checks it with Apple, and stores `NOTARY_APPLE_ID` and `NOTARY_PASSWORD` in place of the three key secrets.
3. **Update key and secrets**: `bash scripts/set-release-secrets.sh`. It creates the `release` environment (main only), stores the certificate, its password, the signing identity and the notarization key, and makes Paneler's Sparkle key at `~/Desktop/paneler-update.key`. It prints the public key: put it in `Info.plist` as `SUPublicEDKey` in a PR. Save the key file in your password manager; without it no update can ever reach installed copies.
4. **Homebrew tap**: `bash scripts/set-release-secrets.sh --auto-release` adds a deploy key that can write to `wkoutre/homebrew-tap`, in its own `homebrew-tap` environment.
5. **Release bot and rulesets**: install the release bot GitHub App on this repository, then run the shared hardening script with `--repo wkoutre/paneler` (the bot's id, client id and key as for the other repos). It lets the version job push its bump commit through the `main` rulesets.

## Cutting a release

Merge a PR. The version job bumps the patch version (or releases `Info.plist`'s version as is when a PR set a new one with `scripts/set-version.sh minor`), commits `paneler X.Y.Z [skip ci]`, and tags it. The release job then waits on the `release` environment and ships.

A failed run: fix the cause, then **Re-run failed jobs**. A rerun reuses the version the first attempt tagged.

## Dry run

**Actions › release › Run workflow** with **publish** unchecked builds and zips an unsigned copy, never sees the signing secrets, and publishes nothing.
