	* = $2000

	; (scope removed)

;	.word _next, 10			; Next line and current line number

;	.byte $97			; POKE 2,0
;	.byte "2,0:"

	!byte $00,$0b; line number "10"
	!byte $20,$0a,$00; unsure
	!byte $8f; REM
	!text " C65"; rem comment

	!byte $00,$19,$20,$14,$00

	!text $9e, " 8192", $aa, "32"; SYS 8192+32

	!byte 0,0,0; end of BASIC

@next:	!word 0

	!if * > $2020 { !error "checkpc failed" }
	!fill ($2020) - *

			; unsure
	lda #$47
	sta $d02f
	lda #$53
	sta $d02f

			; memory mapping i think
	lda #$ff
	ldx #$0f
	ldy #$00
	ldz #$00
	map
	eom

			; memory mapping i think
	lda #$80
	ldx #$8d
	ldy #$00
	ldz #$00
	map
	eom

	inc $d020

	brk		; to return back to basic (not RTS)

	; (scend removed)

