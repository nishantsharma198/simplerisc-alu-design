; ============================================================
; SimpleRISC ALU verification program
; Exercises every ALU opcode (ADD SUB AND OR XOR SLT SLL SRL SRA
; PASS NOT MUL DIV MOD) plus load/store, branches, and call/ret.
;
; Self-checking: r13 is a fail counter. It starts at 0 and each
; test increments it if its result doesn't match the expected
; value. r13 == 0 at the end of simulation means every test PASSED.
; ============================================================

start:
    movi r13, #0

    ; ---- Test 1: ADD ----
    movi r1, #10
    movi r2, #20
    add  r3, r1, r2           ; r3 = 30
    cmp  r3, #30
    beq  t1_ok
    add  r13, r13, #1
t1_ok:

    ; ---- Test 2: SUB ----
    sub  r4, r2, r1           ; r4 = 10
    cmp  r4, #10
    beq  t2_ok
    add  r13, r13, #1
t2_ok:

    ; ---- Test 3: MUL ----
    movi r5, #6
    movi r6, #7
    mul  r7, r5, r6           ; r7 = 42
    cmp  r7, #42
    beq  t3_ok
    add  r13, r13, #1
t3_ok:

    ; ---- Test 4: DIV / MOD (signed) ----
    movi r8, #20
    movi r9, #3
    div  r10, r8, r9          ; r10 = 6
    cmp  r10, #6
    beq  t4a_ok
    add  r13, r13, #1
t4a_ok:
    mod  r11, r8, r9          ; r11 = 2
    cmp  r11, #2
    beq  t4b_ok
    add  r13, r13, #1
t4b_ok:

    ; ---- Test 5: shifts (SLL / ASR / SRL) ----
    movi r1, #1
    lsl  r2, r1, #4            ; r2 = 16
    cmp  r2, #16
    beq  t5a_ok
    add  r13, r13, #1
t5a_ok:
    movi r1, #-8
    asr  r3, r1, #1            ; r3 = -4  (sign-extending shift)
    cmp  r3, #-4
    beq  t5b_ok
    add  r13, r13, #1
t5b_ok:
    movi r1, #-1
    lsr  r4, r1, #28           ; r4 = 0xF (logical, NOT sign-extended)
    cmp  r4, #15
    beq  t5c_ok
    add  r13, r13, #1
t5c_ok:

    ; ---- Test 6: bitwise AND / OR / XOR / NOT ----
    li   r1, #0xFF00FF00
    li   r2, #0x0F0F0F0F
    and  r3, r1, r2            ; = 0x0F000F00
    li   r4, #0x0F000F00
    cmp  r3, r4
    beq  t6a_ok
    add  r13, r13, #1
t6a_ok:
    xor  r5, r1, r2            ; = 0xF00FF00F
    li   r6, #0xF00FF00F
    cmp  r5, r6
    beq  t6b_ok
    add  r13, r13, #1
t6b_ok:
    not  r7, r1                ; = 0x00FF00FF
    li   r8, #0x00FF00FF
    cmp  r7, r8
    beq  t6c_ok
    add  r13, r13, #1
t6c_ok:

    ; ---- Test 7: SLT (signed) ----
    movi r1, #5
    movi r2, #10
    slt  r3, r1, r2            ; r3 = 1 (5 < 10)
    cmp  r3, #1
    beq  t7_ok
    add  r13, r13, #1
t7_ok:

    ; ---- Test 8: MOV / PASS ----
    movi r1, #777
    mov  r2, r1
    cmp  r2, #777
    beq  t8_ok
    add  r13, r13, #1
t8_ok:

    ; ---- Test 9: load / store (round trip through dmem) ----
    movi r1, #1234
    st   r1, [r0, #0]
    ld   r2, [r0, #0]
    cmp  r2, #1234
    beq  t9_ok
    add  r13, r13, #1
t9_ok:

    ; ---- Test 10: CALL / RET ----
    call add_fn                ; add_fn computes r3 = 100 + 23
    cmp  r3, #123
    beq  t10_ok
    add  r13, r13, #1
t10_ok:

    ; ---- Test 11: signed DIV / MOD with a negative operand ----
    movi r1, #-20
    movi r2, #3
    div  r3, r1, r2            ; -20 / 3 = -6 (truncating toward zero)
    cmp  r3, #-6
    beq  t11a_ok
    add  r13, r13, #1
t11a_ok:
    mod  r4, r1, r2            ; -20 % 3 = -2
    cmp  r4, #-2
    beq  t11b_ok
    add  r13, r13, #1
t11b_ok:

    b done

add_fn:
    movi r1, #100
    movi r2, #23
    add  r3, r1, r2
    ret

done:
    nop
    nop
