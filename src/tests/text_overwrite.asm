	 * = $0801

	 ; (scope removed)
	 !word @next, 10; Next line and current line number
	 !text $97, "2,0:", $9e, " 2019", $AA, "60",0; POKE 2,0 : SYS 2019+60
@next:	 !word 0

iter1:	 !byte 0

	 !if * > 2079 { !error "checkpc failed" }
	 !fill (2079) - *
	 ; MEGA65 IO
	 lda #$47
	 sta $d02f
	 lda #$53
	 sta $d02f

	 ; FAST cpu
	 LDA #65
	 sta 0

	 sei

	 ; enable 16-bit text mode (but normal chars)
	 lda #$01
	 sta $d054

	 ; Use 160 bytes per text line = 2x40 for normal +
	 ; 2x40 for extras for overwriting
	 lda #<160
	 sta $d058
	 lda #>160
	 sta $d059

	 ; Draw 80 characters per line (even if most end up invisible)
	 lda #80
	 sta $d05e

	 ;Set screen RAM to $00008000
	 lda #<$8000
	 sta $d060
	 lda #>$8000
	 sta $d061
	 lda #<$0000
	 sta $D062
	 lda #>$0000
	 sta $d063

	 ; Colour RAM offset $0800
	 lda #<$0800
	 sta $d064
	 lda #>$0800
	 sta $d065

	 jsr copy_screen_ram
	 jsr copy_colour_ram

	;Now setup some simple overlap on the 2nd line

	; Get pointer to colour RAM
	lda #<$0800
	sta $02
	lda #>$0800
	sta $03
	lda #<$0ff8
	sta $04
	lda #>$0ff8
	sta $05

	; GOTO token, moving render point to X=45+1
	lda #<45
	sta $80F0
	lda #>45
	sta $80F1
	lda #$90 ; GOTO ($10) + transparent background ($80)
	ldz #$f0
	sta [$02],z
	lda #$00
	inz
	sta [$02],z
	ldz #$00

	;XXX for now there is a bug where the lower 2 bits of this char must be 0, or
	;else it gets used as the high byte of the position
	ldx #0
	ldy #0
.anon_0
	lda message,x
	and #$3f
	beq loop
	sta $80F2,y
	lda #$00
	sta $80F3,y

	; Update pointer into colour RAM
	lda #<$08f2
	sta $02

	; Get current offset into Z ready for 32-bit addressing mode
	tya
	taz

	lda #$00
	sta [$02],z
	lda colours,x
	inz
	sta [$02],z
	ldz #$00
	iny
	iny
	inx
	bne .anon_0


loop:
	lda $d012
	cmp #$fc
	bne loop

	inc $80f0
	bne .anon_1
	inc $80f1
	lda $80f1
	and #$01
	sta $80f1

.anon_1	lda $d012
	cmp #$fc
	beq .anon_1

	jmp loop

copy_colour_ram:
	; Expand colour RAM out and copy to destination.
	; We make our life easier by moving start of colour RAM when done
	lda #<$d800
	sta $fb
	lda #>$d800
	sta $fc
	lda #<$0801   ; colour bits goes in 2nd colour byte
	sta $02
	lda #>$0801
	sta $03
	lda #<$0ff8
	sta $04
	lda #>$0ff8
	sta $05

	; Start by filling with $00's, so that there are no attributes etc
	lda #$00
	sta $d702
	sta $d704
	lda #>dmalist_colour_clear
	sta $d701
	lda #<dmalist_colour_clear
	sta $d705

	; Now copy the existing colour RAM bytes

copyloop2:
	lda $fc
	cmp #$dc
	beq donecopy2

	ldz #$00
	ldx #40
linecopy2:

	ldy #$00
	lda ($fb),y
	sta [$02],z
	iny

	inc $fb
	bne .anon_2
	inc $fc
.anon_2
	inc $02
	bne .anon_3
	inc $03
.anon_3
	inc $02
	bne .anon_4
	inc $03
.anon_4
	dex
	bne linecopy2

	lda $02
	clc
	adc #80
	sta $02
	lda $03
	adc #0
	sta $03



	jmp copyloop2

donecopy2:
	rts


	rts

dmalist_colour_clear:
	; Fill colour RAM with $00s

		; MEGA65 Enhanced DMA options
		!byte $0A; Request format is F018A (instead of F018B)
		!byte $80,$FF; Source is $FFxxxxx
		!byte $81,$FF; Destination is $FFxxxxx
		!byte $00; No more options
		; F018A DMA list
		; (MB offsets get set in routine)
		!byte $03; fill + last request in chain
		!word 4000; size of copy is 25*80*2
		!word $0000; fill with $00
		!byte $08; of bank $8
		!word $0800; destination address is $305A
		!byte $08; of bank $8
		!word $0000; modulo (unused)


copy_screen_ram:
	 ; Copy existing screen to $8000

	 lda #<$0400
	 sta $fb
	 lda #>$0400
	 sta $fc
	 lda #<$8000
	 sta $fd
	 lda #>$8000
	 sta $fe

copyloop:
	lda $fc
	cmp #$08
	beq donecopy

	ldx #40
linecopy:

	ldy #$00
	lda ($fb),y
	sta ($fd),y
	iny
	lda #$00
	sta ($fd),y

	inc $fb
	bne .anon_5
	inc $fc
.anon_5
	inc $fd
	bne .anon_6
	inc $fe
.anon_6
	inc $fd
	bne .anon_7
	inc $fe
.anon_7
	dex
	bne linecopy

	ldy #79
	lda #$00
.anon_8	sta ($fd),y
	dey
	bpl .anon_8
	lda $fd
	clc
	adc #80
	sta $fd
	lda $fe
	adc #0
	sta $fe



	jmp copyloop

donecopy:
	rts




message: !text "THIS IS ACTUALLY TEXT                  ",0
colours: !byte 1,2,3,4,5,7,8,9,10,11,12,13,14,15,1,2,3,4,5,7,8,9,10

	; (scend removed)