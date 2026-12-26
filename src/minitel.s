.setcpu "65C02"
.segment "MINITEL"

; External programs call these two at fixed addresses
.assert CHRIN = $E11D, error, "CHRIN must stay at $E11D"
.assert CHROUT = $E12F, error, "CHROUT must stay at $E12F"

; Minitel Demo
; Simple demo to show some functions of the Minitel terminal controlled via a 6502

SPEED300 = $52 ; 300 baud
SPEED1200 = $64 ; 1200 baud
SPEED4800 = $76 ; 4800 baud
SPEED9600 = $7F ; 9600 baud only for Minitel 2

; Control codes
ESC             = $1B    ; Escape character
FF              = $0C    ; Form Feed (clear screen)
RS              = $1E    ; Record Separator (home position)
US              = $1F    ; Unit Separator (position cursor)

; Minitel Protocol codes
PRO1           = $39    ; PRO1 command
PRO2           = $3A    ; PRO2 command
PRO3           = $3B    ; PRO3 command

; Minitel special commands
FNCT_STOP       = $6A    ; STOP function code
FNCT_START      = $69    ; START function code
ETENDU          = $41    ; EXTENDED keyboard command
ROULEAU         = $43    ; Scroll mode command
LOWERCASE       = $45    ; Lowercase mode command

; Minitel routing codes
AIGUILLAGE_OFF  = $60    ; Routing OFF command
AIGUILLAGE_ON   = $61    ; Routing ON command

EMISSION_ECRAN    = $50
EMISSION_CLAVIER  = $51
EMISSION_MODEM    = $52
EMISSION_PRISE    = $53
RECEPTION_ECRAN   = $58
RECEPTION_CLAVIER = $59
RECEPTION_MODEM   = $5A
RECEPTION_PRISE   = $5B

RST  = $7F  ; Reset command
CON  = $11  ; Cursor ON
COFF = $14  ; Cursor OFF
SO   = $0E  ; Shift Out : Accès au jeu G1. => Mode semi-graphique
SI   = $0F  ; Shift In : Accès au jeu G0.  => Mode alphanumérique
; Graphical characters in semi-graphical mode
; The case is made of 2x3 blocks, each block can be either empty or filled.
; The blocks are numbered as follows:
;  0 1
;  2 3
;  4 6
; Each block corresponds to a bit in the character byte where bit 0 is block 0, bit 1 is block 1, etc.
; Bit 5 is always 1 (except for full character) and 7 is always 0.
; Example: 0x5F = %01011111 will display all blocks filled.
LEFT_HALF_GRAPHICAL_CHAR = $35 ; %00110101 : Character to display a left half graphical char in semi-graphical mode
RIGHT_HALF_GRAPHICAL_CHAR = $6A ; %01101010 : Character to display a right half graphical char in semi-graphical mode
PLAIN_GRAPHICAL_CHAR = $5F ; %01011111 : Character to display a plain graphical char in semi-graphical mode

; TODO not tested yet; minitel printer
; Send to printer sequence:
;$13 DC3
;$54 T
;$13 DC3
;$5C \
;$1B ESC
;$21 !
;$38 8
;$0C FormFeed
;$1B ESC
;$21 !
;$2D -
;$38 8
; Wait for 300ms (or 300 000 cycles - ish)
;
;... whatever to print ...
;
;$1B ESC
;$2D -
;$3A :
;$1B ESC
;$35 5
;$40 @
;$1B ESC
;$21 !
;$3A :
;$13 DC3
;$5C \
;$13 DC3
;$54 T
START_PRINTER:
    lda #$13
    jsr SEND_BYTE
    lda #$54
    jsr SEND_BYTE
    lda #$13
    jsr SEND_BYTE
    lda #$5C
    jsr SEND_BYTE
    lda #ESC
    jsr SEND_BYTE
    lda #$21
    jsr SEND_BYTE
    lda #$38
    jsr SEND_BYTE
    lda #$0C
    jsr SEND_BYTE
    lda #ESC
    jsr SEND_BYTE
    lda #$21
    jsr SEND_BYTE
    lda #$2D
    jsr SEND_BYTE
    lda #$38
    jsr SEND_BYTE
delay300ms:
    ldx #$FF         ; 	2 cycles
@delay_loop1:
    ldy #$FF         ; 	2 cycles
@delay_loop2:
    nop              ; 	2 cycles
    dey              ; 	2 cycles
    bne @delay_loop2 ; 	2 cycles if branch taken, 3 if not
                     ;  256 * (2 + 2 + 2) = 1536 cycles
    dex              ; 	2 cycles
    bne @delay_loop1 ; 	2 cycles if branch taken, 3 if not
                     ;  256 * (2 + 1536) = 393728 cycles
    rts

