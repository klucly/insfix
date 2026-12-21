# InsFix release runbook

Run commands from the checkout root. The pipeline targets the existing FIDO client and its two-member ZIP. The installed client continues to check LAN first, then GitHub, and only installs a newer offer on a click. Legacy clients that only accept Minisign need a compatible manual installation.

## Inspect release state

Run `python3 update/pipeline.py status` to see the checkout version and commit, local dev manifest, selected bundle, payload hash and signature progress. This reads local files only. It cannot confirm what a running server, GitHub or an installed game is using. A selected bundle can remain after promotion. A changed commit or news file makes it stale for another promotion. Run verify separately for the full client test.

## First use

- Use the normal 32-bit client build environment, Python with cryptography, GCC with 32-bit libraries, Rust 1.92.0 with `rustup target add i586-unknown-linux-gnu`, and the enrolled public metadata. Hardware signing uses fido2-token, fido2-assert and setsid. Keep enrollment records local.
- Restart any old instance of `python3 update/serve.py` once to load the new handler. It reads legacy update/dev until the first promotion. A new server with no offer can start after promotion. Check the LAN address in common.py before preparation.
- Allocate a fresh integer and display label in update/VERSION for changed payloads. The deterministic ZIP format changes archive bytes relative to earlier releases, even for the same DLL. **Do not reuse version 43 for the first new package.** Reusing the same integer for identical ZIP bytes is supported when promoting dev to GitHub.
- For GitHub, prepare a clean dev commit with the intended version and source changes, push it, and provide the user's final changelog. Use `GH_TOKEN` or `GITHUB_TOKEN` in the publishing environment with permission to publish releases. The pipeline no longer reads a plaintext credentials file. Private GitHub assets are unavailable to an anonymous game client.

## Build once and reuse

For a build you want to test before staging, choose a new directory outside the checkout. Use one of these commands.

```sh
python3 patch/build_all.py --client-only --out /tmp/insfix-client
python3 patch/build_all.py --models /path/to/game --out /tmp/insfix-full
```

Both include the client, Home page, embedded resources, [LICENSE](../LICENSE), generated headers, logs and a local build.json receipt. The full build adds the three outer DLLs, playlists and lobby layout. Keep the folder private. It contains build metadata. The receipt detects accidental changes and assumes a trusted local build directory.

## Distribution notices

Confirm permission to distribute the game files separately from the InsFix license. Include `LICENSE` in any full package and make the [account and installation warnings](../README.md) visible before download.

The updater accepts a fixed set of file names. The publisher stores the complete license in the ZIP comment, which is covered by the signed manifest’s archive digest. Extraction does not copy the comment into the game. Redistributors of extracted files must reproduce the notice, conditions and disclaimer in their accompanying materials. Use a fresh build and version when changing the license because the ZIP digest changes.

## Reuse a build

Append `--build DIR` to either preparation command to package that snapshot without recompiling. For example, `python3 update/pipeline.py dev --build /tmp/insfix-client` and later `python3 update/pipeline.py all CHANGES.txt --build /tmp/insfix-client` reuse the same payload. Each plan requires its own signature checks. Preparation compares the build inputs, generated headers, public keys, version, resource bytes, payload hashes and DLL ledger. It reads the packaged bytes directly from the checked snapshot. Changes to build inputs require a fresh build.

Use `python3 update/pipeline.py inventory --build /tmp/insfix-full` for the complete installation inventory. A client-only build cannot supply it. All in-game releases still ship exactly two ZIP members.

## Steps

