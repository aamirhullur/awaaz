# Privacy

The Privacy page states where the person's data lives and lets them take all of it out or delete all of it. Export everything writes the takes, their audio, meeting transcripts, the dictionary and the fixes to a folder. Delete everything asks first, then removes takes, their sealed audio, pending fixes and meetings.

## Sub-features

- `privacy-facts` shows facts that are present and point at this store.
- `privacy-export` writes `<stamp>-awaaz-export/` with `takes.json`, `meetings.json`, `dictionary.json`, `fixes.json` and one `.m4a` per take that kept audio.
- `privacy-delete` asks for confirmation. Confirming deletes takes and meetings, Today reads `Nothing said yet today`, and no sealed take audio is left.
- `privacy-delete-cancel` keeps the takes.

## How to get to it (user POV)

- Choose Privacy in the sidebar. Export everything is `privacy.exportAll`, and Delete everything is `privacy.deleteAll`.

## Driving it with the E2E harness

Preconditions:

- The fixture store, with one take carrying audio (`E2EFixture.audioTakeID`).
- For export, launch with `withApp(arguments: { root in [E2EMode.exportFlag, root.appending(path: "export").path(percentEncoded: false)] })` and create that folder first. Export then writes there with no panel.
- Suite `E2E.Privacy` in `Tests/AwaazE2ETests/PrivacyTests.swift`.

- **Export.** Run `drive.sh --i-am-away --filter 'Privacy/exportEverythingWritesTheArchive'`. After `app.show(.privacy)` and pressing `privacy.exportAll`, a folder ending in `-awaaz-export` appears under `roots/<test>-<appearance>-<id>/export/`. It holds `takes.json` with as many entries as the fixture has takes, `meetings.json` with an empty array for this fixture, `dictionary.json`, `fixes.json`, and `E2E00000-0000-4000-8000-000000000006.m4a`.
- **Read the side effect.** After the run, and before cleanup, list `.build-e2e/artifacts/<stamp>/roots/*/export/*-awaaz-export/` and check `takes.json` and `meetings.json` with `python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))))' <path>/takes.json` and the same command for `<path>/meetings.json`.
- **Delete.** Use `deleteEverythingAsksThenEmptiesTheThrowawayStore`. Pressing `privacy.deleteAll` opens `privacy.deleteAll.sheet`. After `privacy.deleteAll.sheet.confirm`, `privacy.deleteAll` and `privacy.exportAll` turn off. Today's `today.headline` reads `Nothing said yet today` with no `today.take` rows, and `roots/<test>-<appearance>-<id>/store/takes/` is empty.
- **Cancel delete.** Use `cancellingDeleteEverythingKeepsTheTakes`.
- **Facts.** Use `factsArePresentAndPointAtTheThrowawayStore`.
- **Proof.** Screenshot the Privacy page after the action, and record the listing of the export folder or of the emptied `store/takes/` in the report.

## Gotchas

- Without `--e2e-export`, Export shows a save panel, which the background harness cannot drive. Always pass the flag.
- The export folder lives in `roots/`, which cleanup deletes. Read or copy what you need into the evidence folder (for example `tests/<test>-<appearance>/export-listing.txt`) before running `cleanup.sh`.
- Delete everything acts on the throwaway store only. Never verify it against Awaaz Dev's real store.
