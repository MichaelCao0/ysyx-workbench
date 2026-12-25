#!/usr/bin/env python3
"""Generate a clean, legal, public-domain iNES NROM-128 6502 demo ROM (ysyx_demo.nes).

Features:
- Valid 16-byte iNES header (Mapper 0 / NROM-128: 16 KB PRG-ROM + 8 KB CHR-ROM)
- Real 6502 initialization (wait 2 vblanks, load BG+Sprite palettes, draw full
  32x30 nametable checkerboard/border + attribute table, initialize 2x2 OAM meta-sprite)
- Real NMI handler reading NES joypad port $4016 (A, B, Select, Start, Up, Down, Left, Right),
  moving the 16x16 sprite by 4px/frame on directional inputs and toggling palette on A,
  updating OAM via $4014 DMA, and resetting scroll ($2005).
"""

from pathlib import Path
import struct


class Asm6502:
    def __init__(self, origin=0xC000):
        self.origin = origin
        self.code = bytearray()
        self.labels = {}
        self.fixups = []  # (pos, label, mode)

    @property
    def pc(self):
        return self.origin + len(self.code)

    def label(self, name):
        self.labels[name] = self.pc

    def emit(self, *bs):
        for b in bs:
            self.code.append(b & 0xFF)

    def emit16(self, val):
        self.code.append(val & 0xFF)
        self.code.append((val >> 8) & 0xFF)

    def _ref16(self, op, target):
        self.emit(op)
        if isinstance(target, str):
            self.fixups.append((len(self.code), target, "abs"))
            self.emit16(0)
        else:
            self.emit16(target)

    def _branch(self, op, target):
        self.emit(op)
        self.fixups.append((len(self.code), target, "rel"))
        self.emit(0)

    # Instructions used
    def sei(self): self.emit(0x78)
    def cld(self): self.emit(0xD8)
    def clc(self): self.emit(0x18)
    def sec(self): self.emit(0x38)
    def txs(self): self.emit(0x9A)
    def txa(self): self.emit(0x8A)
    def tay(self): self.emit(0xA8)
    def tya(self): self.emit(0x98)
    def pha(self): self.emit(0x48)
    def pla(self): self.emit(0x68)
    def tax(self): self.emit(0xAA)
    def inx(self): self.emit(0xE8)
    def iny(self): self.emit(0xC8)
    def dex(self): self.emit(0xCA)
    def dey(self): self.emit(0x88)
    def lsr_a(self): self.emit(0x4A)
    def rti(self): self.emit(0x40)

    def lda_imm(self, v): self.emit(0xA9, v)
    def ldx_imm(self, v): self.emit(0xA2, v)
    def ldy_imm(self, v): self.emit(0xA0, v)
    def lda_zp(self, a): self.emit(0xA5, a)
    def sta_zp(self, a): self.emit(0x85, a)
    def inc_zp(self, a): self.emit(0xE6, a)
    def rol_zp(self, a): self.emit(0x26, a)
    def and_imm(self, v): self.emit(0x29, v)
    def eor_zp(self, a): self.emit(0x45, a)
    def eor_imm(self, v): self.emit(0x49, v)
    def adc_imm(self, v): self.emit(0x69, v)
    def sbc_imm(self, v): self.emit(0xE9, v)
    def cpx_imm(self, v): self.emit(0xE0, v)
    def cpy_imm(self, v): self.emit(0xC0, v)

    def lda_abs(self, a): self._ref16(0xAD, a)
    def lda_abs_x(self, a): self._ref16(0xBD, a)
    def sta_abs(self, a): self._ref16(0x8D, a)
    def sta_abs_x(self, a): self._ref16(0x9D, a)
    def bit_abs(self, a): self._ref16(0x2C, a)
    def jmp(self, a): self._ref16(0x4C, a)

    def bpl(self, lbl): self._branch(0x10, lbl)
    def bne(self, lbl): self._branch(0xD0, lbl)
    def beq(self, lbl): self._branch(0xF0, lbl)

    def resolve(self):
        for pos, lbl, mode in self.fixups:
            addr = self.labels[lbl]
            if mode == "abs":
                self.code[pos] = addr & 0xFF
                self.code[pos + 1] = (addr >> 8) & 0xFF
            elif mode == "rel":
                rel = addr - (self.origin + pos + 1)
                if not (-128 <= rel <= 127):
                    raise ValueError(f"Branch out of range to {lbl}: {rel}")
                self.code[pos] = rel & 0xFF


