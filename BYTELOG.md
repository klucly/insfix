# client.dll byte log

32-bit `insurgency/bin/client.dll`. The 64-bit DLL is not in this package.
Caption command copies are bounded in this same cave.

- Original sha256 `10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80`
- Patched sha256 `ffff59fe62fc1e0eb48a6046c61d3bf3cc7f1b29c222d1fef014846b260d8238`
- Original size `7747528` patched size `8026624`
- Section `.sbc` VA `0x108a3000` file `0x760e00` bytes `49951`
- Section `.sbr` VA `0x108b0000` file `0x76d200` bytes `20876`
- Section `.sbd` VA `0x108b6000` file `0x772400` bytes `218188`
- SizeOfImage `0x8ec000` checksum `0x7a7d55`
- Authenticode directory cleared. The original signature cannot cover a patched image.

- Code uses `49951` bytes, `3297` bytes free before the next page. Sections grow automatically.
- Read-only data includes `14538` bytes of embedded resources with alignment and `6338` bytes of other constants, GOT and padding.

### Linked client code contributions

| Assembly module or C object | Bytes |
|---|---:|
| `base.s` | 1288 |
| `bindings.s` | 500 |
| `pool.s` | 75 |
| `playlist.s` | 589 |
| `scheduler.s` | 3198 |
| `requests.s` | 966 |
| `rows.s` | 1952 |
| `visibility.s` | 2455 |
| `responses.s` | 1640 |
| `callbacks.s` | 1156 |
| `completion.s` | 540 |
| `cache.s` | 921 |
| `home_script.s` | 1250 |
| `spawn.s` | 460 |
| `favorites.s` | 1576 |
| `updater.s` | 906 |
| `home_requests.s` | 2414 |
| `services.s` | 506 |
| `profile.s` | 736 |
| `mute.s` | 687 |
| `options.s` | 1494 |
| `caption.s` | 236 |
| `browser.o` | 465 |
| `browser_cache.o` | 343 |
| `browser_pool.o` | 374 |
| `browser_home.o` | 901 |
| `sha256.o` | 993 |
| `upd_mem.o` | 167 |
| `upd.o` | 9107 |
| `upd_win.o` | 6479 |
| `ed25519.o` | 5577 |
| Total | 49951 |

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
- `0x102214f7` refresh is one request -> hook_refresh 0x108a4612
  - original `8b8ee8030000`
  - patched `e91631680090`
- `0x102229c3` filter change stays local -> hook_filter 0x108a4684
  - original `8b8fe8030000`
  - patched `e9bc1c680090`
- `0x10223c0b` playlist command stays local -> hook_playlist 0x108a470d
  - original `8b8fe8030000`
  - patched `e9fd0a680090`
- `0x1020c338` page show shares the server list -> hook_show 0x108a491a
  - original `ff9060040000`
  - patched `e9dd85690090`
- `0x1020177a` all default coop sorts first -> hook_rank 0x108a4441
  - original `5f5e8bc35b8be55dc21000`
  - patched `e9c22c6a00909090909090`
- `0x1023f630` refresh finished -> hook_complete 0x108a65fb
  - original `566830ba5810`
  - patched `e9c66f660090`
- `0x102224ce` playlist row click -> hook_click 0x108a4796
  - original `e81df0ffff`
  - patched `e8c3226800`
- `0x1022153f` refresh master call -> hook_req 0x108a47f3
  - original `e8acf30100`
  - patched `e8af326800`
- `0x10222a0b` filter master call -> hook_req 0x108a47f3
  - original `e8e0de0100`
  - patched `e8e31d6800`
- `0x10223c53` playlist master call -> hook_req 0x108a47f3
  - original `e898cc0100`
  - patched `e89b0b6800`
- `0x102224dd` gamemode click refilters -> hook_refilter 0x108a48dd
  - original `e8fe210000`
  - patched `e8fb236800`
- `0x10222a1a` soft filter refilters -> hook_refilter 0x108a48dd
  - original `e8c11c0000`
  - patched `e8be1e6800`
- `0x1024030a` row visibility follows playlist -> hook_vis 0x108a5b0f
  - original `84c0884609`
  - patched `e900586600`
- `0x10240326` record a live row -> hook_sr 0x108a5de6
  - original `e8550b0000`
  - patched `e8bb5a6600`
- `0x10240e80` status count matches visible rows -> hook_post 0x108a65c7
  - original `558bec81ec34010000`
  - patched `e94257660090909090`
- `0x10240280` skip a filtered row constructor -> hook_alloc 0x108a5c76
  - original `6818020000`
  - patched `e9f1596600`
