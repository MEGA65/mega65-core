
	* = $0

	!text "C64 CARTRIDGE   "
	!byte 0,0,0,$40
	!byte $01,$00,$00,$00
	!byte $01,$00; EXROM, but not GAME
	!byte 0,0,0,0,0,0
	!text "MEGA65 MEGACartridge"

	!if * > $40 { !error "checkpc failed" }
	!fill ($40) - *, $20

	!text "CHIP",0,0,$20,$10,0,0,0,0,$80,0,$20,0

	!if * > $50 { !error "checkpc failed" }
	!fill ($50) - *, $00

	!pseudopc $8000 {

	!word c64_cart_reset_entry
	!word c64_cart_nmi_entry
	!text $c3,$c2,$cd,"80"

c64_cart_reset_entry:
	sei
	jsr $FF84 ; initialise I/O
	jsr $ff87 ; Get ready for BASIC
	jsr $ff8a ; setup IRQ etc vectors
	jsr $FF81 ; initialise screen
	jsr $FFCC ; clear IO channel
	cli
	ldy #0
msgloop:
	lda not_mega65,y
	beq msgdone
	sty $fd
	jsr $ffd2
	ldy $fd
	iny
	bne msgloop
msgdone:
	jmp msgdone

c64_cart_nmi_entry:
	inc $d021
	jmp $ea81

not_mega65:
	!byte 5,13
	!text "  THIS CARTRIDGE REQUIRES A MEGA65",13
	!byte 13
	!text "  PLEASE VISIT MEGA65.ORG",13
	!byte 0

	!if * > $A000 { !error "checkpc failed" }
	!fill ($A000) - *, $FF
}

	!to "bin/megacart.crt", plain
