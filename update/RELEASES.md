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
- For GitHub, prepare a clean dev commit with the intended version and source changes, push it, and provide the user's final changelog. Use `GH_TOKEN` or `GITHUB_TOKEN` in the publishing environment with permission to publish releases. The pipeline no longer reads a plaintext credentials file. Private GitHub assets are unavailable to an anonymous game client.

## Public verification and maintainer signing

The normal build reads the two public keys and credential IDs in [upd_embed.h](../patch/upd_embed.h), regenerating the version and endpoints from source. The Rust helper reads that same header. No enrollment directories are required for local builds, offline tests or build comparisons.

The release pipeline requires both enrolled public records in the ignored `update/keys/fido-a/` and `update/keys/fido-b/` directories. It checks them against the tracked keys before the official build, signing and verification. For an intentional key transition only, `python3 update/embed.py --from-enrollment` refreshes the tracked public header from those records. Review both entries and the transition plan before committing a change. Keep enrollment directories local. See [updater compatibility](#upgrade-the-updater).

## Build once and reuse

For a build you want to test before staging, choose a new directory outside the checkout. Use a full build for releases. A client-only build is useful for local development.

```sh
python3 patch/build_all.py --client-only --out /tmp/insfix-client
python3 patch/build_all.py --models /path/to/game --out /tmp/insfix-full
```

Both include the client, Home page, embedded resources, [LICENSE](../LICENSE), [third-party notices](../THIRD_PARTY_NOTICES.txt), generated headers, logs and a local build.json receipt. The full build adds the three outer DLLs, playlists and lobby layout. Keep the folder private. It contains build metadata. The receipt detects accidental changes and assumes a trusted local build directory.

## Package format

The producer checks the full build receipt and the original DLL hashes against the ledger. It builds the 32-bit Rust helper using the verified public key header and locked dependencies. `INSFIX_PRISTINE` selects the stock input directory during preparation, verification and promotion. Use the same inputs for each step.

The seven published files are `InsFix.exe`, `VERSION_NUMBER.zip`, `THIRD_PARTY_NOTICES.txt`, `manifest.json`, `manifest.json.insig`, `news.json` and `news.json.insig`. The signed manifest covers the entire stored ZIP. The standalone `InsFix.exe` is copied byte for byte from that ZIP. Users must trust the initial download from the project’s release page. The updater checks the exact signed manifest, size and SHA-256 before reading the package or starting a successor.

### Change the managed files

Edit [files.txt](files.txt), one lowercase game-root path per line. Add each loose asset to the checkout at that path. Delete its line to retire it. The full build copies the selected assets and fingerprints the list and inputs. The list is authoritative for package contents. Keep client dependencies such as Home and embedded menu resources in sync with the corresponding code.

- The publisher writes `insfix.json` as the first member, containing `format` 2 and the ordered `files` array. A path ending in `.dll` maps to a stock-relative patch, for example `patches/bin/engine.ifd`. Other members use their listed names. The last three entries are `LICENSE`, `THIRD_PARTY_NOTICES.txt` and `InsFix.exe`. No full game DLLs are shipped.
- [Producer checks](../patch/release_inputs.py) and [installer checks](../updater/src/layout.rs) allow game assets under selected `insurgency/` directories. The inventory excludes `cfg`, arbitrary executables, links and Windows path aliases. Add a verified builder with pinned original hashes before introducing a new DLL. Keep [the legacy layout](../updater/legacy-paths.txt) unchanged for old receipts.
- Updates journal the union of the previous and incoming paths. Newly managed files get backups before replacement. Retiring an unmodified file restores its original bytes or removes it if originally absent. Unexpected changes to a retired file stop installation. Files outside both inventories are left alone.
- Current format limits are 4,096 paths of at most 200 ASCII characters, a 1 MiB inventory, a 32 MiB helper and a 32 MiB original or output DLL. The signed archive size is an unsigned 32-bit field. The helper streams large downloads and stages files on disk. Leave space for the incoming and previous releases, extracted files, originals and recovery journal. The Python publisher still assembles the ZIP in memory.
- [IFD1](delta.py) starts with the four magic bytes, original and output sizes as little-endian u32 values, then both SHA-256 digests. Resize a copy of the verified original with zero padding or truncation. Apply ordered, non-overlapping runs of little-endian u32 offset and length followed by changed bytes. Verify the output hash. A patch must be smaller than one quarter of its original. A large change needs review before release.

### Upgrade the updater

The game checks the signed offer on click. Up to 12 MiB, WinHTTP downloads the ZIP before exit. Above that threshold, only the signed request is passed to the helper. It downloads from the signed URL after exit. Both paths verify the archive before use. The standalone path uses the configured GitHub release.

For a release newer than both the running helper and the installed game, Windows can start a different helper carried inside the verified package. The old helper reads the stored `InsFix.exe` member before interpreting the new inventory. The successor waits for its parent to exit, rechecks the signature, version and its own bytes, and applies the release. It replaces the root helper after game file verification. A replacement error restores the game journal. Game rollback leaves the newer helper in place. A completed staging executable is cleaned up on the next invocation.

Preserve a path from existing clients when changing formats. Keep a signed manifest old clients understand, an address they can reach, a stored `InsFix.exe` member, the parent handoff arguments and compatible readers for previous receipts and backups. Deliver a transition release before dropping an old signing credential or endpoint. Keep an overlapping trusted signer and support for verifying saved receipts. Users who skip the transition may need a manual install. If no trusted signer or discovery path remains, an automatic upgrade cannot be guaranteed.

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

## Steps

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

4. **Only when authorized to publish**, run `python3 update/pipeline.py promote`. The command rechecks the pending release. For all, it creates or resumes a GitHub draft pinned to the prepared commit, checks all seven uploaded assets by digest and size, then publishes. Dev promotion switches update/current via a single symlink replacement. After successful all promotion, review and commit the revised update/news.json before the next release.

5. Confirm the served version, announcement and restart using a test game. A client with access to a valid older LAN offer will still prefer it over GitHub. A running game may need a restart for the new DLL or custom resource directory.

## Recovery

- Keep the pending bundle unchanged for retries. The pipeline serializes its own commands. Avoid overlapping standalone builds because they share checkout outputs and logs. For isolated builds use `python3 patch/build_all.py --models MODEL_DIRECTORY --out NEW_DIRECTORY`. Release preparation leaves checkout DLLs, generated headers and ledgers alone.
- After a network failure retry promote with the same bundle. Matching GitHub uploads are reused. Unexpected assets, tag conflicts and differing digests stop publication. A completed matching release can be recognized after a lost response. GitHub and dev promotions are independent. A successful GitHub release remains published if dev promotion fails.
- If promotion switches local dev but stops before replacing the checkout news file, keep the current commit, original news and pending bundle intact. Retry the authorized promotion with the same bundle. The offline test simulates this interruption using a fake GitHub endpoint.
- The dev handler serves numbered archives only from `update/generations/patches`. The previous `packages` directory and `update/dev` ZIPs stay private. Requests for a manifest and signature can straddle a switch. A mismatch should be rejected by the client. Retry after promotion completes.
- Never edit a signed bundle. If input bytes change, prepare again and sign the new bundle. A lower version cannot roll back an installed client. Use a new higher version carrying the corrected payload or restore the previous verified installation with the game closed.
- `python3 update/pipeline.py inventory` writes a local inventory under update/staging. It checks DLL digests against SHA256SUMS.txt and verifies the three embedded resources. All listed files are delivered together. The inventory is neither a signed remote attestation nor a check of the live Steam installation.

### Restore an installation locally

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

For a local build comparison run `python3 -B update/check_builds.py --models /path/to/model-corpus`. Supply `--pristine DIR` if needed. It compares two isolated full builds and a client-only build, checks PE metadata, compares the two patch archives and tests both destinations with disposable software signatures. It compares all reconstructed files with the verified outputs.

The release suite replays the on-disk state before receipt replacement and between the two renames of each backup directory. It checks recovery of the signed release and the prior rollback point.

Add `--wine` to test the Windows launch adapter in a disposable headless Wine prefix. The test installs a signed baseline first. A temporary stand-in game process starts the helper, stays open briefly, then exits. The test checks helper and receipt replacement, rollback in both directions, verification, repair and removal. It uses no live Steam installation or hardware key.
