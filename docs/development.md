# Development

Awaaz Dev runs beside Awaaz. Coordinate any restart with the person using this Mac because `script/run.sh` quits the running Dev app and opens `dist/Awaaz Dev.app`.

Use `script/check.sh` for compile checks and `script/build.sh` to prepare Awaaz Dev for live verification. See [testing](testing.md) for evidence and [the release guide](releasing.md) for the installed app.

Each SwiftPM scratch folder holds a full build. Reuse the worktree's `.build` where possible and remove extra scratch folders you created when finished.

After running `script/package-model.sh`, commit the generated pin and use the release commands it prints to upload the matching archive.
