SECTIONS {
  . = 0x108a3000;
  .text : {
    *(.text)
    *(.text.*)
    __text_end = .;
  }
  . = ALIGN(0x1000);
  .rodata (READONLY) : {
    *(.rodata.insfix)
    __resources_end = .;
    *(.rodata)
    *(.rodata.*)
    *(.got)
    *(.got.plt)
  }
  . = ALIGN(0x1000);
  .data : {
    *(.data)
    *(.data.*)
    *(.bss)
    *(.bss.*)
  }
  /DISCARD/ : { *(.eh_frame*) *(.comment) *(.note*) *(.gnu*) }
}