CLOSE_PRINTER:
    lda #ESC
    jsr SEND_BYTE
    lda #$2D
    jsr SEND_BYTE
    lda #$3A
    jsr SEND_BYTE
    lda #ESC
    jsr SEND_BYTE
    lda #$35
    jsr SEND_BYTE
    lda #$40
    jsr SEND_BYTE
    lda #ESC
    jsr SEND_BYTE
    lda #$21
    jsr SEND_BYTE
    lda #$3A
    jsr SEND_BYTE
    lda #$13
    jsr SEND_BYTE
    lda #$5C
    jsr SEND_BYTE
    lda #$13
    jsr SEND_BYTE
    lda #$54
    jsr SEND_BYTE
    rts

;-----------------------------------------------------
; Delay loop to allow Minitel time to process command
;-----------------------------------------------------
DOUBLE_DELAY:    
; just a dumb loop for now
    ldx #$FF
@loop1:
    ldy #$FF
@loop2:
    dey
    bne @loop2
    dex
    bne @loop1
    rts

;-----------------------------------------------------
; Reset the Minitel
;-----------------------------------------------------
RESET_MINITEL:
    ; ESC 0x39 0x7F
    ; Send ESC
    lda #ESC
    jsr SEND_BYTE

    ; Send PRO1 sequence
    lda #PRO1
    jsr SEND_BYTE

    ; Send PRO1 sequence
    lda #RST
    jsr SEND_BYTE

    rts

;-----------------------------------------------------
; Exchanges with the Minitel: send a command, then check its answer
;
; Every command below returns:
;   carry set   = the Minitel confirmed that it is in the requested state
;   carry clear = no answer, or the Minitel answered that it is in another state
; Modifies: A, X, Y. Interrupts must be enabled: answers arrive through the
; input buffer, which is emptied before each command (pending keys are lost).
;-----------------------------------------------------

; Scratch RAM, only used during an exchange
MT_CMD          = $02F9  ; Offset in MT_TABLE of the command being sent
MT_TRIES        = $02FA  ; Attempts left
MT_REPLY        = $02FB  ; Offset in MT_TABLE of the expected answer
MT_TIMER        = $02FC  ; Timeout counter (2 bytes)
MT_NEW_CTRL     = $02FE  ; ACIA control value for the requested speed
MT_OLD_CTRL     = $02FF  ; ACIA control value for the previous speed

MODE_ATTEMPTS   = 2
SPEED_ATTEMPTS  = 3
REPLY_TIMEOUT   = 50     ; x 8.2 ms at 1 MHz = about 0.4 s

PROG            = $6B    ; Set speed command
STATUS_VITESSE  = $74    ; Ask for current speed
REP_VITESSE     = $75    ; Answer: PRO2, $75, speed
REP_STATUS      = $73    ; Answer: PRO2, $73, status (screen modes)
                         ;     or: PRO3, $73, $59, status (keyboard)
REP_AIGUILLAGE  = $63    ; Answer: PRO3, $63, module, status

; Bits of the status bytes
STATUS_ROULEAU  = %00000010 ; Screen modes: 1 = scroll, 0 = page
STATUS_MINUSC   = %00001000 ; Screen modes: 1 = lowercase, 0 = uppercase
STATUS_ETENDU   = %00000001 ; Keyboard: 1 = extended
STATUS_CLAVIER  = %00000010 ; Routing: 1 = linked to the keyboard

; Each entry: bytes to send, 0, start of the answer, 0, mask, expected value.
; The answer's last byte is a status: it is ANDed with mask, then compared.
; The ESC that starts every command and every answer is left out.
; The table must stay under 256 bytes (8 bit offsets).
MT_TABLE:
; A speed command is only sent; the entry that follows it asks for the speed.
CMD_4800:
    .byte PRO2, PROG, SPEED4800, 0
    .byte PRO1, STATUS_VITESSE, 0
    .byte PRO2, REP_VITESSE, 0, $7F, SPEED4800
CMD_1200:
    .byte PRO2, PROG, SPEED1200, 0
    .byte PRO1, STATUS_VITESSE, 0
    .byte PRO2, REP_VITESSE, 0, $7F, SPEED1200
CMD_ECHO_OFF:
    .byte PRO3, AIGUILLAGE_OFF, RECEPTION_MODEM, EMISSION_CLAVIER, 0
    .byte PRO3, REP_AIGUILLAGE, RECEPTION_MODEM, 0, STATUS_CLAVIER, 0
