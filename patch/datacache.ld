OUTPUT_FORMAT(elf32-i386)
OUTPUT_ARCH(i386)
ENTRY(mdl_hook)
SECTIONS
{
    . = 0x1004d000;
    .text : { *(.text) }
}
