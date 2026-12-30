# InsFix release runbook

Run commands from the checkout root. For a local build follow [Build from a fresh clone](../README.md#build-from-a-fresh-clone). Keep original and rebuilt game DLLs private. Clients through build 43 require [manual migration](../README.md#install-insfix).

Build 47 introduces a signed inventory and automatic helper upgrades. Users of dev builds 44–46 need to replace `InsFix.exe` once, keep `.insfix` and run the new helper. Their existing receipts, backups and rollback journals are readable. The older in-game reader rejects archives over 12 MiB, so direct those users to the standalone installer for the transition.

## Before making a repository public

Review the history and branches that will become visible. Deleting a file from a branch tip leaves earlier copies in Git history. If that history contains private working notes, publish from a reviewed source snapshot into a clean repository. Check that the public default branch shows the current installer instructions. Confirm that the repository and latest-release URLs used by the client and helper will still resolve.

## Inspect release state

Run `python3 update/pipeline.py status` to see the checkout version and commit, local dev manifest, selected bundle, payload hash and signature progress. This reads local files only. It cannot confirm what a running server, GitHub or an installed game is using. A selected bundle can remain after promotion. A changed commit or news file makes it stale for another promotion. Run verify separately for the full client test.

## First use

- Use the normal 32-bit client build environment, Python with cryptography, GCC with 32-bit libraries, Rust 1.92.0 with `rustup target add i586-unknown-linux-gnu`, and the checked-in public header. Official releases also require the local records described below. Install Cargo, `rustup target add i686-pc-windows-gnu` and the MinGW-w64 i686 GCC and binutils toolchain on PATH. Run `(cd updater && cargo fetch --locked)` once to cache the dependencies. Hardware signing uses fido2-token, fido2-assert and setsid. Keep enrollment records local.
- Restart any old instance of `python3 update/serve.py` once to load the new handler. It requires a promoted patch release. Stop old servers that can still serve legacy DLL packages. For a LAN release, export `INSFIX_DEV_HOST` as the machine's IPv4 address before preparation and use the same value during signing, verification, promotion and serving. The default is loopback for local tests. The server checks the signed package URL against that setting. Changing the signed URL requires a new signature.
- Allocate a fresh integer and display label in update/VERSION for changed payloads. The deterministic ZIP format changes archive bytes relative to earlier releases, even for the same DLL. **Versions 45 and 46 already have signed local releases.** Reusing the same integer for identical ZIP bytes is supported when promoting dev to GitHub.
- For ordinary GitHub releases, prepare a clean dev commit with the intended version and source changes, push it, and provide the final changelog as root `CHANGES.txt` or a file outside the checkout. Use `GH_TOKEN` or `GITHUB_TOKEN` in the publishing environment with permission to publish releases. The pipeline no longer reads a plaintext credentials file. Private GitHub assets are unavailable to an anonymous game client.

## Review updater changes

All release modes check [the reviewed helper inputs](helper_review.json) before and after packaging. Signing, verification and promotion reject a different baseline or changed sources. Prepare old pending bundles again. Build number and display label changes are allowed. The generated discovery URLs, signing keys and transition history are covered, so review planned transitions too.

For a game-only change, investigate any difference and restore the reviewed updater inputs. To inspect a deliberate updater or toolchain change, use the release environment and compare a candidate baseline in a temporary directory.

```sh
review_dir=$(mktemp -d)
python3 update/helper_review.py > "$review_dir/helper_review.json"
diff -u update/helper_review.json "$review_dir/helper_review.json"
(cd updater && cargo test --locked)
python3 update/check_windows.py
```

Review the actual source and dependency diff. The Windows rehearsal uses MinGW, Wine, synthetic game files, a disposable prefix and software test keys. It installs N−1, changes tracks through the Windows adapter, checks cancellation and launch failure, hands off to N, restores a lost helper, rejects a truncated receipt, rolls back and forward, then upgrades N to N+1 from an offline bundle. Check the exact packaged helper and its stable discovery separately before shipping. Only adopt the candidate baseline with the reviewed changes after testing. Rerun the offline suites with the new baseline before signing.

This comparison catches accidental changes in the updater tree, embedded notices, generated header and reported tool versions. It does not attest to compiled bytes, environment overrides, external Cargo configuration or build caches. Use a trusted release environment. A reviewed baseline cannot guarantee the next update will succeed.

## Public verification and maintainer signing

The normal build reads the two public keys and credential IDs in [upd_embed.h](../patch/upd_embed.h), regenerating the version and endpoints from source. The Rust helper reads that same header. No enrollment directories are required for local builds, offline tests or build comparisons.

The release pipeline requires both enrolled public records in the ignored `update/keys/fido-a/` and `update/keys/fido-b/` directories. It checks them against the tracked keys before the official build, signing and verification. Keep enrollment directories local. Replacing a key requires a [transition release](#transition-releases-and-key-recovery).

## Build once and reuse

For a build you want to test before staging, choose a new directory outside the checkout. Use a full build for releases. A client-only build is useful for local development.

```sh
python3 patch/build_all.py --client-only --out /tmp/insfix-client
python3 patch/build_all.py --models /path/to/game --out /tmp/insfix-full
```

Both include the client, Home page, embedded resources, [LICENSE](../LICENSE), [third-party notices](../THIRD_PARTY_NOTICES.txt), generated headers, logs and a local build.json receipt. The full build adds the three outer DLLs, playlists and lobby layout. Keep the folder private. It contains build metadata. The receipt detects accidental changes and assumes a trusted local build directory.

## Package format

The producer checks the full build receipt and the original DLL hashes against the ledger. It builds the 32-bit Rust helper using the verified public key header and locked dependencies. `INSFIX_PRISTINE` selects the stock input directory during preparation, verification and promotion. Use the same inputs for each step.

Every stable or LAN release includes `InsFix.exe`, `VERSION_NUMBER.zip`, `THIRD_PARTY_NOTICES.txt`, `manifest.json`, `manifest.json.insig`, `news.json` and `news.json.insig`, plus a signed manifest pair per update channel. The signed manifest covers the entire stored ZIP. The standalone `InsFix.exe` is copied byte for byte from that ZIP. Users must trust the initial download from the project’s release page. The updater checks the exact signed manifest, size and SHA-256 before reading the package or starting a successor.

### Change the managed files

Edit [files.txt](files.txt), one lowercase game-root path per line. Add each loose asset to the checkout at that path. Delete its line to retire it. The full build copies the selected assets and fingerprints the list and inputs. The list is authoritative for package contents. Keep client dependencies such as Home and embedded menu resources in sync with the corresponding code.

- The publisher writes `insfix.json` as the first member, containing `format` 2 and the ordered `files` array. A path ending in `.dll` maps to a stock-relative patch, for example `patches/bin/engine.ifd`. Other members use their listed names. The last three entries are `LICENSE`, `THIRD_PARTY_NOTICES.txt` and `InsFix.exe`. No full game DLLs are shipped.
- [Producer checks](../patch/release_inputs.py) and [installer checks](../updater/src/layout.rs) allow game assets under selected `insurgency/` directories. The inventory excludes `cfg`, arbitrary executables, links and Windows path aliases. Add a verified builder with pinned original hashes before introducing a new DLL. Keep [the legacy layout](../updater/legacy-paths.txt) unchanged for old receipts.
- Updates journal the union of the previous and incoming paths. Newly managed files get backups before replacement. Retiring an unmodified file restores its original bytes or removes it if originally absent. Unexpected changes to a retired file stop installation. Files outside both inventories are left alone.
- Current format limits are 4,096 paths of at most 200 ASCII characters, a 1 MiB inventory, a 32 MiB helper and a 32 MiB original or output DLL. The signed archive size is an unsigned 32-bit field. The helper streams large downloads and stages files on disk. Leave space for the incoming and previous releases, extracted files, originals and recovery journal. The Python publisher still assembles the ZIP in memory.
- [IFD1](delta.py) starts with the four magic bytes, original and output sizes as little-endian u32 values, then both SHA-256 digests. Resize a copy of the verified original with zero padding or truncation. Apply ordered, non-overlapping runs of little-endian u32 offset and length followed by changed bytes. Verify the output hash. A patch must be smaller than one quarter of its original. A large change needs review before release.

### Upgrade the updater

The game checks the signed offer on click. Up to 12 MiB, WinHTTP downloads the ZIP before exit. Above that threshold, only the signed request is passed to the helper. It downloads from the signed URL after exit. Both paths verify the archive before use. The standalone path uses the configured GitHub release.

Clients discover the manifest and its signature under `releases/latest/download/`. The signed GitHub manifest names the ZIP under its own tag, for example `releases/download/v47/47.zip`. Keep earlier tags and assets available so a queued download can finish after another release becomes latest. LAN offers still use the numbered ZIP at the configured dev address.

For a release newer than both the running helper and the installed game, Windows can start a different helper carried inside the verified package. The old helper reads the stored `InsFix.exe` member before interpreting the new inventory. The successor waits for its parent to exit, rechecks the signature, version and its own bytes, and applies the release. It replaces the root helper after game file verification. Before replacement the running successor reopens the installed receipt under the next launch’s verification policy, compares its signed executable with the running image and verifies a temporary copy before renaming it. Failure at these checks restores game files through the journal and leaves the original helper in place. A later journal finalization error can leave the verified newer helper beside rolled-back game files. Game rollback leaves the newer helper in place. A completed staging executable is cleaned up on the next invocation.

Preserve a path from existing clients when changing formats. Keep a signed manifest old clients understand, an address they can reach, a stored `InsFix.exe` member, the parent handoff arguments and compatible readers for previous receipts and backups.

### Transition releases and key recovery

An ordinary release stays on the current update channel. Use a transition when a future release will need a new reader, an installation migration or a different pair of signing keys. The transition itself must work with both generations. Build 47 starts on channel 0. The current pair `g0-manifest.json` and `g0-manifest.json.insig` initially duplicates the ordinary release manifest. The game and standalone helper use the channel compiled into their public header.

1. Increment [VERSION](VERSION) and set the new label. Keep the previous public header in place until the next step. For key rotation, retain one working enrolled key, back up the local enrollment records and replace the other slot's records with those of a newly enrolled credential. Check the replacement public key, credential ID and relying party before proceeding.
2. Run **one** of the following commands before regenerating the header. Both commands update only the public header and menu label. Neither signs nor publishes.

   ```sh
   python3 update/pipeline.py transition --rotate
   # For a transition without a key change
   python3 update/pipeline.py transition
   ```

3. Review `patch/upd_embed.h`, `patch/upd_label.inc` and `update/VERSION`. The new channel number equals the transition build. Each `UPD_BEFORE` entry records the previous public credentials and their exclusive upper build boundary. The installer uses this history only to verify saved receipts. New downloads, helper handoffs and announcements use the active pair. Keep older entries when adding another transition.
4. Follow the normal build, review and signing [steps](#steps). Sign **every document of the transition** with the key shared by the old and new builds. Test on dev first, including the oldest supported installation. Publish that same transition to GitHub before advancing to a higher public version. Subsequent releases can use either current key. To replace both keys, complete two separate transitions, retaining one shared key each time.
5. Preserve the signed pairs under `update/generations/transitions/{dev,github}/BUILD/`, the corresponding numbered ZIPs under `update/generations/patches/` and the tagged GitHub releases. Back up the local generations separately from the repository. If moving to a fresh checkout, restore the archives before release preparation. The original transition's `manifest.json` and `manifest.json.insig` are the two archive files for each destination. Keep the signed LAN address stable. The pipeline stops for missing or invalid prior routes or a changed LAN package.

For example, if build 48 starts channel 48, the channel 0 pair stays pinned to build 48 on every later release. The channel 48 pair advances normally. A player on 47 can accept one update, exit the game and let the Windows helper install 48, then check channel 48 for any further steps. A later transition repeats this process. Every step verifies its own offer, commits a working installation and keeps one rollback point. If a later download fails, run Update again from the last installed build. Explicit `--bundle` installs stay offline and apply only the supplied release.

If one hardware key is lost, the surviving key can authorize the replacement. If both are unavailable before a transition is signed, existing clients cannot establish new trust automatically. Distribute a manually verified replacement with compatible receipt readers. A rotation cannot revoke trust on installations that have yet to receive it.

## Distribution notices

Check the [asset inventory and open permission questions](../DISTRIBUTION.md) before publication. Keep the [installation warnings](../README.md) visible before download. The ZIP includes the complete BSD license in its comment and as a file. Both the ZIP and the standalone helper carry the project license and dependency notices. The helper prints them with `InsFix.exe --licenses`. The publisher verifies the embedded texts, compares the ZIP copies with the checkout and extracts a separate notices asset for both destinations. Changing the texts changes the package digest.

After dependency or toolchain changes, use the release Rust toolchain with its rust-docs component, the locked Cargo cache and the runtime license file from the MinGW-w64 toolchain used to link the installer.

```sh
(cd updater && cargo fetch --locked)
python3 update/notices.py --mingw /path/to/COPYING.MinGW-w64-runtime.txt --write
python3 update/notices.py --mingw /path/to/COPYING.MinGW-w64-runtime.txt
```

The second command checks reproducibility. Review new or changed terms, copyright statements and additional notice files before committing the generated text. The publisher checks the Cargo.toml and Cargo.lock fingerprint. Toolchain notices and licensing decisions still need human review.

## Reuse a build

Append `--build DIR` to either preparation command to reuse a full private game build. For example, `python3 update/pipeline.py dev --build /tmp/insfix-full` and later `python3 update/pipeline.py all CHANGES.txt --build /tmp/insfix-full` use the same game outputs. The helper is built separately during preparation. Keep the toolchain and source fixed if reusing a version. Each plan needs its own signature checks. Input files, generated headers, public keys, version, resources and DLL hashes must match.

Use `python3 update/pipeline.py inventory --build /tmp/insfix-full` for an inventory of the selected files.

## Announcements

Publish a plain-text post independently of game builds. Start with the current public history in [news.json](news.json). Write the body in a UTF-8 file, then choose one destination. The example prepares a public post. It adds the preparation date and title above the existing posts.

```sh
python3 update/pipeline.py news github "Community event" MESSAGE.txt
python3 update/pipeline.py news status
cat update/staging/pending-news/news.json
python3 update/pipeline.py news sign /dev/hidrawN
python3 update/pipeline.py news verify
```

Use the actual signing device. Review the whole feed, including earlier posts, before signing. One assertion covers the feed for both destinations. **Only when authorized to publish**, run `python3 update/pipeline.py news promote`. No game build, new ZIP, release tag or change to VERSION is involved. The ordinary release commands have a separate pending bundle.

| Destination | Effect of news promotion |
| --- | --- |
| `github` | Publish to the dedicated `insfix-news` branch. The first promotion creates it. |
| `dev` | Preview on an existing signed LAN release. Reuse its exact manifest and package. The preview leaves the public history file alone. |
| `all` | Publish to GitHub and switch the existing LAN feed. |

To correct, reorder or remove posts, edit `update/news.json` and omit both the title and message file when preparing. For example, `python3 update/pipeline.py news github` stages the edited list exactly in file order. An empty posts list clears the feed. Public promotion saves the history to `update/news.json`. Review and commit it before preparing another release. Retry an interrupted promotion with the same pending bundle. If the source history changed, review the current posts and prepare again.

GitHub publishing uses `GH_TOKEN` or `GITHUB_TOKEN` with repository contents write access. The branch contains only `news.json` and `news.json.insig`. The publisher advances both in one commit and refuses unrelated files or a non-fast-forward change. Anonymous clients need public access. Allow for GitHub caching. Keep the branch separate from `main` and `dev`.

The client checks news at startup and on an update check. A verified LAN offer selects LAN news. Otherwise the client reads the GitHub feed even when no game release is available. A mismatched pair or failed download leaves the previous cache intact. Home polls a small local revision file every 500 ms and loads the full text only on the initial read or a change.

Feeds through 32 KiB keep the original detached signature. Larger feeds use a signed header in `news.json.insig` containing `IFN1`, a little-endian 32-bit byte count, the 64-character SHA-256 digest and a newline, followed by the assertion. The client verifies the header before allocating memory and checks the exact feed before displaying it. There is no editorial length limit. Hosting limits and available 32-bit game memory still apply. Older clients only see small feeds at their original URLs. They need the updated client and Home page for independent GitHub posts and larger feeds.

The ordinary `all` release command still prepends the changelog with the display label from [VERSION](VERSION), keeps a snapshot with the release and updates the same live branch. A regular `dev` build uses the checked-out history.

## Build numbers and publication lock

Fetch the release tags and synchronize signing history before allocating a number. Keep one authoritative copy of `update/generations/builds/` and back it up even for abandoned signatures. The pipeline checks local numeric tags, reservations and numbered archives. It requires history through v48 and a continuous sequence above it. Use the next integer. A retry of the highest reserved build must match the track and ZIP digest. A stable LAN build may graduate with identical bytes. The maximum unsigned 32-bit integer is reserved. Restore missing records before proceeding. The guard cannot see unpublished reservations on another machine.

GitHub promotions, including news-only changes, acquire a shared lock on the `insfix-publication` branch. Allow the publisher to create that branch and advance it by fast-forward. Keep it separate from code and feeds. Competing writers must run the updated publisher. The lock covers public writes. It does not coordinate offline signing, old scripts or manual GitHub edits.

Avoid editing a draft during promotion. The publisher checks assets and rereads the draft by ID immediately before publication. It compares the tag, target commit, title, notes and prerelease flag with the prepared bundle. After publication and on retries, it checks the public release, tag commit, asset digests and Latest before continuing to other feeds. These are separate API operations. If a final check fails, the release may already be visible. Inspect the public state before retrying. Never move a published tag.

On an interrupted publish, inspect the branch head and pending bundle. A busy lock has no timeout. **Confirm that every publisher has stopped** before running `python3 update/pipeline.py unlock-publication BUSY_COMMIT_SHA` with the exact current busy commit. A stale SHA is rejected. Inspect drafts, tags, Latest and feed state before retrying the same bundle. A failed response can follow a successful write.

Public news updates also check that remote history matches the starting history or the exact intended result. For explicit edits, start from the committed public history and leave edits uncommitted until promotion. If the history differs, reconcile it first.

## Emergency stable hotfix

First ship this reviewed updater and recovery tool through a regular stable `all` release. The old v48 tag lacks the baseline needed for both hotfix and prerelease promotion.

1. Identify a known-good public stable tag in the current compatibility generation. Start the `hotfix` branch from the latest compatible stable release. Keep its updater, signing history, release tools and current public news. Restore `patch/`, `insurgency/` and `update/files.txt` from the chosen good tag. Review any older client’s compatibility with the current helper.
2. Allocate a higher stable number across both tracks. Set a stable display label and regenerate the public header and label with the current keys and generation. Commit and push the reviewed `hotfix` branch. The workflow checks the clean pushed source against the pinned game tree except for generated build metadata.
3. Run `python3 update/pipeline.py hotfix vN CHANGES.txt` with the good tag as `vN`. This always builds from source. Inspect the pinned tag and commit in the plan, then use the ordinary `sign` and `verify` steps. Test the outgoing update on disposable stock and on the affected prerelease.
4. Only with publication authorization, use `promote`. It verifies the remote tag, hotfix branch head and compatible stable updater, publishes stable, checks Latest and updates news and LAN. Retry the same bundle after interruption. Reconcile the new tag, version and news with dev before the next release. Never move an existing tag to repair a build.

## GitHub prereleases

First ship the track-aware helper on stable using `all`. GitHub prerelease promotion requires the same reviewed helper baseline at the commit tagged by Latest. Changes to updater code, compatibility generation, toolchain or signing history must ship on stable first. Use one publisher across machines and keep a backup of `update/generations/builds/`. Signing reserves a number locally even if interrupted. A stable LAN test can reuse its identical bytes for `all`. Never reuse a prerelease number or convert its tag to stable.

1. Use a fresh higher integer across all tracks and a label ending in `-pre.N`, for example `1.1.0-pre.1`. Review the number before signing and leave room for a recovery build. Start from a clean pushed dev commit as for a stable GitHub release.
2. Run `python3 update/pipeline.py prerelease CHANGES.txt` with the same build inputs as below. The optional `--build DIR` accepts a verified full build. Inspect the plan, release notes and `prerelease/manifest.json`. The signed trailing fields identify the prerelease track and current numeric generation. The ZIP remains at `releases/download/vN/N.zip`.
3. Use the usual `sign DEVICE` and `verify` commands. One assertion covers the manifest. The game reader must reject it at the stable URL even with a valid signature. The standalone verifier tests refusal by default, opt-in installation, opt-out, receipt verification and removal.
4. Only when authorized, use `promote`. It publishes a GitHub prerelease with Latest disabled. Five assets include the helper, numbered ZIP, notices and manifest pair. It verifies unchanged Latest and anonymous downloads, then commits just the active generation's signed pair on `insfix-prerelease`. No LAN, transition archives or announcement feed changes. The changelog appears in GitHub release notes.
5. If the feed step fails, the prerelease may already be public. Retry the unchanged bundle after checking the remote state and allowing for caching. A previous feed can remain visible until the new pair propagates. Withdrawal cannot revoke queued signed copies. For a broken preview issue a higher corrected build.

The game keeps LAN priority. Both GitHub paths require a verified stable offer first. Only opted-in installations fetch the optional pair at `refs/heads/insfix-prerelease/gG-manifest.json` and its signature on raw.githubusercontent.com. A failed optional check retries once then falls back to stable. When stable has no newer build, two HTTP 404 responses for the optional manifest show **No prereleases available** in the game. Missing signatures, invalid pairs and network errors keep the retry button available. A same-number conflict stops the update. A signed stable bridge upgrades a previous generation before the next lookup. `recover` stops after one stable step, so repeat after a bridge if necessary. It still requires a working installer and readable installation state.

The game and helper share `.insfix/track` under the installation lock. Only the exact bytes `prerelease\n` enable previews. A missing or malformed selection defaults to release. Repair and rollback preserve the selection. Uninstall resets it before committing removal. Use the [track commands](../README.md#optional-experimental-builds) for changes. The in-game setting is under Settings → Game → InsFix. A change cancels an outstanding click and checks the new track on a worker. A single waiting process consumes the remaining request at exit.

## Steps

For stable releases and LAN tests, follow the steps below.

1. Prepare **one** destination plan. By default both commands use `INSFIX_MODELS` to build all four DLLs in a private temporary directory, stage output under update/staging and select the pending bundle. Neither publishes. Dev copies the current news. All prepends the supplied changelog and also targets dev.

   ```sh
   export INSFIX_MODELS=/path/to/insurgency2/insurgency
   python3 update/pipeline.py dev
   # Or, for both destinations
   python3 update/pipeline.py all CHANGES.txt
   ```

2. Inspect `update/staging/pending/plan.json`, news.json and each target's manifest.json. Check destination, commit, version, URLs and text. Sign in a terminal with one enrolled hardware key. Use the actual device returned by fido2-token. Keep the PIN in the terminal prompt.

   ```sh
   fido2-token -L
   python3 update/pipeline.py sign /dev/hidrawN
   ```

   Dev needs two assertions, all needs three. Identical news is signed once. A repeated sign command verifies completed signatures and resumes missing ones. The older sign_manifest.py command now signs the pending bundle. Direct publish.py writes are disabled.

3. Run `python3 update/pipeline.py verify`. This checks exact bytes, credentials and signatures and links the production Rust updater and C verification routines with the staged version minus one to simulate an older compatible client. Each destination runs separately using local fake transport. Boot must remain idle with zero package downloads, verified news must appear and one click must queue the signed request. Small offers download once in-game. Large offers delegate the transfer to the helper and verification supplies the package locally. A native build of the Rust helper installs into a disposable copy, verifies, repairs and uninstalls. The harness never runs a game DLL.

4. **Only when authorized to publish**, run `python3 update/pipeline.py promote`. The command rechecks the pending release. For all, it creates or resumes a GitHub draft pinned to the prepared commit, checks every uploaded asset by digest and size, publishes the release and updates the announcements branch. Dev promotion switches update/current via a single symlink replacement. After successful all promotion, review and commit the revised update/news.json before the next release.

5. Confirm the served version, announcement and restart using a test game. A client with access to a valid older LAN offer will still prefer it over GitHub. A running game may need a restart for the new DLL or custom resource directory.

## Recovery

- Keep the pending bundle unchanged for retries. The pipeline serializes its own commands. Avoid overlapping standalone builds because they share checkout outputs and logs. For isolated builds use `python3 patch/build_all.py --models MODEL_DIRECTORY --out NEW_DIRECTORY`. Release preparation leaves checkout DLLs, generated headers and ledgers alone.
- After a network failure retry promote with the same bundle. Matching GitHub uploads are reused. Unexpected assets, tag conflicts and differing digests stop publication. A completed matching release can be recognized after a lost response. GitHub and dev promotions are independent. A successful GitHub release remains published if dev promotion fails.
- If promotion switches local dev but stops before replacing the checkout news file, keep the current commit, original news and pending bundle intact. Retry the authorized promotion with the same bundle. The offline test simulates this interruption using a fake GitHub endpoint.
- The dev handler serves numbered archives only from `update/generations/patches`. The previous `packages` directory and `update/dev` ZIPs stay private. Requests for a manifest and signature can straddle a switch. A mismatch should be rejected by the client. Retry after promotion completes.
- Never edit a signed bundle. If input bytes change, prepare again and sign the new bundle. A lower version cannot roll back an installed client. Use a new higher version carrying the corrected payload or restore the previous verified installation with the game closed.
- `python3 update/pipeline.py inventory` writes a local inventory under update/staging. It checks DLL digests against SHA256SUMS.txt and verifies the three embedded resources. All listed files are delivered together. The inventory is neither a signed remote attestation nor a check of the live Steam installation.

### Restore the helper

Stable GitHub and hotfix bundles stage `InsFixRecovery.exe` separately and bind its SHA-256 in the local publication plan. The signed ZIP format stays unchanged. The recovery download, like the first installer download, relies on obtaining a trusted official executable. It verifies the installed receipt using active keys, rejects pending transactions and restores only the signed helper. See [player recovery instructions](../README.md#if-insfixexe-fails-to-start).

Automatic recovery on an Update click is limited to missing or invalid-format executables, a matching signed running build, a supported stored ZIP and a receipt up to 64 MiB. The offline recovery program reads larger receipts from disk. Neither path fixes an executable that starts and crashes or a bug in the saved executable. Provide a known-good compatible helper independently. Preserve backups and the transaction journal.

### Restore an installation locally

Before repair or removal, the helper checks existing managed DLLs against the saved originals and the installed release. An unknown DLL stops the entire operation. Keep the file and investigate the installed game version. Missing DLLs can be rebuilt. Rollback still restores the previous snapshot directly.

Close the game before using [the recovery commands](../README.md#verify-repair-or-remove-insfix). Keep a separate backup for release testing. The helper locks `.insfix` during changes. It stores verified original files and absence markers under `stock`, a signed cached package in `installed`, and one previous snapshot under `previous`. It prepares a complete `pending` journal before touching managed files. An ordinary failure restores the journal. After interruption the next invocation restores it before processing the command. If recovery fails, keep `pending`, close the game and retry. Avoid starting Steam verification or another installer during a transaction.

For a disconnected installation put the signed `manifest.json`, `manifest.json.insig` and numbered ZIP together in a directory and run `InsFix.exe install --bundle DIR`. Use `--game DIR` to select a game root explicitly. Test on a disposable directory with the supported original DLLs. Confirm all hashes and launch the installed version separately.

### Check an in-game upgrade on Proton

Use two compatible inventory releases with distinct helper builds. Include an extra test asset in the second inventory so rollback also exercises removal. Save the first release's installed hashes, receipt and helper digest. Keep the development server isolated and log the requests.

1. Launch the first build. Confirm the menu offers the second and no ZIP has been fetched. Click Update once. For a small package, expect one ZIP request and **Exit game to update**. Confirm the installed files, receipt and helper are unchanged until exit.
2. Quit normally. Check all managed files, the new receipt and the helper against the second package. Confirm the request files are gone. Relaunch, check the version and **Up to date**, then close the game and run `InsFix.exe verify`.
3. Run `InsFix.exe rollback` and `InsFix.exe verify`. Compare against the first release, including the exact receipt. The extra asset should be absent and the second helper should remain. A second rollback should restore the second release.

On Proton 9 an open handle to the previous receipt can prevent replacement even with Windows delete sharing enabled. An installation from stock does not exercise this case. Always include an upgrade with an existing receipt.

## Offline checks

```sh
(cd updater && cargo test --locked)
python3 update/selftest.py
python3 update/test_release.py
```

The Rust tests cover patch decoding and interrupted transactions. The client suite checks the 32-bit worker against a local file host, including buffer release. The release suite uses disposable signers, an isolated directory, loopback HTTP and a fake GitHub endpoint. Neither publishes a release. The real GitHub flow uses the [release API](https://docs.github.com/en/rest/releases/releases) and [asset API](https://docs.github.com/en/rest/releases/assets).

For a local build comparison run `python3 -B update/check_builds.py --models /path/to/model-corpus`. Supply `--pristine DIR` if needed. It compares two isolated full builds and a client-only build, checks PE metadata, compares both patch archives and both standalone recovery executables and tests both destinations with disposable software signatures. It compares all reconstructed files with the verified outputs.

The release suite replays the on-disk state before receipt replacement and between the two renames of each backup directory. It checks recovery of the signed release and the prior rollback point.

Add `--wine` to test the Windows launch adapter in a disposable headless Wine prefix. This builds all helper versions from the current sources. A temporary stand-in game process starts the helper, stays open briefly, then exits. The test checks helper and receipt replacement, rollback in both directions, verification, repair and removal. It uses no live Steam installation or hardware key.

Before shipping a higher stable build in generation zero, include the previous public stable tag in the rehearsal. For the first track-aware release run the following command after updating the candidate version and generated header.

```sh
python3 -B update/check_builds.py --models /path/to/model-corpus --from-stable v48
```

This includes the `--wine` tests. Use a trusted local tag because the test builds and executes its source code. It exports the tag to a temporary directory, compares the rebuilt DLLs with the tagged ledger, and compiles its 32-bit reader and Windows installer with disposable keys. The reader queues the candidate from a local fixture. The old helper installs it, then the test checks every managed file, the receipt and the promoted helper. It rolls back to the tagged game files and verifies them with the newer helper. This rehearsal does not launch the game or exercise a key transition.
