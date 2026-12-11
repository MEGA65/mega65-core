
	 * = $0801

	 ; (scope removed)
	 !word @next, 10; Next line and current line number
	 !text $97, "2,0:", $9e, " 2014", $AA, "65",0; POKE 2,0 : SYS 2014+65
@next:	 !word 0

	 !if * > 2079 { !error "checkpc failed" }
	 !fill (2079) - *
	 ; enable FDC controller registers to be visible
	 lda #$47
	 sta $d02f
	 lda #$53
	 sta $d02f

	 ; set FDC track, sector and side register
	 lda #39
	 sta $d084 ; set track number
	 lda #$01
	 sta $d085 ; set sector number
	 lda #$00
	 sta $d086  ; read from first side of the disk

	 ; command FDC to read sector
	 lda #$40
	 sta $d081

	 clv
	 clv
	 clv
	 clv
	 clv
	 clv


wait_for_read_ready:
	 ; complain if it failed to read a sector
	 lda $d082
	 sta $0404
	 and #$10
	 bne failed_could_not_read_sector

	 ; wait until read is ready
	 lda $d083
	 bpl wait_for_read_ready

	 ; read FDC status
	 lda $d082
	 ; mask out EQUAL flag bit
	 and #$20
	 ; write it onto the screen
	 sta $0400

	 ; read 256 bytes
	 ldy #$00
waitforabyte:
	 lda $d082
	 and #$20
	 bne waitforabyte
	 lda $d087
	 sta $0428,y
	 iny
	 bne waitforabyte
	 inc $0401

waitforabyte2:
	 lda $d082
	 and #$20
	 bne waitforabyte2
	 lda $d087
	 sta $0528,y
	 iny
	 bne waitforabyte2
	 inc $0402

moo:	 inc $0427
	 jmp moo

	 ; Now command it to write after filling buffer with known values
	 lda #$01
	 sta $d081 ; reset buffer pointer to be sure

	 ; $00-$FF then $0F-$00,$1F-$10 etc to $F0
	 ldy #$00
 f001:	 tya
 	 sta $d087
	 iny
	 bne f001
f002:	 tya
	 eor #$0f
	 sta $d087
	 iny
	 bne f002

	 ; write to track 0 sector 0
	 lda #$0
	 sta $d084
	 sta $d085
	 sta $d086

	 ; now command write
	 lda #$80
	 sta $d081

	 ; then loop showing FDC status
f003:	 lda $d082
	 sta $0628,y
	 iny
	 bra f003


	 ; exit when done
	 rts

	 ; make screen colour go funny if an error happened
failed_could_not_read_sector:
	inc $d020
	jmp failed_could_not_read_sector

	 ; (scend removed)
