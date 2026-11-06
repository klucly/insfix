SECTIONS {
  . = 0x108a3000;
  .text : {
    *(.text)
    *(.text.*)
    *(.rodata)
    *(.rodata.*)
    *(.got)
    *(.got.plt)
  }
  . = 0x108b3000;
  .data : {
    *(.data)
    *(.data.*)
    *(.bss)
    *(.bss.*)
  }
  /DISCARD/ : { *(.eh_frame*) *(.comment) *(.note*) *(.gnu*) }
}
