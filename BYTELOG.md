# client.dll byte log

32-bit `insurgency/bin/client.dll`. The 64-bit DLL is not in this package.
Caption command copies are bounded in this same cave.

- Original sha256 `10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80`
- Patched sha256 `38af7031332accf6ee062a1dff48225226815e97ee8774b4130033f60bcdf586`
- Original size `7747528` patched size `8026112`
- Section `.sbc` VA `0x108a3000` file `0x760e00` bytes `49476`
- Section `.sbr` VA `0x108b0000` file `0x76d000` bytes `20876`
- Section `.sbd` VA `0x108b6000` file `0x772200` bytes `218188`
- SizeOfImage `0x8ec000` checksum `0x7b205f`
- Authenticode directory cleared. The original signature cannot cover a patched image.

- Code uses `49476` bytes, `3772` bytes free before the next page. Sections grow automatically.
- Read-only data includes `14538` bytes of embedded resources with alignment and `6338` bytes of other constants, GOT and padding.

### Linked client code contributions

| Assembly module or C object | Bytes |
|---|---:|
| `base.s` | 1288 |
| `bindings.s` | 500 |
| `pool.s` | 75 |
| `playlist.s` | 589 |
| `scheduler.s` | 3344 |
| `requests.s` | 966 |
| `rows.s` | 1952 |
| `visibility.s` | 2455 |
| `responses.s` | 1640 |
| `callbacks.s` | 1156 |
| `completion.s` | 540 |
| `cache.s` | 921 |
| `home_script.s` | 1250 |
| `spawn.s` | 460 |
| `favorites.s` | 1862 |
| `updater.s` | 906 |
| `home_requests.s` | 2599 |
| `services.s` | 506 |
| `profile.s` | 736 |
| `mute.s` | 687 |
| `options.s` | 1494 |
| `caption.s` | 236 |
| `browser.o` | 465 |
| `browser_cache.o` | 343 |
| `browser_pool.o` | 183 |
| `sha256.o` | 993 |
| `upd_mem.o` | 167 |
| `upd.o` | 9107 |
| `upd_win.o` | 6479 |
| `ed25519.o` | 5577 |
| Total | 49476 |

### Hook changes

Hooks are relative. `rel32 = target - (site + 5)`. Shorter jumps are padded with `90`.

- `0x102245b2` nop hasplayers master key
  - original `e869c9ffff`
  - patched `9090909090`
- `0x102245f2` nop custom master key or
  - original `e829c9ffff`
  - patched `9090909090`
- `0x10224602` nop custom master key nor
  - original `e819c9ffff`
  - patched `9090909090`
- `0x10224612` nop custom master key and
  - original `e809c9ffff`
  - patched `9090909090`
- `0x10224670` nop named playlist master key
  - original `e8abc8ffff`
  - patched `9090909090`
- `0x102214f7` refresh is one request -> hook_refresh 0x108a46a4
  - original `8b8ee8030000`
  - patched `e9a831680090`
- `0x102229c3` filter change stays local -> hook_filter 0x108a4716
  - original `8b8fe8030000`
  - patched `e94e1d680090`
- `0x10223c0b` playlist command stays local -> hook_playlist 0x108a479f
  - original `8b8fe8030000`
  - patched `e98f0b680090`
- `0x1020c338` page show shares the server list -> hook_show 0x108a49ac
  - original `ff9060040000`
  - patched `e96f86690090`
- `0x1020177a` all default coop sorts first -> hook_rank 0x108a44d3
  - original `5f5e8bc35b8be55dc21000`
  - patched `e9542d6a00909090909090`
- `0x1023f630` refresh finished -> hook_complete 0x108a668d
  - original `566830ba5810`
  - patched `e95870660090`
- `0x102224ce` playlist row click -> hook_click 0x108a4828
  - original `e81df0ffff`
  - patched `e855236800`
- `0x1022153f` refresh master call -> hook_req 0x108a4885
  - original `e8acf30100`
  - patched `e841336800`
- `0x10222a0b` filter master call -> hook_req 0x108a4885
  - original `e8e0de0100`
  - patched `e8751e6800`
- `0x10223c53` playlist master call -> hook_req 0x108a4885
  - original `e898cc0100`
  - patched `e82d0c6800`
- `0x102224dd` gamemode click refilters -> hook_refilter 0x108a496f
  - original `e8fe210000`
  - patched `e88d246800`
- `0x10222a1a` soft filter refilters -> hook_refilter 0x108a496f
  - original `e8c11c0000`
  - patched `e8501f6800`
