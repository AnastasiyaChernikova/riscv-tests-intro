OUTPUT_ARCH("riscv")
ENTRY(_start)

MEMORY
{
  RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 2M
}

SECTIONS
{
  . = 0x80000000;

  .text.init : {
    KEEP(*(.text.init))
  } > RAM

    /*
   * Stack region из snippy.yaml:
   * VMA  = 0x80081000
   * SIZE = 0x00006000
   * top  = 0x80087000
   */
  __stack_top = 0x80087000;

  .tohost 0x80100000 : {
    KEEP(*(.tohost))
  } > RAM
}

/*
 * Это должен быть linker script, который сгенерировал Snippy
 * рядом со snippy.elf.
 */
INCLUDE ./out/snippy.elf.ld