- `0x1023fe40` read sv_playlist -> hook_rules 0x108a624c
  - original `558bec81ec28020000`
  - patched `e90764660090909090`
- `0x1024002f` rules reply returns -> hook_rules_epi 0x108a6358
  - original `8be55dc20800`
  - patched `e92463660090`
- `0x1023fd00` rules failure skips row text -> hook_fail_head 0x108a6334
  - original `558bec81ec10010000`
  - patched `e92f66660090909090`
- `0x1023fdf8` rules query failed -> hook_fail 0x108a636b
  - original `5f5e5b8be55dc3`
  - patched `e96e6566009090`
- `0x1023fe30` rules query finished -> hook_done 0x108a6377
  - original `5ec3cccccc`
  - patched `e942656600`
- `0x1023f130` entry tick starts one rules query -> hook_think 0x108a6200
  - original `558bec51568bf1`
  - patched `e9cb7066009090`
- `0x100e346f` client frame runs the ping pass -> hook_frame 0x108a6177
  - original `e8ac2a1000`
  - patched `e8032d7c00`
- `0x1023bd20` page tick runs the ping pass -> hook_page_think 0x108a61b1
  - original `e92b011c00`
  - patched `e98ca46600`
- `0x1023dde7` sort keeps playlist rows -> hook_sort 0x108a59db
  - original `e834280000`
  - patched `e8ef7b6600`
- `0x1023ec20` sort header keeps playlist rows -> hook_sort 0x108a59db
  - original `e8fb190000`
  - patched `e8b66d6600`
- `0x1023ec3e` sort header toggle keeps playlist rows -> hook_sort 0x108a59db
  - original `e8dd190000`
  - patched `e8986d6600`
- `0x10240340` new row sort keeps playlist rows -> hook_sort 0x108a59db
  - original `e8db020000`
  - patched `e896566600`
- `0x10240350` ping reply updates the saved row -> hook_ping 0x108a4278
  - original `558bec5156`
  - patched `e9233f6600`
- `0x101416f0` bound caption splitter -> cc_split 0x108a9300
  - original `558bec538b5d08`
  - patched `e90b7c76009090`
- `0x1013e258` bound len cmd -> cc_store_hi 0x108a92dd
  - original `66890e83c602`
  - patched `e880b0760090`
- `0x1013e28c` bound len args -> cc_store_lo 0x108a92ed
  - original `66890a83c202`
  - patched `e85cb0760090`
- `0x1013e408` bound norepeat cmd -> cc_store_hi 0x108a92dd
  - original `66890e83c602`
  - patched `e8d0ae760090`
- `0x1013e43c` bound norepeat args -> cc_store_lo 0x108a92ed
  - original `66890a83c202`
  - patched `e8acae760090`
- `0x10141871` bound name cmd -> cc_store_hi 0x108a92dd
  - original `66890e83c602`
  - patched `e8677a760090`
- `0x10226c21` menu stats read steam -> hook_menu 0x108a8778
  - original `80beb1010000000f84b402000080beb0010000000f85a7020000a1f06164108d55e457528b48048b01ff50088d45e4b9e865731050e8253305008bf8c686b00100000185ff0f8475020000`
  - patched `e9521b680090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090`
- `0x10226e9a` menu stats keep the model -> hook_model 0x108a88f1
  - original `8b96a8010000`
  - patched `e9521a680090`
- `0x1020a67d` menu version includes the patch -> hook_version 0x108a8911
  - original `8b0d58bd7510`
  - patched `e98fe2690090`
- `0x10232790` menu favorite link -> hook_url 0x108a7c10
  - original `558bec81ec0c010000`
  - patched `e97b54670090909090`
- `0x10201850` pvp playlist max 48 -> hook_maxplayers 0x108a895b
  - original `8b899c02000085c975048d4131c36a31681cb45610e816fd1d00c3`
  - patched `e906716a0090909090909090909090909090909090909090909090`
- `0x101382e0` muted player chat -> hook_chat 0x108a8a58
  - original `558becb8e0100000`
  - patched `e973077700909090`
- `0x10225b80` settings InsFix tab -> hook_opt 0x108a8ef6
  - original `558bec568bf1`
  - patched `e97133680090`
- `0x102157c0` empty settings row does not crash -> hook_cycle 0x108a8d07
  - original `558bec33c0394508`
  - patched `e942356900909090`
- `0x10211140` game settings spam choice -> hook_gs_cmd 0x108a8d21
  - original `558bec83ec10`
  - patched `e9dc7b690090`
- `0x10211079` game settings spam highlight -> hook_gs_sync 0x108a8ec9
  - original `e8329bffff`
  - patched `e94b7e6900`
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
