/* Test-only addresses; never a chip linker script or firmware startup. */
ENTRY(fixture_root)
SECTIONS
{
    . = 0x00600000;
    .text : { *(.text*) }
    . = 0x00010000;
    .data : { *(.data*) *(.sdata*) }
    .bss (NOLOAD) : { *(.bss*) *(.sbss*) }
}