- `0x1024030a` row visibility follows playlist -> hook_vis 0x108a5ba1
  - original `84c0884609`
  - patched `e992586600`
- `0x10240326` record a live row -> hook_sr 0x108a5e78
  - original `e8550b0000`
  - patched `e84d5b6600`
- `0x10240e80` status count matches visible rows -> hook_post 0x108a6659
  - original `558bec81ec34010000`
  - patched `e9d457660090909090`
- `0x10240280` skip a filtered row constructor -> hook_alloc 0x108a5d08
  - original `6818020000`
  - patched `e9835a6600`
- `0x1023fe40` read sv_playlist -> hook_rules 0x108a62de
  - original `558bec81ec28020000`
  - patched `e99964660090909090`
- `0x1024002f` rules reply returns -> hook_rules_epi 0x108a63ea
  - original `8be55dc20800`
  - patched `e9b663660090`
- `0x1023fd00` rules failure skips row text -> hook_fail_head 0x108a63c6
  - original `558bec81ec10010000`
  - patched `e9c166660090909090`
- `0x1023fdf8` rules query failed -> hook_fail 0x108a63fd
  - original `5f5e5b8be55dc3`
  - patched `e9006666009090`
- `0x1023fe30` rules query finished -> hook_done 0x108a6409
  - original `5ec3cccccc`
  - patched `e9d4656600`
- `0x1023f130` entry tick starts one rules query -> hook_think 0x108a6292
  - original `558bec51568bf1`
  - patched `e95d7166009090`
- `0x100e346f` client frame runs the ping pass -> hook_frame 0x108a6209
  - original `e8ac2a1000`
  - patched `e8952d7c00`
- `0x1023bd20` page tick runs the ping pass -> hook_page_think 0x108a6243
  - original `e92b011c00`
  - patched `e91ea56600`
- `0x1023dde7` sort keeps playlist rows -> hook_sort 0x108a5a6d
  - original `e834280000`
  - patched `e8817c6600`
- `0x1023ec20` sort header keeps playlist rows -> hook_sort 0x108a5a6d
  - original `e8fb190000`
  - patched `e8486e6600`
- `0x1023ec3e` sort header toggle keeps playlist rows -> hook_sort 0x108a5a6d
  - original `e8dd190000`
  - patched `e82a6e6600`
- `0x10240340` new row sort keeps playlist rows -> hook_sort 0x108a5a6d
  - original `e8db020000`
  - patched `e828576600`
- `0x10240350` ping reply updates the saved row -> hook_ping 0x108a430a
  - original `558bec5156`
  - patched `e9b53f6600`
- `0x101416f0` bound caption splitter -> cc_split 0x108a9569
  - original `558bec538b5d08`
  - patched `e9747e76009090`
- `0x1013e258` bound len cmd -> cc_store_hi 0x108a9546
  - original `66890e83c602`
  - patched `e8e9b2760090`
- `0x1013e28c` bound len args -> cc_store_lo 0x108a9556
  - original `66890a83c202`
  - patched `e8c5b2760090`
- `0x1013e408` bound norepeat cmd -> cc_store_hi 0x108a9546
  - original `66890e83c602`
  - patched `e839b1760090`
- `0x1013e43c` bound norepeat args -> cc_store_lo 0x108a9556
  - original `66890a83c202`
  - patched `e815b1760090`
- `0x10141871` bound name cmd -> cc_store_hi 0x108a9546
  - original `66890e83c602`
  - patched `e8d07c760090`
- `0x10226c21` menu stats read steam -> hook_menu 0x108a89e1
  - original `80beb1010000000f84b402000080beb0010000000f85a7020000a1f06164108d55e457528b48048b01ff50088d45e4b9e865731050e8253305008bf8c686b00100000185ff0f8475020000`
  - patched `e9bb1d680090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090`
- `0x10226e9a` menu stats keep the model -> hook_model 0x108a8b5a
  - original `8b96a8010000`
  - patched `e9bb1c680090`
- `0x1020a67d` menu version includes the patch -> hook_version 0x108a8b7a
  - original `8b0d58bd7510`
  - patched `e9f8e4690090`
- `0x10232790` menu favorite link -> hook_url 0x108a7dc0
  - original `558bec81ec0c010000`
  - patched `e92b56670090909090`
- `0x10201850` pvp playlist max 48 -> hook_maxplayers 0x108a8bc4
  - original `8b899c02000085c975048d4131c36a31681cb45610e816fd1d00c3`
  - patched `e96f736a0090909090909090909090909090909090909090909090`
