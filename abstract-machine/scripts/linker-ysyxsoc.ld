ENTRY(_start)

MEMORY {
  flash (rx)  : ORIGIN = 0x30000000, LENGTH = 16M
  psram (rwx) : ORIGIN = 0x80000000, LENGTH = 8M
}

SECTIONS {
  _pmem_start = ORIGIN(psram);

  .entry ORIGIN(flash) : {
    KEEP(*(entry))
    KEEP(*(.entry*))
  } > flash AT> flash

  ASSERT(SIZEOF(.entry) <= 0x100, "FSBL .entry exceeds 256-byte Flash header window")

  .payload ORIGIN(psram) : AT(ORIGIN(flash) + 0x100) {
    _payload_vma_start = .;
    *(.text*)
    etext = .;
    _etext = .;
    . = ALIGN(8);
    *(.rodata*)
    *(.srodata*)
    . = ALIGN(8);
    *(.data*)
    *(.sdata*)
    . = ALIGN(4);
    _payload_vma_end = .;
    edata = .;
    _data = .;
  } > psram

  _payload_lma = LOADADDR(.payload);

  .bss (NOLOAD) : ALIGN(4) {
    _bss_start = .;
    *(.bss*)
    *(.sbss*)
    *(.scommon)
    *(COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > psram

  . = ALIGN(0x1000);
  _stack_top = .;
  . = _stack_top + 0x8000;
  _stack_pointer = .;
  end = .;
  _end = .;
  _heap_start = ALIGN(0x1000);

  ASSERT(_heap_start <= 0x80800000, "PSRAM overflow")
}
