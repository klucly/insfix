OUTPUT_FORMAT(elf32-i386)
OUTPUT_ARCH(i386)
ENTRY(ent_existing)
SECTIONS
{
    . = 0x10735000;
    .text : { *(.text) }
}
