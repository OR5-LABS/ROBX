/* link64.ld -- riscv-tests layout for the Garuda64 ISA testbench (RV64).
   Code in IMEM at 0x0 (reset PC). Data in DRAM at 0x4000_0000: the ISA
   testbench instantiates garuda64_soc with DRAM_BASE = 0x4000_0000 because on
   RV64 a single lui/auipc from code at 0x0 cannot form 0x8000_0000 (the upper
   immediate sign-extends), and the tests address their data with la. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY {
  IMEM (rx) : ORIGIN = 0x00000000, LENGTH = 32K
  DRAM (rw) : ORIGIN = 0x40000000, LENGTH = 64K
}
SECTIONS {
  .text : { KEEP(*(.text.init)) *(.text) *(.text.*) . = ALIGN(4); } > IMEM
  .data : { *(.rodata) *(.rodata.*) *(.srodata*) *(.data) *(.data.*)
            *(.sdata) *(.sdata.*) *(.sbss*) *(.bss) *(.bss.*) *(COMMON)
            . = ALIGN(8); } > DRAM
  _end = .;
}
