/* link32.ld -- riscv-tests layout for garuda_soc (RV32).
   Code in IMEM at 0x0 (reset PC), data in DRAM at 0x8000_0000. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
  IMEM (rx) : ORIGIN = 0x00000000, LENGTH = 32K
  DRAM (rw) : ORIGIN = 0x80000000, LENGTH = 32K
}
SECTIONS {
  .text : { KEEP(*(.text.init)) *(.text) *(.text.*) . = ALIGN(4); } > IMEM
  .data : { *(.rodata) *(.rodata.*) *(.srodata*) *(.data) *(.data.*)
            *(.sdata) *(.sdata.*) *(.sbss*) *(.bss) *(.bss.*) *(COMMON)
            . = ALIGN(8); } > DRAM
  _end = .;
}
