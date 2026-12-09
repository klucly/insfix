# client.dll byte log

32-bit `insurgency/bin/client.dll`. The 64-bit DLL is not in this package.
Caption command copies are bounded in this same cave.

- Original sha256 `10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80`
- Patched sha256 `590b96ebbe986b8b3ad4b65de43039f0682554bacc6ded049ce2fe98473e80b4`
- Original size `7747528` patched size `7994368`
- Code section `.sbc` VA `0x108a3000` file `0x760e00` bytes `57484`
- Data section `.sbd` VA `0x108b3000` file `0x76f000` bytes `199588`
- SizeOfImage `0x8e4000` checksum `0x7a73f6`
- Authenticode directory cleared. The original signature cannot cover a patched image.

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
- `0x102214f7` refresh is one request -> hook_refresh 0x108a43cb
  - original `8b8ee8030000`
  - patched `e9cf2e680090`
- `0x102229c3` filter change stays local -> hook_filter 0x108a4430
  - original `8b8fe8030000`
  - patched `e9681a680090`
- `0x10223c0b` playlist command stays local -> hook_playlist 0x108a44b9
  - original `8b8fe8030000`
  - patched `e9a908680090`
- `0x1020c338` page show shares the server list -> hook_show 0x108a46bd
  - original `ff9060040000`
  - patched `e98083690090`
- `0x1020177a` all default coop sorts first -> hook_rank 0x108a42fa
  - original `5f5e8bc35b8be55dc21000`
  - patched `e97b2b6a00909090909090`
- `0x1023f630` refresh finished -> hook_complete 0x108a63c5
  - original `566830ba5810`
  - patched `e9906d660090`
- `0x102224ce` playlist row click -> hook_click 0x108a4542
  - original `e81df0ffff`
  - patched `e86f206800`
- `0x1022153f` refresh master call -> hook_req 0x108a459f
  - original `e8acf30100`
  - patched `e85b306800`
- `0x10222a0b` filter master call -> hook_req 0x108a459f
  - original `e8e0de0100`
  - patched `e88f1b6800`
- `0x10223c53` playlist master call -> hook_req 0x108a459f
  - original `e898cc0100`
  - patched `e847096800`
- `0x102224dd` gamemode click refilters -> hook_refilter 0x108a4680
  - original `e8fe210000`
  - patched `e89e216800`
- `0x10222a1a` soft filter refilters -> hook_refilter 0x108a4680
  - original `e8c11c0000`
  - patched `e8611c6800`
- `0x1024030a` row visibility follows playlist -> hook_vis 0x108a58e8
  - original `84c0884609`
  - patched `e9d9556600`
- `0x10240326` record a live row -> hook_sr 0x108a5bfc
  - original `e8550b0000`
  - patched `e8d1586600`
- `0x10240e80` status count matches visible rows -> hook_post 0x108a6391
  - original `558bec81ec34010000`
  - patched `e90c55660090909090`
- `0x10240280` skip a filtered row constructor -> hook_alloc 0x108a5a8c
  - original `6818020000`
  - patched `e907586600`
- `0x1023fe40` read sv_playlist -> hook_rules 0x108a6016
  - original `558bec81ec28020000`
  - patched `e9d161660090909090`
- `0x1024002f` rules reply returns -> hook_rules_epi 0x108a6122
  - original `8be55dc20800`
  - patched `e9ee60660090`
- `0x1023fd00` rules failure skips row text -> hook_fail_head 0x108a60fe
  - original `558bec81ec10010000`
  - patched `e9f963660090909090`
- `0x1023fdf8` rules query failed -> hook_fail 0x108a6135
  - original `5f5e5b8be55dc3`
  - patched `e9386366009090`
- `0x1023fe30` rules query finished -> hook_done 0x108a6141
  - original `5ec3cccccc`
  - patched `e90c636600`
- `0x1023f130` entry tick starts one rules query -> hook_think 0x108a5fca
  - original `558bec51568bf1`
  - patched `e9956e66009090`
- `0x1023dde7` sort keeps playlist rows -> hook_sort 0x108a57b4
  - original `e834280000`
  - patched `e8c8796600`
- `0x1023ec20` sort header keeps playlist rows -> hook_sort 0x108a57b4
  - original `e8fb190000`
  - patched `e88f6b6600`
- `0x1023ec3e` sort header toggle keeps playlist rows -> hook_sort 0x108a57b4
  - original `e8dd190000`
  - patched `e8716b6600`
- `0x10240340` new row sort keeps playlist rows -> hook_sort 0x108a57b4
  - original `e8db020000`
  - patched `e86f546600`
- `0x10240350` ping reply updates the saved row -> hook_ping 0x108a4104
  - original `558bec5156`
  - patched `e9af3d6600`
- `0x101416f0` bound caption splitter -> cc_split 0x108a92c6
  - original `558bec538b5d08`
  - patched `e9d17b76009090`
- `0x1013e258` bound len cmd -> cc_store_hi 0x108a92a3
  - original `66890e83c602`
  - patched `e846b0760090`
- `0x1013e28c` bound len args -> cc_store_lo 0x108a92b3
  - original `66890a83c202`
  - patched `e822b0760090`
- `0x1013e408` bound norepeat cmd -> cc_store_hi 0x108a92a3
  - original `66890e83c602`
  - patched `e896ae760090`
- `0x1013e43c` bound norepeat args -> cc_store_lo 0x108a92b3
  - original `66890a83c202`
  - patched `e872ae760090`
- `0x10141871` bound name cmd -> cc_store_hi 0x108a92a3
  - original `66890e83c602`
  - patched `e82d7a760090`
- `0x10226c21` menu stats read steam -> hook_menu 0x108a868e
  - original `80beb1010000000f84b402000080beb0010000000f85a7020000a1f06164108d55e457528b48048b01ff50088d45e4b9e865731050e8253305008bf8c686b00100000185ff0f8475020000`
  - patched `e9681a680090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090`
- `0x10226e9a` menu stats keep the model -> hook_model 0x108a886b
  - original `8b96a8010000`
  - patched `e9cc19680090`
- `0x1020a67d` menu version includes the patch -> hook_version 0x108a888b
  - original `8b0d58bd7510`
  - patched `e909e2690090`
- `0x10232790` menu favorite link -> hook_url 0x108a7d7b
  - original `558bec81ec0c010000`
  - patched `e9e655670090909090`
- `0x10201850` pvp playlist max 48 -> hook_maxplayers 0x108a88d5
  - original `8b899c02000085c975048d4131c36a31681cb45610e816fd1d00c3`
  - patched `e980706a0090909090909090909090909090909090909090909090`
- `0x101382e0` muted player chat -> hook_chat 0x108a89d2
  - original `558becb8e0100000`
  - patched `e9ed067700909090`
- `0x10225b80` settings InsFix tab -> hook_opt 0x108a8e70
  - original `558bec568bf1`
  - patched `e9eb32680090`
- `0x102157c0` empty settings row does not crash -> hook_cycle 0x108a8c81
  - original `558bec33c0394508`
  - patched `e9bc346900909090`
- `0x10211140` game settings spam choice -> hook_gs_cmd 0x108a8c9b
  - original `558bec83ec10`
  - patched `e9567b690090`
- `0x10211079` game settings spam highlight -> hook_gs_sync 0x108a8e43
  - original `e8329bffff`
  - patched `e9c57d6900`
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
