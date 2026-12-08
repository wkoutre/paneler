## What changes

<!-- What someone using Paneler sees or can do now, in a sentence or two. The PR title becomes the release note. -->

## Why

## Tour

<!-- docs/tour.md. Either this PR changes Tour/tour.json (say what: a new step, a raised revision, reworded), or it says why the tour stays as it is, for example "Tour: none, a fix in frame math; nothing new to show." The tour check reads the last Tour: line. -->

Tour:

## Testing

- [ ] `make test`
- [ ] `make test-cli` (if `cli/` or a command changed)
- [ ] `make test-live` on a test Mac (if PanelerSystem, the app, or frame math changed)
- [ ] Anything run by hand used `PANELER_HOME` set to a temporary folder

## Checklist

- [ ] Anything new in the GUI has its `paneler` command, with the same name
- [ ] No network code added (Sparkle's update check is the only one)
- [ ] README and schema/paneler.schema.json updated if paneler.json or behavior changed
