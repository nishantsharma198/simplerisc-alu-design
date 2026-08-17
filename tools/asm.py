#!/usr/bin/env python3
"""
SimpleRISC two-pass assembler.

Encoding (32-bit instructions), matching rtl/decode.vh:
    [31:27] op      (5 bits)
    [26]    Ibit     - 1 if the last operand is an immediate
    [25:22] rd       (4 bits)
    [21:18] rs1      (4 bits)
    [17:14] rs2      (4 bits, used when Ibit=0)
    [17:0]  imm18    (18 bits, used when Ibit=1)
                        imm18[17:16] = mode: 00/11 = sign-extend imm18[15:0]
                                              01    = zero-extend imm18[15:0]
                                              10    = imm18[15:0] << 16
    [26:0]  off27    (branch instructions only; whole lower 27 bits)
                        byte offset = sign_extend(off27) << 2, PC-relative

Registers: r0-r13 general purpose, r14/sp, r15/ra (also usable as r14/r15).

Supported mnemonics:
    add sub mul div mod and or xor slt   rd, rs1, rs2|#imm
    lsl lsr asr                          rd, rs1, rs2|#imm
    not mov                              rd, rs2|#imm
    cmp                                  rs1, rs2|#imm
    ld                                   rd, [rs1, #imm]
    st                                   rsrc, [rs1, #imm]
    b beq bgt call                       label
    ret
    nop
    movi                                 rd, #imm     (alias of 'mov rd, #imm')
    li                                   rd, #imm32   (pseudo-op: full 32-bit
                                                        constant, expands to
                                                        movi (upper16<<16) + or (lower16))
"""
import re
import sys

OPCODES = {
    'add': 0b00000, 'sub': 0b00001, 'mul': 0b00010, 'div': 0b00011,
    'mod': 0b00100, 'cmp': 0b00101, 'and': 0b00110, 'or': 0b00111,
    'not': 0b01000, 'mov': 0b01001, 'lsl': 0b01010, 'lsr': 0b01011,
    'asr': 0b01100, 'nop': 0b01101, 'ld': 0b01110, 'st': 0b01111,
    'beq': 0b10000, 'bgt': 0b10001, 'b': 0b10010, 'call': 0b10011,
    'ret': 0b10100, 'xor': 0b10101, 'slt': 0b10110,
}

THREE_OPERAND = {'add', 'sub', 'mul', 'div', 'mod', 'and', 'or', 'xor', 'slt',
                  'lsl', 'lsr', 'asr'}
TWO_OPERAND_RD_B = {'not', 'mov'}       # rd, rs2|#imm  (rs1 unused/forced 0)
TWO_OPERAND_CMP = {'cmp'}               # rs1, rs2|#imm (no rd)
MEM_OPS = {'ld', 'st'}
BRANCH_OPS = {'beq', 'bgt', 'b', 'call'}
NO_OPERAND = {'ret', 'nop'}


def reg_num(tok):
    tok = tok.strip().lower()
    aliases = {'sp': 14, 'ra': 15}
    if tok in aliases:
        return aliases[tok]
    m = re.fullmatch(r'r(\d+)', tok)
    if not m:
        raise ValueError(f"bad register '{tok}'")
    n = int(m.group(1))
    if not (0 <= n <= 15):
        raise ValueError(f"register out of range: '{tok}'")
    return n


def parse_imm(tok, labels=None, pc=None):
    tok = tok.strip()
    if tok.startswith('#'):
        tok = tok[1:]
    tok = tok.strip()
    try:
        return int(tok, 0)
    except ValueError:
        if labels is not None and tok in labels:
            return labels[tok]
        raise ValueError(f"bad immediate/label '{tok}'")


def encode_imm18(value):
    """Pick the narrowest mode that represents `value` exactly, else error."""
    if -32768 <= value <= 32767:
        mode = 0b00
        c16 = value & 0xFFFF
    elif 0 <= value <= 0xFFFF:
        mode = 0b01
        c16 = value
    elif (value & 0xFFFF) == 0 and 0 <= (value >> 16) <= 0xFFFF:
        mode = 0b10
        c16 = (value >> 16) & 0xFFFF
    else:
        raise ValueError(
            f"immediate {value} does not fit in an 18-bit encoded field "
            f"(use the 'li' pseudo-op for arbitrary 32-bit constants)")
    return (mode << 16) | c16


def strip_comment(line):
    idx = line.find(';')
    if idx != -1:
        line = line[:idx]
    return line.rstrip()


def tokenize_operands(rest):
    rest = rest.strip()
    if not rest:
        return []
    # split on commas, but keep bracketed "[rs1, #imm]" pairs together
    parts = []
    depth = 0
    cur = ''
    for ch in rest:
        if ch == '[':
            depth += 1
            cur += ch
        elif ch == ']':
            depth -= 1
            cur += ch
        elif ch == ',' and depth == 0:
            parts.append(cur.strip())
            cur = ''
        else:
            cur += ch
    if cur.strip():
        parts.append(cur.strip())
    return parts


def parse_mem_operand(tok):
    """'[rs1, #imm]' or '[rs1]' -> (rs1, imm)"""
    m = re.fullmatch(r'\[\s*([a-zA-Z0-9]+)\s*(?:,\s*(.+))?\]', tok.strip())
    if not m:
        raise ValueError(f"bad memory operand '{tok}'")
    rs1 = reg_num(m.group(1))
    imm = parse_imm(m.group(2)) if m.group(2) else 0
    return rs1, imm