CMD_SCROLL:
    .byte PRO2, FNCT_START, ROULEAU, 0
    .byte PRO2, REP_STATUS, 0, STATUS_ROULEAU, STATUS_ROULEAU
CMD_PAGE:
    .byte PRO2, FNCT_STOP, ROULEAU, 0
    .byte PRO2, REP_STATUS, 0, STATUS_ROULEAU, 0
CMD_UPPERCASE:
    .byte PRO2, FNCT_STOP, LOWERCASE, 0
    .byte PRO2, REP_STATUS, 0, STATUS_MINUSC, 0
CMD_LOWERCASE:
    .byte PRO2, FNCT_START, LOWERCASE, 0
    .byte PRO2, REP_STATUS, 0, STATUS_MINUSC, STATUS_MINUSC
CMD_EXTENDED:
    .byte PRO3, FNCT_START, RECEPTION_CLAVIER, ETENDU, 0
    .byte PRO3, REP_STATUS, RECEPTION_CLAVIER, 0, STATUS_ETENDU, STATUS_ETENDU
CMD_STANDARD:
    .byte PRO3, FNCT_STOP, RECEPTION_CLAVIER, ETENDU, 0
    .byte PRO3, REP_STATUS, RECEPTION_CLAVIER, 0, STATUS_ETENDU, 0
MT_TABLE_END:
.assert MT_TABLE_END - MT_TABLE <= 256, error, "MT_TABLE is too long"

;-----------------------------------------------------
; Switch the Minitel AND the ACIA to 1200 / 4800 baud
; The ACIA only stays at the new speed if the Minitel answers at that speed
; (carry set). Otherwise it goes back to the previous one (carry clear).
; Also works if the Minitel was already at the new speed (reset of the Memo-1
; alone): it misses the command but answers the question that follows.
;-----------------------------------------------------
SEND_1200_COMMAND:
    ldy #CMD_1200-MT_TABLE
    lda #ACIA_CTRL_1S7B_1200
    bra SET_SPEED
SEND_4800_COMMAND:
    ldy #CMD_4800-MT_TABLE
    lda #ACIA_CTRL_1S7B_4800
SET_SPEED:
    sty MT_CMD
    sta MT_NEW_CTRL
    lda ACIA_CTRL
    sta MT_OLD_CTRL
    lda #SPEED_ATTEMPTS
    sta MT_TRIES
@again:
    ldy MT_CMD
    jsr MINITEL_SEND        ; Y = the "ask for speed" entry on return
    phy
    jsr DOUBLE_DELAY        ; The last byte must be out before the ACIA changes speed
    ply
    lda MT_NEW_CTRL
    sta ACIA_CTRL
    jsr MINITEL_ASK
    bcs @done
    lda MT_OLD_CTRL         ; Not confirmed: back to the previous speed
    sta ACIA_CTRL
    dec MT_TRIES            ; (does not change carry)
    bne @again
@done:
    rts

;-----------------------------------------------------
; Mode commands
;-----------------------------------------------------
; Disable local echo (cut the keyboard -> modem routing)
DISABLE_ECHO:
    ldy #CMD_ECHO_OFF-MT_TABLE
    bra MINITEL_COMMAND

; Scroll mode
SCROLL_MODE:
    ldy #CMD_SCROLL-MT_TABLE
    bra MINITEL_COMMAND

; Page mode
PAGE_MODE:
    ldy #CMD_PAGE-MT_TABLE
    bra MINITEL_COMMAND

; Uppercase keyboard
UPPERCASE_MODE:
    ldy #CMD_UPPERCASE-MT_TABLE
    bra MINITEL_COMMAND

; Lowercase keyboard
LOWERCASE_MODE:
    ldy #CMD_LOWERCASE-MT_TABLE
    bra MINITEL_COMMAND

; Extended keyboard
EXTENDED_KEYBOARD_MODE:
    ldy #CMD_EXTENDED-MT_TABLE
    bra MINITEL_COMMAND

; Standard keyboard
STANDARD_KEYBOARD_MODE:
    ldy #CMD_STANDARD-MT_TABLE
    ; Fall through to MINITEL_COMMAND

;-----------------------------------------------------
; Send a command until the Minitel confirms it, MODE_ATTEMPTS times at most
; Input: Y = offset of the entry in MT_TABLE
; Output: carry set if confirmed
;-----------------------------------------------------
MINITEL_COMMAND:
    sty MT_CMD
    lda #MODE_ATTEMPTS
    sta MT_TRIES