def make_tile(rows):
    """Build 16-byte NES 2bpp tile from 8 strings of 8 chars in '0123'."""
    p0 = bytearray(8)
    p1 = bytearray(8)
    for y, row in enumerate(rows):
        b0 = b1 = 0
        for ch in row:
            v = int(ch)
            b0 = (b0 << 1) | (v & 1)
            b1 = (b1 << 1) | ((v >> 1) & 1)
        p0[y] = b0
        p1[y] = b1
    return bytes(p0) + bytes(p1)


def build_chr_rom():
    chr_rom = bytearray(8192)
    tiles = {
        0: [
            "00000000",
            "00000000",
            "00000000",
            "00000000",
            "00000000",
            "00000000",
            "00000000",
            "00000000",
        ],
        1: [  # Brick / framed cyan-blue BG tile
            "33333333",
            "31111112",
            "31222212",
            "31211212",
            "31211212",
            "31222212",
            "31111112",
            "22222222",
        ],
        2: [  # Diamond pattern BG tile
            "11122111",
            "11233211",
            "12322321",
            "23211232",
            "23211232",
            "12322321",
            "11233211",
            "11122111",
        ],
        3: [  # Bright sprite tile (star / hero block)
            "00333300",
            "03222230",
            "32133123",
            "32333323",
            "32311323",
            "32122123",
            "03222230",
            "00333300",
        ],
        4: [  # Solid highlight border tile
            "33333333",
            "32222223",
            "32333323",
            "32322323",
            "32322323",
            "32333323",
            "32222223",
            "33333333",
        ],
    }
    for idx, rows in tiles.items():
        chr_rom[idx * 16 : (idx + 1) * 16] = make_tile(rows)
    return bytes(chr_rom)