1. Prepare **one** destination plan. By default both commands build the client in a private temporary directory, stage output under update/staging and select the pending bundle. Neither publishes. Dev copies the current news. All prepends the supplied changelog and also targets dev.

   ```sh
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

3. Run `python3 update/pipeline.py verify`. This checks exact bytes, credentials and signatures and links the production Rust updater and C verification routines with the staged version minus one to simulate an older compatible client. Each destination runs separately using local fake transport. Boot must remain idle with zero package downloads, verified news must appear and a click must install both files from one ZIP. The harness never runs the packaged DLL.

4. **Only when authorized to publish**, run `python3 update/pipeline.py promote`. The command rechecks the pending release. For all, it creates or resumes a GitHub draft pinned to the prepared commit, checks all five uploaded assets by digest and size, then publishes. Dev promotion switches update/current via a single symlink replacement. After successful all promotion, review and commit the revised update/news.json before the next release.

5. Confirm the served version, announcement and restart using a test game. A client with access to a valid older LAN offer will still prefer it over GitHub. A running game may need a restart for the new DLL or custom resource directory.

## Recovery

- Keep the pending bundle unchanged for retries. The pipeline serializes its own commands. Avoid overlapping standalone builds because they share checkout outputs and logs. For isolated builds use `python3 patch/build_all.py --models MODEL_DIRECTORY --out NEW_DIRECTORY`. Release preparation leaves checkout DLLs, generated headers and ledgers alone.
- After a network failure retry promote with the same bundle. Matching GitHub uploads are reused. Unexpected assets, tag conflicts and differing digests stop publication. A completed matching release can be recognized after a lost response. GitHub and dev promotions are independent. A successful GitHub release remains published if dev promotion fails.
- If promotion switches local dev but stops before replacing the checkout news file, keep the current commit, original news and pending bundle intact. Retry the authorized promotion with the same bundle. The offline test simulates this interruption using a fake GitHub endpoint.
- The dev handler keeps numbered archives under update/generations/packages. It can still serve older update/dev ZIPs. Requests for a manifest and signature can straddle a switch. A mismatch should be rejected by the client. Retry after promotion completes.
- Never edit a signed bundle. If input bytes change, prepare again and sign the new bundle. A lower version cannot roll back an installed client. Use a new higher version carrying the corrected payload or restore the previous verified installation with the game closed.
- `python3 update/pipeline.py inventory` writes a local inventory under update/staging. It checks DLL digests against SHA256SUMS.txt and verifies the three embedded resources. It lists separate engine, datacache, audio, playlist and lobby files. These six files still need manual delivery. The inventory is neither a signed remote attestation nor a check of the live Steam installation.

### Restore an installation locally

1. Before testing an update, save the installed files and their hashes outside the game directory. Include the client, Home page, three outer DLLs, three embedded resources, lobby layout, both playlists and any existing `client.dll.old`. An inventory records hashes only. Keep the matching files too.
2. Close the game and confirm the client DLL is no longer mapped. Preserve settings. For a rollback, move pending `client.dll.new`, `news_home.html.new` and any updater resource `.res.new` files out of the game directory. A pending DLL can replace the restored client at the next boot.
3. Verify the saved hashes. Stage replacements beside their destinations, restore changed or missing files from the same snapshot and put the client DLL back last. Check the complete set before relaunching. The updater can overwrite `client.dll.old` during a swap, so use the external snapshot.
4. Launch again, verify the expected DLL is loaded, check the menu and confirm the hashes still match. The `ready` status can mean the swap is still pending. Check for `client.dll.new` before concluding that a restart installed the update.

On a disposable Proton 9 copy, a blocked rename left the original DLL active. Once the blocker was removed, the next boot replaced the disk file and a further launch loaded the replacement. Manual restoration worked both after that update and with the current DLL missing between renames. Both builds displayed version 43, so the test used file hashes and mapped file identity. No remote rollback was exercised.

## Offline checks

```sh
python3 update/selftest.py
python3 update/test_release.py
```

The first suite checks the 32-bit updater against a local file host, including worker buffer release. The second uses disposable signers, an isolated directory, loopback HTTP and a fake GitHub endpoint. Neither publishes a release. The real GitHub flow uses the [release API](https://docs.github.com/en/rest/releases/releases) and [asset API](https://docs.github.com/en/rest/releases/assets).

For a local build comparison run `python3 -B update/check_builds.py --models /path/to/model-corpus`. Supply `--pristine DIR` if the four input DLLs are outside the default tree. This runs two full builds and one client-only build in temporary directories. It compares the four DLLs, generated files and ledgers, checks PE checksums and cleared certificate directories, and verifies that the client-only and full builds produce identical two-file update ZIPs. It does not sign, publish, install or launch anything.