@again:
    ldy MT_CMD
    jsr MINITEL_ASK
    bcs @done
    dec MT_TRIES            ; (does not change carry)
    bne @again
@done:
    rts

;-----------------------------------------------------
; Send ESC, then the bytes of an entry up to its 0
; Input: Y = offset in MT_TABLE
; Output: Y = offset of what follows the 0
;-----------------------------------------------------
MINITEL_SEND:
    lda #ESC
@send:
    jsr SEND_BYTE
    lda MT_TABLE,y
    iny
    cmp #0
    bne @send
    rts

;-----------------------------------------------------
; Send a command once and wait for its answer
; Input: Y = offset of the entry in MT_TABLE
; Output: carry set if the Minitel is in the requested state
;-----------------------------------------------------
MINITEL_ASK:
    jsr CLEAR_BUFFER        ; Forget keys and late answers
    jsr MINITEL_SEND
    sty MT_REPLY
    stz MT_TIMER
    lda #REPLY_TIMEOUT
    sta MT_TIMER+1
@ignore:
    ldy #0                  ; Y = 0: not inside an answer, wait for ESC
@wait:
    dec MT_TIMER            ; Counts even when bytes arrive, so that noise on
    bne @poll               ; the line cannot block us here
    dec MT_TIMER+1
    beq @failed
@poll:
    jsr BUFFER_SIZE
    beq @wait
    jsr READ_BUFFER         ; Not CHRIN: it would echo the answer
    cmp #ESC
    bne @not_esc
    ldy MT_REPLY            ; ESC always starts a new answer
    bra @wait
@not_esc:
    cpy #0
    beq @wait
    tax
    lda MT_TABLE,y
    beq @status             ; Start of the answer matched: this is the status
    txa
    cmp MT_TABLE,y
    bne @ignore             ; Not the answer we are waiting for
    iny
    bra @wait
@status:
    txa
    and MT_TABLE+1,y
    cmp MT_TABLE+2,y
    beq @confirmed
@failed:
    clc
    rts
@confirmed:
    sec
    rts

;-----------------------------------------------------
; Enable graphic mode
;-----------------------------------------------------
GRAPHIC_MODE:
    lda #SO
    jsr SEND_BYTE
    rts
    
;-----------------------------------------------------
; Enable text mode
;-----------------------------------------------------
TEXT_MODE:
    lda #SI
    jsr SEND_BYTE
    rts
    
;-----------------------------------------------------
; Basic screen and text functions
;-----------------------------------------------------

; Clear screen (FF) - Legacy simple method
CLEAR_SCREEN_SIMPLE:
    lda #FF
    jsr SEND_BYTE
    rts

; Clear screen using CSI sequence - Clear entire screen (0x1B 0x5B 2 J)
; Equivalent to clearScreen() in the C++ library
CLEAR_SCREEN:
    jsr SEND_CSI       ; Send 0x1B 0x5B sequence
    lda #$32           ; '2' parameter
    jsr SEND_BYTE
    lda #$4A           ; 'J' command
    jsr SEND_BYTE
    rts

; Clear screen from cursor to end of screen (0x1B 0x5B J)
; Equivalent to clearScreenFromCursor() in the C++ library
CLEAR_SCREEN_FROM_CURSOR:
    jsr SEND_CSI       ; Send 0x1B 0x5B sequence
    lda #$4A           ; 'J' command
    jsr SEND_BYTE
    rts

; Clear screen from beginning to cursor position (0x1B 0x5B 1 J)
; Equivalent to clearScreenToCursor() in the C++ library
CLEAR_SCREEN_TO_CURSOR:
    jsr SEND_CSI       ; Send 0x1B 0x5B sequence
    lda #$31           ; '1' parameter
    jsr SEND_BYTE
    lda #$4A           ; 'J' command
    jsr SEND_BYTE
    rts

; Clear line from cursor to end of line (0x1B 0x5B K)
; Equivalent to clearLineFromCursor() in the C++ library
CLEAR_LINE_FROM_CURSOR:
    jsr SEND_CSI       ; Send 0x1B 0x5B sequence
    ; No parameter needed (0 is default)
    lda #$4B           ; 'K' command
    jsr SEND_BYTE
    rts

; Clear line from beginning to cursor position (0x1B 0x5B 1 K)
; Equivalent to clearLineToCursor() in the C++ library
CLEAR_LINE_TO_CURSOR:
    jsr SEND_CSI       ; Send 0x1B 0x5B sequence
    lda #$31           ; '1' parameter
    jsr SEND_BYTE
    lda #$4B           ; 'K' command
    jsr SEND_BYTE
    rts

