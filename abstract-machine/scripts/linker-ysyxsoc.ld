ENTRY(_start)

SECTIONS {
  _pmem_start = 0x80000000;

  .entry 0x30000000 : {
    KEEP(*(entry))
    KEEP(*(.entry*))
    . = 0x100;
  }

  ASSERT(SIZEOF(.entry) == 0x100, "FSBL .entry must fit in 256-byte Flash header window")

  .text 0x80000000 : AT(0x30000100) {
    _payload_vma_start = .;
    *(.text*)
    etext = .;
    _etext = .;
    . = ALIGN(8);
  }

  .rodata : AT(0x30000100 + (ADDR(.rodata) - 0x80000000)) ALIGN(8) {
    *(.rodata*)
    *(.srodata*)
    . = ALIGN(8);
  }

  .data : AT(0x30000100 + (ADDR(.data) - 0x80000000)) ALIGN(8) {
    *(.data*)
    *(.sdata*)
    . = ALIGN(4);
    edata = .;
    _data = .;
  }

  _payload_vma_end = .;
  _payload_lma = LOADADDR(.text);
  _bss_start = ALIGN(8);

  .bss (NOLOAD) : ALIGN(8) {
    *(.bss*)
    *(.sbss*)
    *(.scommon)
    *(COMMON)
    . = ALIGN(4);
    _bss_end = .;
  }

  . = ALIGN(0x1000);
  _stack_top = .;
  . = _stack_top + 0x8000;
  _stack_pointer = .;
  end = .;
  _end = .;
  _heap_start = ALIGN(0x1000);

  ASSERT((LOADADDR(.data) + SIZEOF(.data) - LOADADDR(.text)) == (_payload_vma_end - _payload_vma_start), "Flash LMA / PSRAM VMA skew")
  ASSERT(_heap_start <= 0x80800000, "PSRAM overflow")
}
