## What changes

<!-- What someone using Perch sees or can do now, in a sentence or two. The PR title becomes the release note. -->

## Why

## Testing

- [ ] `make test`
- [ ] `make test-cli` (if `cli/` or a command changed)
- [ ] `make test-live` on a test Mac (if PerchSystem, the app, or frame math changed)
- [ ] Anything run by hand used `PERCH_HOME` set to a temporary folder

## Checklist

- [ ] Anything new in the GUI has its `perch` command, with the same name
- [ ] No network code added (Sparkle's update check is the only one)
- [ ] README and schema/perch.schema.json updated if perch.json or behavior changed