; Clear entire line (0x1B 0x5B 2 K)
; Equivalent to clearLine() in the C++ library
CLEAR_LINE:
    jsr SEND_CSI       ; Send 0x1B 0x5B sequence
    lda #$32           ; '2' parameter
    jsr SEND_BYTE
    lda #$4B           ; 'K' command
    jsr SEND_BYTE
    rts

;-----------------------------------------------------
; Cursor functions
;-----------------------------------------------------

; Move cursor to home position (RS)
CURSOR_HOME:
    lda #RS
    jsr SEND_BYTE
    rts

; Enable cursor (CON)
CURSOR_ON:
    lda #CON
    jsr SEND_BYTE
    rts

; Disable cursor (COFF)
CURSOR_OFF:
    lda #COFF
    jsr SEND_BYTE
    rts

; Move cursor left by N positions
; Input: A register contains number of positions (0-80)
MOVE_CURSOR_LEFT:
    pha
    jsr SEND_CSI
    pla
    jsr WRITE_BYTES_P
    lda #$44
    jsr SEND_BYTE
    rts

; Move cursor right by N positions
; Input: A register contains number of positions (0-80)
MOVE_CURSOR_RIGHT:
    pha
    jsr SEND_CSI
    pla
    jsr WRITE_BYTES_P
    lda #$43
    jsr SEND_BYTE
    rts

; Move cursor down by N positions
; Input: A register contains number of positions (0-26)
MOVE_CURSOR_DOWN:
    pha
    jsr SEND_CSI
    pla
    jsr WRITE_BYTES_P
    lda #$42
    jsr SEND_BYTE
    rts

; Move cursor up by N positions
; Input: A register contains number of positions (0-26)
MOVE_CURSOR_UP:
    pha
    jsr SEND_CSI
    pla
    jsr WRITE_BYTES_P
    lda #$41
    jsr SEND_BYTE
    rts

; Move cursor to position (row, col)
; Input: X = column (1-80), Y = row (1-26)
; Modifies A register
MOVE_CURSOR_TO_XY:
    phx
    phy
    jsr SEND_CSI
    phx
    tya
    jsr WRITE_BYTES_P
    lda #$3B
    jsr SEND_BYTE
    plx
    txa
    jsr WRITE_BYTES_P
    lda #$48
    jsr SEND_BYTE
    ply
    plx
    rts

SEND_CSI:
    lda #ESC
    jsr SEND_BYTE
    lda #$5B
    jsr SEND_BYTE
    rts

;-----------------------------------------------------
; Send byte to Minitel via ACIA
;-----------------------------------------------------
SEND_BYTE:
    sta ACIA_DATA           ; Output character.
    pha                     ; Save A.
@tx_wait:
    lda ACIA_STATUS         ; Check status register
    and #$10                ; Check TDRE (bit 4 TX Buffer Empty flag)
    beq @tx_wait            ; If not set, keep waiting
    pla                     ; Restore A.
    rts                     ; Return.

;-----------------------------------------------------
; Write parameter bytes for Minitel commands
; Input: A register contains the parameter value (0-99)
; Converts number to ASCII representation for Minitel
; For values ≤9, sends single digit
; For values >9, sends two digits
;-----------------------------------------------------
WRITE_BYTES_P:
    cmp #10                 ; Compare with 10
    bcc @single_digit       ; If less than 10, branch to @single_digit
    
    ; Handle two digits (10-99)
    pha                     ; Save original value
    
    ; Divide by 10 to get tens digit
    ldx #0                  ; Initialize quotient (tens digit) to 0
@div_loop:
    cmp #10                 ; Compare with 10
    bcc @div_done            ; If less than 10, division is done
    sec                     ; Set carry flag before subtraction
    sbc #10                 ; Subtract 10
    inx                     ; Increment quotient (tens digit)
    jmp @div_loop            ; Continue dividing
@div_done:
    pha                     ; Save remainder (ones digit)
    
    ; Send tens digit
    txa                     ; Get tens digit
    clc
    adc #$30                ; Convert to ASCII
    jsr SEND_BYTE           ; Send tens digit
    
    ; Send ones digit
    pla                     ; Get ones digit
    clc
    adc #$30                ; Convert to ASCII
    jsr SEND_BYTE           ; Send ones digit
    pla                     ; Restore original A value (cleanup stack)
    rts                     ; Return to caller
@single_digit:
    ; Handle single digit (0-9)
    clc
    adc #$30                ; Convert to ASCII (add 0x30)
    jsr SEND_BYTE           ; Send the byte
    rts                     ; Return to caller
