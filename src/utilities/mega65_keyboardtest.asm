	; Simple test program for GMK to test keyboards on manufacture

	* = $0801
	; (scope removed)

	!word @next, 10; Next line and current line number
	!text $9e, "2062",0; SYS 2062
@next:	 !word 0

iter1:	 !byte 0

	!if * > 2062 { !error "checkpc failed" }
	!fill (2062) - *
programentrypoint:

	sei

	; MEGA65 io
	lda #$47
	sta $d02f
	lda #$53
	sta $D02f

	; Fast CPU
	lda #65
	sta 0

	lda #$00
	sta $d020
	sta $d021

	; clrscrn and set colourram to white
	sta $d707
	!byte $0a, $00
	!byte $07
	!word 40*25
	!word $0020
	!byte $00
	!word $0400
	!byte $00
	!word $0000
	!byte $0a, $81, $ff, $00
	!byte $03
	!word 40*25
	!word $0001
	!byte $00
	!word $0000
	!byte $08
	!word $0000

	; copy note to screen, just below OSK
	ldx #79
txtloop:
	lda notetext,x
	sta $0748,x
	dex
	bpl txtloop

	; activate OSK
	lda #$ff
	sta $d615
	sta $d616

	; do nothing...
loop:
	jmp loop

notetext:
	; "NOTE: RESTORE WILL NOT WORK CORRECTLY,  RIGHT AND UP WILL ALSO LIGHT UP RSHIFT. "
	!byte $0E, $0F, $14, $05, $3A, $20, $12, $05, $13, $14, $0F, $12, $05, $20, $17, $09, $0C, $0C, $20, $0E
	!byte $0F, $14, $20, $17, $0F, $12, $0B, $20, $03, $0F, $12, $12, $05, $03, $14, $0C, $19, $2C, $20, $20
	!byte $12, $09, $07, $08, $14, $20, $01, $0E, $04, $20, $15, $10, $20, $17, $09, $0C, $0C, $20, $01, $0C
	!byte $13, $0F, $20, $0C, $09, $07, $08, $14, $20, $15, $10, $20, $12, $13, $08, $09, $06, $14, $2E, $20

	!text "PROP.M65U.NAME=KEYBOARD TEST"
	!byte 0


	; (scend removed)