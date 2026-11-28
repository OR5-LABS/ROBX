/* ROBX RV64: code in IMEM at 0x0 (reset PC), data and signature in DRAM at 0x40000000. */
OUTPUT_ARCH( "riscv" )
ENTRY(_start)

MEMORY
{
  IMEM (rx) : ORIGIN = 0x00000000, LENGTH = 4M
  DRAM (rw) : ORIGIN = 0x40000000, LENGTH = 1M
}

SECTIONS
{
  .text.trap : { KEEP(*(.text.trap)) } > IMEM

  . = 0x00000080;
  .text : { KEEP(*(.text.init)) *(.text) *(.text.*) . = ALIGN(4); } > IMEM

  .data : {
    *(.tohost)
    *(.rodata) *(.rodata.*) *(.srodata*)
    *(.data) *(.data.*) *(.sdata) *(.sdata.*)
    *(.sbss*) *(.bss) *(.bss.*) *(COMMON)
    . = ALIGN(8);
  } > DRAM
  _end = .;
}
