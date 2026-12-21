# client.dll byte log

32-bit `insurgency/bin/client.dll`. The 64-bit DLL is not in this package.
Caption command copies are bounded in this same cave.

- Original sha256 `10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80`
- Patched sha256 `f465705ea49aae33d7ce35e6fef6d707dd367dfc39e6cf5cd8637c1e1f04acf7`
- Original size `7747528` patched size `8034816`
- Section `.sbc` VA `0x108a3000` file `0x760e00` bytes `57971`
- Section `.sbr` VA `0x108b2000` file `0x76f200` bytes `20844`
- Section `.sbd` VA `0x108b8000` file `0x774400` bytes `218188`
- SizeOfImage `0x8ee000` checksum `0x7b0598`
- Authenticode directory cleared. The original signature cannot cover a patched image.

- Code uses `57971` bytes, `3469` bytes free before the next page. Sections grow automatically.
- Read-only data includes `14538` bytes of embedded resources with alignment and `6306` bytes of other constants, GOT and padding.

### Linked client code contributions

| Assembly module or linked object | Bytes |
|---|---:|
| `base.s` | 1288 |
| `bindings.s` | 316 |
| `pool.s` | 75 |
| `playlist.s` | 589 |
| `scheduler.s` | 3110 |
| `requests.s` | 832 |
| `rows.s` | 1422 |
| `visibility.s` | 2344 |
| `responses.s` | 1367 |
| `callbacks.s` | 1156 |
| `completion.s` | 465 |
| `cache.s` | 921 |
| `home_script.s` | 757 |
| `spawn.s` | 330 |
| `favorites.s` | 1407 |
| `updater.s` | 906 |
| `home_requests.s` | 1815 |
| `services.s` | 506 |
| `profile.s` | 638 |
| `mute.s` | 687 |
| `options.s` | 1494 |
| `caption.s` | 236 |
| `runtime.o` | 20912 |
| `sha256.o` | 993 |
| `upd_mem.o` | 224 |
| `upd.o` | 1118 |
| `upd_win.o` | 6483 |
| `ed25519.o` | 5577 |
| `linker padding` | 3 |
| Total | 57971 |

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
- `0x102214f7` refresh is one request -> hook_refresh 0x108a4502
  - original `8b8ee8030000`
  - patched `e90630680090`
- `0x102229c3` filter change stays local -> hook_filter 0x108a4574
  - original `8b8fe8030000`
  - patched `e9ac1b680090`
- `0x10223c0b` playlist command stays local -> hook_playlist 0x108a45fd
  - original `8b8fe8030000`
  - patched `e9ed09680090`
- `0x1020c338` page show shares the server list -> hook_show 0x108a480a
  - original `ff9060040000`
  - patched `e9cd84690090`
- `0x1020177a` all default coop sorts first -> hook_rank 0x108a4331
  - original `5f5e8bc35b8be55dc21000`
  - patched `e9b22b6a00909090909090`
- `0x1023f630` refresh finished -> hook_complete 0x108a60d3
  - original `566830ba5810`
  - patched `e99e6a660090`
- `0x102224ce` playlist row click -> hook_click 0x108a4686
  - original `e81df0ffff`
  - patched `e8b3216800`
- `0x1022153f` refresh master call -> hook_req 0x108a46e3
  - original `e8acf30100`
  - patched `e89f316800`
- `0x10222a0b` filter master call -> hook_req 0x108a46e3
  - original `e8e0de0100`
  - patched `e8d31c6800`
- `0x10223c53` playlist master call -> hook_req 0x108a46e3
  - original `e898cc0100`
  - patched `e88b0a6800`
- `0x102224dd` gamemode click refilters -> hook_refilter 0x108a47cd
  - original `e8fe210000`
  - patched `e8eb226800`
- `0x10222a1a` soft filter refilters -> hook_refilter 0x108a47cd
  - original `e8c11c0000`
  - patched `e8ae1d6800`
- `0x1024030a` row visibility follows playlist -> hook_vis 0x108a56f8
  - original `84c0884609`
  - patched `e9e9536600`
- `0x10240326` record a live row -> hook_sr 0x108a590e
  - original `e8550b0000`
  - patched `e8e3556600`
- `0x10240e80` status count matches visible rows -> hook_post 0x108a609f
  - original `558bec81ec34010000`
  - patched `e91a52660090909090`
- `0x10240280` skip a filtered row constructor -> hook_alloc 0x108a579e
  - original `6818020000`
  - patched `e919556600`
- `0x1023fe40` read sv_playlist -> hook_rules 0x108a5d24
  - original `558bec81ec28020000`
  - patched `e9df5e660090909090`
- `0x1024002f` rules reply returns -> hook_rules_epi 0x108a5e30
  - original `8be55dc20800`
  - patched `e9fc5d660090`
