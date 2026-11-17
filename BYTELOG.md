# client.dll byte log

32-bit `insurgency/bin/client.dll`. The 64-bit DLL is not in this package.
Caption command copies are bounded in this same cave.

- Original sha256 `10358b7b98d66ed42c37ddfc7c2bdd96894faffcf9df0f634f733445e0fa0a80`
- Patched sha256 `bf17dd981fcc437e065618c591af5058c17761bdd8da717ed39423d8651e7775`
- Original size `7747528` patched size `7965696`
- Code section `.sbc` VA `0x108a3000` file `0x760e00` bytes `46284`
- Data section `.sbd` VA `0x108b3000` file `0x76c400` bytes `182176`
- SizeOfImage `0x8e0000` checksum `0x79deca`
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
- `0x102214f7` refresh is one request -> hook_refresh 0x108a42cd
  - original `8b8ee8030000`
  - patched `e9d12d680090`
- `0x102229c3` filter change stays local -> hook_filter 0x108a42fb
  - original `8b8fe8030000`
  - patched `e93319680090`
- `0x10223c0b` playlist command stays local -> hook_playlist 0x108a4364
  - original `8b8fe8030000`
  - patched `e95407680090`
- `0x1020c338` page show shares the server list -> hook_show 0x108a452f
  - original `ff9060040000`
  - patched `e9f281690090`
- `0x1020177a` all default coop sorts first -> hook_rank 0x108a4286
  - original `5f5e8bc35b8be55dc21000`
  - patched `e9072b6a00909090909090`
- `0x1023f630` refresh finished -> hook_complete 0x108a5f54
  - original `566830ba5810`
  - patched `e91f69660090`
- `0x102224ce` playlist row click -> hook_click 0x108a43cd
  - original `e81df0ffff`
  - patched `e8fa1e6800`
- `0x1022153f` refresh master call -> hook_req 0x108a442a
  - original `e8acf30100`
  - patched `e8e62e6800`
- `0x10222a0b` filter master call -> hook_req 0x108a442a
  - original `e8e0de0100`
  - patched `e81a1a6800`
- `0x10223c53` playlist master call -> hook_req 0x108a442a
  - original `e898cc0100`
  - patched `e8d2076800`
- `0x102224dd` gamemode click refilters -> hook_refilter 0x108a44f2
  - original `e8fe210000`
  - patched `e810206800`
- `0x10222a1a` soft filter refilters -> hook_refilter 0x108a44f2
  - original `e8c11c0000`
  - patched `e8d31a6800`
- `0x1024030a` row visibility follows playlist -> hook_vis 0x108a5733
  - original `84c0884609`
  - patched `e924546600`
- `0x10240326` record a live row -> hook_sr 0x108a5a06
  - original `e8550b0000`
  - patched `e8db566600`
- `0x10240280` skip a filtered row constructor -> hook_alloc 0x108a58d7
  - original `6818020000`
  - patched `e952566600`
- `0x1023fe40` read sv_playlist -> hook_rules 0x108a5e20
  - original `558bec81ec28020000`
  - patched `e9db5f660090909090`
- `0x1024002f` rules reply returns -> hook_rules_epi 0x108a5f2c
  - original `8be55dc20800`
  - patched `e9f85e660090`
- `0x1023fd00` rules failure skips row text -> hook_fail_head 0x108a5f08
  - original `558bec81ec10010000`
  - patched `e90362660090909090`
- `0x1023fdf8` rules query failed -> hook_fail 0x108a5f3f
  - original `5f5e5b8be55dc3`
  - patched `e9426166009090`
- `0x1023fe30` rules query finished -> hook_done 0x108a5f4b
  - original `5ec3cccccc`
  - patched `e916616600`
- `0x1023f130` entry tick starts one rules query -> hook_think 0x108a5dd4
  - original `558bec51568bf1`
  - patched `e99f6c66009090`
- `0x1023dde7` sort keeps playlist rows -> hook_sort 0x108a5606
  - original `e834280000`
  - patched `e81a786600`
- `0x1023ec20` sort header keeps playlist rows -> hook_sort 0x108a5606
  - original `e8fb190000`
  - patched `e8e1696600`
- `0x1023ec3e` sort header toggle keeps playlist rows -> hook_sort 0x108a5606
  - original `e8dd190000`
  - patched `e8c3696600`
- `0x10240340` new row sort keeps playlist rows -> hook_sort 0x108a5606
  - original `e8db020000`
  - patched `e8c1526600`
- `0x10240350` ping reply updates the saved row -> hook_ping 0x108a4090
  - original `558bec5156`
  - patched `e93b3d6600`
- `0x101416f0` bound caption splitter -> cc_split 0x108a836f
  - original `558bec538b5d08`
  - patched `e97a6c76009090`
- `0x1013e258` bound len cmd -> cc_store_hi 0x108a834c
  - original `66890e83c602`
  - patched `e8efa0760090`
- `0x1013e28c` bound len args -> cc_store_lo 0x108a835c
  - original `66890a83c202`
  - patched `e8cba0760090`
- `0x1013e408` bound norepeat cmd -> cc_store_hi 0x108a834c
  - original `66890e83c602`
  - patched `e83f9f760090`
- `0x1013e43c` bound norepeat args -> cc_store_lo 0x108a835c
  - original `66890a83c202`
  - patched `e81b9f760090`
- `0x10141871` bound name cmd -> cc_store_hi 0x108a834c
  - original `66890e83c602`
  - patched `e8d66a760090`
- `0x10226c21` menu stats read steam -> hook_menu 0x108a7e96
  - original `80beb1010000000f84b402000080beb0010000000f85a7020000a1f06164108d55e457528b48048b01ff50088d45e4b9e865731050e8253305008bf8c686b00100000185ff0f8475020000`
  - patched `e97012680090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090909090`
- `0x1020a67d` menu version includes the patch -> hook_version 0x108a7f40
  - original `8b0d58bd7510`
  - patched `e9bed8690090`
- `0x10232790` menu favorite link -> hook_url 0x108a7753
  - original `558bec81ec0c010000`
  - patched `e9be4f670090909090`
- `0x10201850` pvp playlist max 48 -> hook_maxplayers 0x108a7f8a
  - original `8b899c02000085c975048d4131c36a31681cb45610e816fd1d00c3`
  - patched `e935676a0090909090909090909090909090909090909090909090`
- `0x101382e0` muted player chat -> hook_chat 0x108a8087
  - original `558becb8e0100000`
  - patched `e9a2fd7600909090`
- `0x100e29f0` install muted voice sounds -> hook_cl_init 0x108a80db
  - original `558bece85854ffff`
  - patched `e9e6567c00909090`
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