def build_prg_rom():
    # ZP variables
    ZP_SPR_X = 0x10
    ZP_SPR_Y = 0x11
    ZP_SPR_ATTR = 0x12
    ZP_BUTTONS = 0x13
    ZP_FRAME = 0x14
    ZP_TMP = 0x15

    a = Asm6502(0xC000)

    # ---- RESET ----
    a.label("reset")
    a.sei()
    a.cld()
    a.lda_imm(0x40)
    a.sta_abs(0x4017)  # Disable APU frame IRQ
    a.ldx_imm(0xFF)
    a.txs()
    a.lda_imm(0x00)
    a.sta_abs(0x2000)  # PPUCTRL = 0 (NMI off)
    a.sta_abs(0x2001)  # PPUMASK = 0 (rendering off)
    a.sta_abs(0x4010)  # DMC IRQ off

    # Wait 2 vblanks
    a.bit_abs(0x2002)
    a.label("vblank1")
    a.bit_abs(0x2002)
    a.bpl("vblank1")

    # Init ZP state & clear OAM buffer ($0200-$02FF) to $FE
    a.lda_imm(0x60)
    a.sta_zp(ZP_SPR_X)
    a.lda_imm(0x58)
    a.sta_zp(ZP_SPR_Y)
    a.lda_imm(0x00)
    a.sta_zp(ZP_SPR_ATTR)
    a.sta_zp(ZP_BUTTONS)
    a.sta_zp(ZP_FRAME)

    a.ldx_imm(0x00)
    a.lda_imm(0xFE)
    a.label("clr_oam")
    a.sta_abs_x(0x0200)
    a.inx()
    a.bne("clr_oam")

    a.label("vblank2")
    a.bit_abs(0x2002)
    a.bpl("vblank2")

    # Load 32-byte palette ($3F00..$3F1F)
    a.bit_abs(0x2002)
    a.lda_imm(0x3F)
    a.sta_abs(0x2006)
    a.lda_imm(0x00)
    a.sta_abs(0x2006)
    a.ldx_imm(0x00)
    a.label("load_pal")
    a.lda_abs_x("palette_data")
    a.sta_abs(0x2007)
    a.inx()
    a.cpx_imm(32)
    a.bne("load_pal")

    # Fill Nametable 0 ($2000..$23BF = 30 rows x 32 cols = 960 bytes)
    a.bit_abs(0x2002)
    a.lda_imm(0x20)
    a.sta_abs(0x2006)
    a.lda_imm(0x00)
    a.sta_abs(0x2006)
    a.ldy_imm(0x00)  # row 0..29
    a.label("nt_row")
    a.ldx_imm(0x00)  # col 0..31
    a.label("nt_col")
    # Border on row 0/29 or col 0/31 -> tile 4; else alternating tile 1 / tile 2
    a.cpy_imm(0)
    a.beq("nt_border")
    a.cpy_imm(29)
    a.beq("nt_border")
    a.cpx_imm(0)
    a.beq("nt_border")
    a.cpx_imm(31)
    a.beq("nt_border")
    # Checker: (x ^ y) & 1 -> tile 1 or tile 2
    a.tya()
    a.sta_zp(ZP_TMP)
    a.txa()
    a.eor_zp(ZP_TMP)
    a.and_imm(0x01)
    a.bne("nt_tile2")
    a.lda_imm(0x01)
    a.jmp("nt_write")
    a.label("nt_tile2")
    a.lda_imm(0x02)
    a.jmp("nt_write")
    a.label("nt_border")
    a.lda_imm(0x04)
    a.label("nt_write")
    a.sta_abs(0x2007)
    a.inx()
    a.cpx_imm(32)
    a.bne("nt_col")
    a.iny()
    a.cpy_imm(30)
    a.bne("nt_row")

    # Fill Attribute Table 0 ($23C0..$23FF = 64 bytes) with alternating palette bits
    a.ldx_imm(0x00)
    a.label("attr_loop")
    a.txa()
    a.and_imm(0x01)
    a.beq("attr_p0")
    a.lda_imm(0x55)
    a.jmp("attr_wr")
    a.label("attr_p0")
    a.lda_imm(0x00)
    a.label("attr_wr")
    a.sta_abs(0x2007)
    a.inx()
    a.cpx_imm(64)
    a.bne("attr_loop")

    # Populate initial 2x2 meta-sprite in $0200..$020F
    a.lda_zp(ZP_SPR_Y)
    a.sta_abs(0x0200)
    a.sta_abs(0x0204)
    a.clc()
    a.adc_imm(8)
    a.sta_abs(0x0208)
    a.sta_abs(0x020C)

    a.lda_imm(0x03)  # tile 3
    a.sta_abs(0x0201)
    a.sta_abs(0x0205)
    a.sta_abs(0x0209)
    a.sta_abs(0x020D)

    a.lda_zp(ZP_SPR_ATTR)
    a.sta_abs(0x0202)
    a.sta_abs(0x0206)
    a.sta_abs(0x020A)
    a.sta_abs(0x020E)

    a.lda_zp(ZP_SPR_X)
    a.sta_abs(0x0203)
    a.sta_abs(0x020B)
    a.clc()
    a.adc_imm(8)
    a.sta_abs(0x0207)
    a.sta_abs(0x020F)

    # Initial OAM DMA + reset scroll + enable rendering & NMI
    a.lda_imm(0x00)
    a.sta_abs(0x2003)
    a.lda_imm(0x02)
    a.sta_abs(0x4014)

    a.bit_abs(0x2002)
    a.lda_imm(0x00)
    a.sta_abs(0x2005)
    a.sta_abs(0x2005)

    a.lda_imm(0x80)  # Enable NMI on VBlank
    a.sta_abs(0x2000)
    a.lda_imm(0x1E)  # Show BG + Sprites + left 8px
    a.sta_abs(0x2001)

    a.label("forever")
    a.jmp("forever")

    # ---- NMI HANDLER ----
    a.label("nmi")
    a.pha()
    a.txa()
    a.pha()
    a.tya()
    a.pha()

    # Read Controller 1 ($4016): strobe 1 -> 0, shift 8 bits into ZP_BUTTONS
    # Bit order in ZP_BUTTONS after 8 shifts:
    # bit7=A, bit6=B, bit5=Sel, bit4=Start, bit3=Up, bit2=Down, bit1=Left, bit0=Right
    a.lda_imm(0x01)
    a.sta_abs(0x4016)
    a.lda_imm(0x00)
    a.sta_abs(0x4016)
    a.ldx_imm(0x08)
    a.label("read_pad")
    a.lda_abs(0x4016)
    a.lsr_a()
    a.rol_zp(ZP_BUTTONS)
    a.dex()
    a.bne("read_pad")

    # Right (bit 0) -> spr_x += 4
    a.lda_zp(ZP_BUTTONS)
    a.and_imm(0x01)
    a.beq("chk_left")
    a.lda_zp(ZP_SPR_X)
    a.clc()
    a.adc_imm(4)
    a.sta_zp(ZP_SPR_X)

    # Left (bit 1) -> spr_x -= 4
    a.label("chk_left")
    a.lda_zp(ZP_BUTTONS)
    a.and_imm(0x02)
    a.beq("chk_down")
    a.lda_zp(ZP_SPR_X)
    a.sec()
    a.sbc_imm(4)
    a.sta_zp(ZP_SPR_X)

    # Down (bit 2) -> spr_y += 4
    a.label("chk_down")
    a.lda_zp(ZP_BUTTONS)
    a.and_imm(0x04)
    a.beq("chk_up")
    a.lda_zp(ZP_SPR_Y)
    a.clc()
    a.adc_imm(4)
    a.sta_zp(ZP_SPR_Y)

    # Up (bit 3) -> spr_y -= 4
    a.label("chk_up")
    a.lda_zp(ZP_BUTTONS)
    a.and_imm(0x08)
    a.beq("chk_a")
    a.lda_zp(ZP_SPR_Y)
    a.sec()
    a.sbc_imm(4)
    a.sta_zp(ZP_SPR_Y)

    # A (bit 7) -> toggle sprite palette bit 0
    a.label("chk_a")
    a.lda_zp(ZP_BUTTONS)
    a.and_imm(0x80)
    a.beq("upd_oam")
    a.lda_zp(ZP_SPR_ATTR)
    a.eor_imm(0x01)
    a.sta_zp(ZP_SPR_ATTR)

    # Update OAM buffer ($0200..$020F)
    a.label("upd_oam")
    a.lda_zp(ZP_SPR_Y)
    a.sta_abs(0x0200)
    a.sta_abs(0x0204)
    a.clc()
    a.adc_imm(8)
    a.sta_abs(0x0208)
    a.sta_abs(0x020C)

    a.lda_zp(ZP_SPR_ATTR)
    a.sta_abs(0x0202)
    a.sta_abs(0x0206)
    a.sta_abs(0x020A)
    a.sta_abs(0x020E)

    a.lda_zp(ZP_SPR_X)
    a.sta_abs(0x0203)
    a.sta_abs(0x020B)
    a.clc()
    a.adc_imm(8)
    a.sta_abs(0x0207)
    a.sta_abs(0x020F)

    # OAM DMA
    a.lda_imm(0x00)
    a.sta_abs(0x2003)
    a.lda_imm(0x02)
    a.sta_abs(0x4014)

    # Reset scroll
    a.bit_abs(0x2002)
    a.lda_imm(0x00)
    a.sta_abs(0x2005)
    a.sta_abs(0x2005)

    a.inc_zp(ZP_FRAME)

    a.pla()
    a.tay()
    a.pla()
    a.tax()
    a.pla()
    a.rti()

    # ---- IRQ ----
    a.label("irq")
    a.rti()

    # ---- PALETTE DATA (32 bytes) ----
    a.label("palette_data")
    pal = [
        # BG palettes 0..3
        0x0F, 0x11, 0x21, 0x30,
        0x0F, 0x16, 0x28, 0x30,
        0x0F, 0x1A, 0x2A, 0x30,
        0x0F, 0x14, 0x24, 0x30,
        # Sprite palettes 0..3
        0x0F, 0x16, 0x2A, 0x37,
        0x0F, 0x12, 0x24, 0x30,
        0x0F, 0x19, 0x29, 0x38,
        0x0F, 0x15, 0x25, 0x35,
    ]
    a.emit(*pal)
    a.resolve()

    prg = bytearray([0xEA] * 16384)  # Fill with NOP
    prg[0 : len(a.code)] = a.code
    # Interrupt vectors at $FFFA..$FFFF (offsets 0x3FFA..0x3FFF)
    struct.pack_into(
        "<HHH",
        prg,
        0x3FFA,
        a.labels["nmi"],
        a.labels["reset"],
        a.labels["irq"],
    )
    return bytes(prg), a.labels


def main():
    out_path = Path(__file__).resolve().parent / "ysyx_demo.nes"
    header = bytes([
        0x4E, 0x45, 0x53, 0x1A,  # "NES\x1a"
        0x01,                    # 1 x 16KB PRG-ROM
        0x01,                    # 1 x 8KB CHR-ROM
        0x01,                    # Mapper 0, vertical mirroring
        0x00,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00,
    ])
    prg, labels = build_prg_rom()
    chr_rom = build_chr_rom()
    rom = header + prg + chr_rom
    out_path.write_bytes(rom)
    print(f"Generated {out_path} ({len(rom)} bytes): reset=${labels['reset']:04X}, nmi=${labels['nmi']:04X}, irq=${labels['irq']:04X}")


if __name__ == "__main__":
    main()