- `0x1023fd00` rules failure skips row text -> hook_fail_head 0x108a5e0c
  - original `558bec81ec10010000`
  - patched `e90761660090909090`
- `0x1023fdf8` rules query failed -> hook_fail 0x108a5e43
  - original `5f5e5b8be55dc3`
  - patched `e9466066009090`
- `0x1023fe30` rules query finished -> hook_done 0x108a5e4f
  - original `5ec3cccccc`
  - patched `e91a606600`
- `0x1023f130` entry tick starts one rules query -> hook_think 0x108a5cd8
  - original `558bec51568bf1`
  - patched `e9a36b66009090`
- `0x100e346f` client frame runs the ping pass -> hook_frame 0x108a5c4f
  - original `e8ac2a1000`
  - patched `e8db277c00`
- `0x1023bd20` page tick runs the ping pass -> hook_page_think 0x108a5c89
  - original `e92b011c00`
  - patched `e9649f6600`
- `0x1023dde7` sort keeps playlist rows -> hook_sort 0x108a5633
  - original `e834280000`
  - patched `e847786600`
- `0x1023ec20` sort header keeps playlist rows -> hook_sort 0x108a5633
  - original `e8fb190000`
  - patched `e80e6a6600`
- `0x1023ec3e` sort header toggle keeps playlist rows -> hook_sort 0x108a5633
  - original `e8dd190000`
  - patched `e8f0696600`
- `0x10240340` new row sort keeps playlist rows -> hook_sort 0x108a5633
  - original `e8db020000`
  - patched `e8ee526600`
- `0x10240350` ping reply updates the saved row -> hook_ping 0x108a4168
  - original `558bec5156`
  - patched `e9133e6600`
- `0x101416f0` bound caption splitter -> cc_split 0x108a87bc
  - original `558bec538b5d08`
  - patched `e9c77076009090`
- `0x1013e258` bound len cmd -> cc_store_hi 0x108a8799
  - original `66890e83c602`
  - patched `e83ca5760090`
- `0x1013e28c` bound len args -> cc_store_lo 0x108a87a9
  - original `66890a83c202`
  - patched `e818a5760090`
- `0x1013e408` bound norepeat cmd -> cc_store_hi 0x108a8799
  - original `66890e83c602`
  - patched `e88ca3760090`
- `0x1013e43c` bound norepeat args -> cc_store_lo 0x108a87a9
  - original `66890a83c202`
  - patched `e868a3760090`
- `0x10141871` bound name cmd -> cc_store_hi 0x108a8799
  - original `66890e83c602`
  - patched `e8236f760090`
- `0x10226c21` menu stats read steam -> hook_menu 0x108a7c96
  - original `80beb1010000000f84b402000080beb0010000000f85a7020000a1f06164108d55e457528b48048b01ff50088d45e4b9e865731050e8253305008bf8c686b00100000185ff0f8475020000`
  - patched `e97010680090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090`
- `0x10226e9a` menu stats keep the model -> hook_model 0x108a7e0f
  - original `8b96a8010000`
  - patched `e9700f680090`
- `0x1020a67d` menu version includes the patch -> hook_version 0x108a7e2f
  - original `8b0d58bd7510`
  - patched `e9add7690090`
- `0x10232790` menu favorite link -> hook_url 0x108a7385
  - original `558bec81ec0c010000`
  - patched `e9f04b670090909090`
- `0x10201850` pvp playlist max 48 -> hook_maxplayers 0x108a7e79
  - original `8b899c02000085c975048d4131c36a31681cb45610e816fd1d00c3`
  - patched `e924666a0090909090909090909090909090909090909090909090`
- `0x101382e0` muted player chat -> hook_chat 0x108a7f14
  - original `558becb8e0100000`
  - patched `e92ffc7600909090`
- `0x10225b80` settings InsFix tab -> hook_opt 0x108a83b2
  - original `558bec568bf1`
  - patched `e92d28680090`
- `0x102157c0` empty settings row does not crash -> hook_cycle 0x108a81c3
  - original `558bec33c0394508`
  - patched `e9fe296900909090`
- `0x10211140` game settings spam choice -> hook_gs_cmd 0x108a81dd
  - original `558bec83ec10`
  - patched `e99870690090`
- `0x10211079` game settings spam highlight -> hook_gs_sync 0x108a8385
  - original `e8329bffff`
  - patched `e907736900`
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
- Patched sha256 `99d75864593783844b5daf583c3519b027d035795897a191ff8244e764487fcc`
- Original size `4330952` patched size `4322304`
- Code section `.ebc` VA `0x10735000`
- SizeOfImage `0x736000` checksum `0x42d9a9`
- Authenticode overlay dropped and certificate directory cleared.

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