- `0x101382e0` muted player chat -> hook_chat 0x108a8cc1
  - original `558becb8e0100000`
  - patched `e9dc097700909090`
- `0x10225b80` settings InsFix tab -> hook_opt 0x108a915f
  - original `558bec568bf1`
  - patched `e9da35680090`
- `0x102157c0` empty settings row does not crash -> hook_cycle 0x108a8f70
  - original `558bec33c0394508`
  - patched `e9ab376900909090`
- `0x10211140` game settings spam choice -> hook_gs_cmd 0x108a8f8a
  - original `558bec83ec10`
  - patched `e9457e690090`
- `0x10211079` game settings spam highlight -> hook_gs_sync 0x108a9132
  - original `e8329bffff`
  - patched `e9b4806900`
- `0x1027bcfe` steam upload ignores sv_cheats
  - original `7415`
  - patched `eb15`
- `0x10226cd1` pvp kills drop deaths
  - original `ff773c`
  - patched `909090`
- `0x10226cee` pvp kills one argument
  - original `83c410`
  - patched `83c40c`
- `0x10226d6d` coop kills drop deaths
  - original `ff771c`
  - patched `909090`
- `0x10226d8a` coop kills one argument
  - original `83c410`
  - patched `83c40c`
- `0x10226cdd` pvp kills format
  - original `6840fc5710`
  - patched `68a4035110`
- `0x10226d79` coop kills format
  - original `6840fc5710`
  - patched `68a4035110`
- relocation RVA `0x201861` type `3` overlapped `pvp playlist max 48` and is now padding (type 0)
- relocation RVA `0x20a67f` type `3` overlapped `menu version includes the patch` and is now padding (type 0)
- relocation RVA `0x226c3c` type `3` overlapped `menu stats read steam` and is now padding (type 0)
- relocation RVA `0x226c51` type `3` overlapped `menu stats read steam` and is now padding (type 0)
- relocation RVA `0x23f632` type `3` overlapped `refresh finished` and is now padding (type 0)

<!-- bounds -->
<!-- vaudio -->

# vaudio_celt.dll byte log

32-bit `bin/vaudio_celt.dll`. The 64-bit DLL is not patched.

- Original sha256 `8352e702627ffd035348047182961e2357bc00d3ba7695055632b0dd7cd090ea`
- Patched sha256 `7d4b96253ec4aa35eafc46cfc73781cfd833f95fc8a7459edddf15a5d35a15cb`
- Original size `195016` patched size `184320`
- Authenticode directory cleared.

- `0x1000181c` original `0f8d97000000` patched `0f8397000000`

<!-- /vaudio -->
<!-- engine -->

# engine.dll byte log

32-bit `bin/engine.dll`. The 64-bit DLL is not in this package.

- Original sha256 `0fe713dc561bf20b2c2e331db32510b4dbced3bafd4e82665d47f573c3e945aa`
- Patched sha256 `18403f5ffc19441faea9ed35952cade77b1d721d2ae20c935465c7e899cd4ddf`
- Original size `4330952` patched size `4322304`
- Code section `.ebc` VA `0x10735000`
- SizeOfImage `0x736000` checksum `0x42efb3`
- Orphaned Authenticode overlay dropped. The security directory was already empty.

- `0x100a1450` reject existing entity index -> ent_existing 0x10735000 `e9ab3b6900909090`
- `0x100a1a00` reject packet entity index -> ent_lookup 0x10735035 `e93036690090909090`
- `0x100b6c2c` exact-file CRC by a direct read -> crc_retry 0x1073508f `e95ee46700909090`
- relocation RVA `0xa1a05` type `3` under `reject packet entity index` is now padding

<!-- /engine -->
<!-- datacache -->

# datacache.dll byte log

32-bit `bin/datacache.dll`. The 64-bit DLL is not in this package.

- Original sha256 `9ced0fa315cbd5df0a52874d3a5748bca1406386fc1c85a24b8c0e023be5cb0e`
- Patched sha256 `4f7371ea50a662738d624c8ce8eb2cfb053704a424dba5a8268e2e9240412105`
- Original size `292808` patched size `283136`
- Code section `.dbc` VA `0x1004d000`
- SizeOfImage `0x4e000` checksum `0x46619`
- Authenticode directory cleared.

- `0x1000c3ac` bound studio header -> mdl_hook 0x1004d000 `e94f0c04009090909090`

<!-- /datacache -->
