# InsFix release runbook

Run commands from the checkout root. Version 44 introduces `InsFix.exe` and a new package format. Clients through version 43 need a one-time [manual migration](../README.md#install-insfix). Keep all original and rebuilt game DLLs private.

The helper shipped in dev builds 45 and 46 displays a success dialog. The next helper finishes silently on success. Include a reminder in the release notes for existing testers to replace `InsFix.exe` manually. The in-game updater leaves the installed helper in place.

## Inspect release state

Run `python3 update/pipeline.py status` to see the checkout version and commit, local dev manifest, selected bundle, payload hash and signature progress. This reads local files only. It cannot confirm what a running server, GitHub or an installed game is using. A selected bundle can remain after promotion. A changed commit or news file makes it stale for another promotion. Run verify separately for the full client test.

## First use

- Use the normal 32-bit client build environment, Python with cryptography, GCC with 32-bit libraries, Rust 1.92.0 with `rustup target add i586-unknown-linux-gnu`, and the enrolled public metadata. Install Cargo, `rustup target add i686-pc-windows-gnu` and the MinGW-w64 i686 GCC and binutils toolchain on PATH. Run `(cd updater && cargo fetch --locked)` once to cache the dependencies. Hardware signing uses fido2-token, fido2-assert and setsid. Keep enrollment records local.
- Restart any old instance of `python3 update/serve.py` once to load the new handler. It requires a promoted patch release. Stop old servers that can still serve legacy DLL packages. Check the LAN address in common.py before preparation.
- Allocate a fresh integer and display label in update/VERSION for changed payloads. The deterministic ZIP format changes archive bytes relative to earlier releases, even for the same DLL. **Do not reuse version 43 for the first new package.** Reusing the same integer for identical ZIP bytes is supported when promoting dev to GitHub.
- For GitHub, prepare a clean dev commit with the intended version and source changes, push it, and provide the user's final changelog. Use `GH_TOKEN` or `GITHUB_TOKEN` in the publishing environment with permission to publish releases. The pipeline no longer reads a plaintext credentials file. Private GitHub assets are unavailable to an anonymous game client.

## Build once and reuse

For a build you want to test before staging, choose a new directory outside the checkout. Use a full build for releases. A client-only build is useful for local development.

```sh
python3 patch/build_all.py --client-only --out /tmp/insfix-client
python3 patch/build_all.py --models /path/to/game --out /tmp/insfix-full
```

Both include the client, Home page, embedded resources, [LICENSE](../LICENSE), generated headers, logs and a local build.json receipt. The full build adds the three outer DLLs, playlists and lobby layout. Keep the folder private. It contains build metadata. The receipt detects accidental changes and assumes a trusted local build directory.

## Package format

The producer checks the full build receipt and the original DLL hashes against the ledger. It builds the 32-bit Rust helper using the verified public key header and locked dependencies. `INSFIX_PRISTINE` selects the stock input directory during preparation, verification and promotion. Use the same inputs for each step.

The six published files are `InsFix.exe`, `VERSION_NUMBER.zip`, `manifest.json`, `manifest.json.insig`, `news.json` and `news.json.insig`. The signed manifest covers the entire stored ZIP. The standalone `InsFix.exe` is copied byte for byte from that ZIP. Users must trust the initial download from the project’s release page. The installed helper never runs an executable from a downloaded ZIP.

- [The package list](../update/publish.py) and [the helper’s game paths](../updater/paths.txt) must agree. Each of the four DLLs contributes one `patches/*.ifd` file. The remaining seven files use game-root paths. The ZIP also contains `InsFix.exe` and `LICENSE`.
- [IFD1](delta.py) starts with the four magic bytes, original and output sizes as little-endian u32 values, then both SHA-256 digests. Resize a copy of the verified original with zero padding or truncation. Apply ordered, non-overlapping runs of little-endian u32 offset and length followed by changed bytes. Verify the output hash. A patch must be smaller than one quarter of its original. A large change needs review before release.
- The game downloads the signed package on a click. The installed helper waits for game exit, checks the signature and archive again, then rebuilds the files locally. The helper can also fetch the latest GitHub release directly. Update the helper manually if a future release changes the format or trusted keys.

## Distribution notices

Review distribution rights for the patches and loose assets separately from the InsFix license. Make the [account and installation warnings](../README.md) visible before download. Keep the complete license in both the ZIP comment and `LICENSE` and provide it with extracted binaries. A change to the license changes the package hash and requires a new version.

## Reuse a build

Append `--build DIR` to either preparation command to reuse a full private game build. For example, `python3 update/pipeline.py dev --build /tmp/insfix-full` and later `python3 update/pipeline.py all CHANGES.txt --build /tmp/insfix-full` use the same game outputs. The helper is built separately during preparation. Keep the toolchain and source fixed if reusing a version. Each plan needs its own signature checks. Input files, generated headers, public keys, version, resources and DLL hashes must match.

Use `python3 update/pipeline.py inventory --build /tmp/insfix-full` for an inventory of the 11 managed files.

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

3. Run `python3 update/pipeline.py verify`. This checks exact bytes, credentials and signatures and links the production Rust updater and C verification routines with the staged version minus one to simulate an older compatible client. Each destination runs separately using local fake transport. Boot must remain idle with zero package downloads, verified news must appear and one click must queue the signed request with a single ZIP download. A native build of the Rust helper installs into a disposable copy, verifies, repairs and uninstalls. The harness never runs a game DLL.

4. **Only when authorized to publish**, run `python3 update/pipeline.py promote`. The command rechecks the pending release. For all, it creates or resumes a GitHub draft pinned to the prepared commit, checks all six uploaded assets by digest and size, then publishes. Dev promotion switches update/current via a single symlink replacement. After successful all promotion, review and commit the revised update/news.json before the next release.

5. Confirm the served version, announcement and restart using a test game. A client with access to a valid older LAN offer will still prefer it over GitHub. A running game may need a restart for the new DLL or custom resource directory.

## Recovery

- Keep the pending bundle unchanged for retries. The pipeline serializes its own commands. Avoid overlapping standalone builds because they share checkout outputs and logs. For isolated builds use `python3 patch/build_all.py --models MODEL_DIRECTORY --out NEW_DIRECTORY`. Release preparation leaves checkout DLLs, generated headers and ledgers alone.
- After a network failure retry promote with the same bundle. Matching GitHub uploads are reused. Unexpected assets, tag conflicts and differing digests stop publication. A completed matching release can be recognized after a lost response. GitHub and dev promotions are independent. A successful GitHub release remains published if dev promotion fails.
- If promotion switches local dev but stops before replacing the checkout news file, keep the current commit, original news and pending bundle intact. Retry the authorized promotion with the same bundle. The offline test simulates this interruption using a fake GitHub endpoint.
- The dev handler serves numbered archives only from `update/generations/patches`. The previous `packages` directory and `update/dev` ZIPs stay private. Requests for a manifest and signature can straddle a switch. A mismatch should be rejected by the client. Retry after promotion completes.
- Never edit a signed bundle. If input bytes change, prepare again and sign the new bundle. A lower version cannot roll back an installed client. Use a new higher version carrying the corrected payload or restore the previous verified installation with the game closed.
- `python3 update/pipeline.py inventory` writes a local inventory under update/staging. It checks DLL digests against SHA256SUMS.txt and verifies the three embedded resources. All 11 files are delivered together. The inventory is neither a signed remote attestation nor a check of the live Steam installation.

### Restore an installation locally

Close the game before using [the recovery commands](../README.md#verify-repair-or-remove-insfix). Keep a separate backup for release testing. The helper locks `.insfix` during changes. It stores verified original files and absence markers under `stock`, a signed cached package in `installed`, and one previous snapshot under `previous`. It prepares a complete `pending` journal before touching managed files. An ordinary failure restores the journal. After interruption the next invocation restores it before processing the command. If recovery fails, keep `pending`, close the game and retry. Avoid starting Steam verification or another installer during a transaction.

For a disconnected installation put the signed `manifest.json`, `manifest.json.insig` and numbered ZIP together in a directory and run `InsFix.exe install --bundle DIR`. Use `--game DIR` to select a game root explicitly. Test on a disposable directory with the supported original DLLs. Confirm all hashes and launch the installed version separately.

## Offline checks

```sh
(cd updater && cargo test --locked)
python3 update/selftest.py
python3 update/test_release.py
```

The Rust tests cover patch decoding and interrupted transactions. The client suite checks the 32-bit worker against a local file host, including buffer release. The release suite uses disposable signers, an isolated directory, loopback HTTP and a fake GitHub endpoint. Neither publishes a release. The real GitHub flow uses the [release API](https://docs.github.com/en/rest/releases/releases) and [asset API](https://docs.github.com/en/rest/releases/assets).

For a local build comparison run `python3 -B update/check_builds.py --models /path/to/model-corpus`. Supply `--pristine DIR` if needed. It compares two isolated full builds and a client-only build, checks PE metadata, compares the two patch archives and tests both destinations with disposable software signatures. It compares all 11 reconstructed files with the verified outputs.

Add `--wine` to test the Windows launch adapter in a disposable headless Wine prefix. A temporary stand-in game process starts a helper with fixture credentials, stays open briefly, then exits. The test checks installation, verification, repair and removal. It uses no live Steam installation or hardware key.