def assemble(lines):
    raw_lines = []
    for lineno, raw in enumerate(lines, 1):
        line = strip_comment(raw).strip()
        if line:
            raw_lines.append((lineno, line))

    # ---- pass 1: resolve labels & pseudo-op instruction counts ----
    labels = {}
    tmp_addr = 0
    pending = []
    for lineno, line in raw_lines:
        while ':' in line:
            lbl, line = line.split(':', 1)
            lbl = lbl.strip()
            if lbl:
                labels[lbl] = tmp_addr
            line = line.strip()
            if not line:
                break
        if not line:
            continue
        mnem = line.split()[0].lower()
        tmp_addr += 8 if mnem == 'li' else 4
        pending.append((lineno, line))

    # ---- pass 2: encode ----
    words = []
    addr = 0
    for lineno, line in pending:
        m = re.match(r'^([A-Za-z_]\w*)\s*(.*)$', line)
        if not m:
            raise ValueError(f"line {lineno}: cannot parse '{line}'")
        mnem_raw, rest = m.group(1), m.group(2)
        mnem = mnem_raw.lower()
        if mnem == 'movi':
            mnem = 'mov'

        if mnem == 'li':
            ops = tokenize_operands(rest)
            if len(ops) != 2:
                raise ValueError(f"line {lineno}: 'li rd, #imm32' expects 2 operands")
            rd = reg_num(ops[0])
            val = parse_imm(ops[1], labels, addr) & 0xFFFFFFFF
            upper = (val >> 16) & 0xFFFF
            lower = val & 0xFFFF
            imm18_1 = (0b10 << 16) | upper           # movi rd, #(upper<<16)
            words.append((OPCODES['mov'] << 27) | (1 << 26) | (rd << 22) | (0 << 18) | imm18_1)
            addr += 4
            imm18_2 = (0b01 << 16) | lower            # or rd, rd, #lower (zero-extend)
            words.append((OPCODES['or'] << 27) | (1 << 26) | (rd << 22) | (rd << 18) | imm18_2)
            addr += 4
            continue

        if mnem not in OPCODES:
            raise ValueError(f"line {lineno}: unknown mnemonic '{mnem_raw}'")
        opnum = OPCODES[mnem]
        ops = tokenize_operands(rest)

        if mnem in NO_OPERAND:
            word = (opnum << 27)

        elif mnem in BRANCH_OPS:
            if len(ops) != 1:
                raise ValueError(f"line {lineno}: '{mnem}' expects a target label")
            target = parse_imm(ops[0], labels, addr)
            byte_off = target - addr
            if byte_off % 4 != 0:
                raise ValueError(f"line {lineno}: branch target not 4-byte aligned")
            off27 = (byte_off >> 2) & 0x7FFFFFF
            word = (opnum << 27) | off27

        elif mnem in MEM_OPS:
            if len(ops) != 2:
                raise ValueError(f"line {lineno}: '{mnem}' expects 'reg, [rs1, #imm]'")
            rd_or_src = reg_num(ops[0])
            rs1, imm = parse_mem_operand(ops[1])
            imm18 = encode_imm18(imm)
            word = (opnum << 27) | (1 << 26) | (rd_or_src << 22) | (rs1 << 18) | imm18

        elif mnem in TWO_OPERAND_CMP:
            if len(ops) != 2:
                raise ValueError(f"line {lineno}: 'cmp' expects 'rs1, rs2|#imm'")
            rs1 = reg_num(ops[0])
            b_tok = ops[1].strip()
            if b_tok.startswith('#'):
                imm18 = encode_imm18(parse_imm(b_tok, labels, addr))
                word = (opnum << 27) | (1 << 26) | (0 << 22) | (rs1 << 18) | imm18
            else:
                rs2 = reg_num(b_tok)
                word = (opnum << 27) | (0 << 26) | (0 << 22) | (rs1 << 18) | (rs2 << 14)

        elif mnem in TWO_OPERAND_RD_B:
            if len(ops) != 2:
                raise ValueError(f"line {lineno}: '{mnem}' expects 'rd, rs2|#imm'")
            rd = reg_num(ops[0])
            b_tok = ops[1].strip()
            if b_tok.startswith('#'):
                imm18 = encode_imm18(parse_imm(b_tok, labels, addr))
                word = (opnum << 27) | (1 << 26) | (rd << 22) | (0 << 18) | imm18
            else:
                rs2 = reg_num(b_tok)
                word = (opnum << 27) | (0 << 26) | (rd << 22) | (0 << 18) | (rs2 << 14)

        elif mnem in THREE_OPERAND:
            if len(ops) != 3:
                raise ValueError(f"line {lineno}: '{mnem}' expects 'rd, rs1, rs2|#imm'")
            rd = reg_num(ops[0])
            rs1 = reg_num(ops[1])
            b_tok = ops[2].strip()
            if b_tok.startswith('#'):
                imm18 = encode_imm18(parse_imm(b_tok, labels, addr))
                word = (opnum << 27) | (1 << 26) | (rd << 22) | (rs1 << 18) | imm18
            else:
                rs2 = reg_num(b_tok)
                word = (opnum << 27) | (0 << 26) | (rd << 22) | (rs1 << 18) | (rs2 << 14)

        else:
            raise ValueError(f"line {lineno}: unhandled mnemonic '{mnem}'")

        words.append(word & 0xFFFFFFFF)
        addr += 4

    return words


def main():
    if len(sys.argv) != 3:
        print("usage: asm.py <input.asm> <output.hex>", file=sys.stderr)
        sys.exit(1)
    src_path, out_path = sys.argv[1], sys.argv[2]
    with open(src_path) as f:
        lines = f.readlines()
    words = assemble(lines)
    with open(out_path, 'w') as f:
        for w in words:
            f.write(f"{w:08x}\n")
    print(f"assembled {len(words)} instructions -> {out_path}")


if __name__ == '__main__':
    main()
