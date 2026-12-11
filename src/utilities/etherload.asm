; Simple ethernet programme loader for MEGA65.
; Reads and checks packets, and then runs code contained in the packets.
; This keeps the programme VERY small.
; Uses IPv6 and Neighbor Discovery (ND) advertisement.

      * = $8000
      ; (scope removed)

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

	; Set ethernet controller mode
	lda #$75  ; RXPH 1, MCST on, BCST on, TXPH 1, NOCRC off, NOPROM on
	sta $d6e5

	; Clear all waiting frames
	; (this is because the trigger frame gets processed _immediately_ on its reception,
	;  even before the frame has finished being received).
purgequeue:
	jsr getnextframe
	lda $d6e1
	and #$20
	bne purgequeue

	; Map ethernet registers at $6000 - $7FFF

	; Ethernet controller really lives $FFDE000 - $FFDEFFF, so select $FF megabyte section for MAP LO
	lda #$ff
	ldx #$0f
	; Also for keeping ourselves mapped in the upper half of RAM
	tay
	ldz #$0f
	map
	eom

	; now enable mapping of $DE000-$DFFFF at $6000
	; MAPs are offset based, so we need to subtract $6000 from the target address
	; $DE000 - $6000 = $D8000
	lda #$80
	ldx #$8d
	; Keep ourselves mapped in upper half of RAM
	ldy #$fe
	ldz #$17
	map
	eom

	; Ethernet memory mapped buffer access should now be visible from $6000 - $6FFF
	; read buffer will be at $6800 - $6FFF
	; length of frame is in $6800 / $6801 in little-endian byte order
	; so LDA $6800 ; LDX $6801 ; jsr $BDCD should print packet length to screen

	; make sure ethernet transceiver is on and not generating IRQs
	; (we will poll it).
	; also make sure that we acknowledge the last received packet so that the
	; ethernet controller knows it can receive.

	lda $d6e9
	eor #$02
	sta linklocaladdress+8
	lda $d6ea
	sta linklocaladdress+9
	lda $d6eb
	sta linklocaladdress+10
	lda $d6ec
	sta linklocaladdress+13
	lda $d6ed
	sta linklocaladdress+14
	lda $d6ee
	sta linklocaladdress+15



loop:

	; eth buffer as basepage to save bytes accessing it
	; IMPORTANT: This means all memory access to base page addresses will actually
	; target the Ethernet buffer. Reading from it provides rx data (packet data starts
	; at offset 2 since the first two bytes are the length of the frame). Writing to
	; it writes to the TX buffer (which does not have any offset, since it is not
	; preceded by a length field).
	lda #$68
	tab

nextpacket:

waitingforpacket:

	lda $d6e1
	and #$20
	beq waitingforpacket

	jsr getnextframe

; show length of ethernet frame

	; Got a packet.
	; check whether it is an IPv6 packet from a link-local address
	; if it is ND, we continue, otherwiese we test for UDP at label notnd

	lda $0e			; type IPv6 = 0x86DD
	cmp #$86
	bne nextpacket
	lda $0f
	cmp #$dd
	bne nextpacket
	lda $10			; protocol version = 6
	and #$f0
	cmp #$60
	bne nextpacket
	lda $18			; dst address = link local address (fe80::/10)
	cmp #$fe
	bne nextpacket
	lda $19
	and #$c0        ; first two bits must be '10'
	cmp #$80
	bne nextpacket
	lda $16			; next header = $3a (ICMPv6)
	cmp #$3a
	beq +
	jmp notnd
+
	lda $15			; payload length >= 32
	cmp #$20
	bpl +
	jmp notnd
+
	lda $38			; ICMPv6 type = 135 (ND solicitation)
	cmp #$87
	beq +
	jmp notnd
+

	; compare last three bytes of dst address with our own link local address
	ldx #$02
ndloop0:
	lda $35,x
	cmp linklocaladdress+13,x
	bne nextpacket
	dex
	bpl ndloop0

	; yes, we have an ND solicitation packet
	; check if our own address is requested
	;
	ldx #$0f
ndloop2:
	lda $40,x
	cmp linklocaladdress,x
	beq +
	jmp notnd
+
	dex
	bpl ndloop2

	; ok, so we have a matching ND solicitation request.
	; now we need to build the ND advertisement reply and send it.

	; set output packet size
	; 6+6+2 bytes ethernet header + 64 bytes of ND advertisement reply = 78 bytes
	lda #<86
	sta $d6e2
	lda #>86
	sta $d6e3

	; copy ND solicitation packet to TX buffer
	; (note that TX buffer lacks 2 byte RX buffer header)
	ldx #86
ndloop3:
	lda $02,x
	sta $00,x
	dex
	bpl ndloop3
	; Copy ethernet source to ethernet destination in TX buffer
	; Set our mac address in ethernet source address field and target link-layer address option in TX buffer
	ldx #$05
ndloop4:
	lda $08,x    ; requestors mac from RX ethernet header
	sta $00,x    ; requestors mac into TX ethernet header
	lda $d6e9,x
	sta $06,x    ; our mac in ethernet header
	sta $50,x    ; our mac in target link-layer address option
	dex
	bpl ndloop4

	ldx #$0f
	; copy requested IP address into reply IPv6 src address field
ndloop5:
	lda $40,x	; copy RX requested IPv6 address
	sta $16,x	; to   TX IPv6 src address
	lda $18,x	; copy RX IPv6 src address
	sta $26,x	; to   TX IPv6 dst address
	dex
	bpl ndloop5

	; set payload length (big endian)
	lda #>32
	sta $12
	lda #<32
	sta $13

	; set packet as Neighbor Advertisement type
	lda #$88     ; $88 (136) = advertisement, $87 (135) = solicitation
	sta $36

	; set Solicited and override flag
	lda #$60
	sta $3a

	; set option type (2 = target link layer address)
	lda #$02
	sta $4e



	; calculate checksum of Neighbor Advertisement packet
	; (checksum is calculated over the IPv6 pseudo header, the ICMPv6 header,
	;  and the ICMPv6 payload, which is the ND advertisement)

	; init checksum with constant static values
	;  $0020 (payload length 32)
	; +$003a (next header 58 = ICMPv6)
	; +$8800 (ICMPv6 type 136 = ND advertisement)
	; +$6000 (flags 4 = solicited, 2 = override)
	; +$0201 (target address option type 2, length 1)
	; =$ea5b
	lda #<$ea5b
	sta checksum
	lda #>$ea5b
	sta checksum+1

	clc
	; add target address (twice, as it is in payload and in IPv6 header)
	ldy #$01
ndloop6:
	ldx #$0f
ndloop7:
	lda checksum
	adc $40,x
	sta checksum
	dex
	lda checksum+1
	adc $40,x
	sta checksum+1
	dex
	bpl ndloop7
	dey
	bpl ndloop6

	; add source address
	ldx #$0f
ndloop8:
	lda checksum
	adc $18,x
	sta checksum
	dex
	lda checksum+1
	adc $18,x
	sta checksum+1
	dex
	bpl ndloop8

	; add mac address
	ldx #$05
ndloop9:
	lda checksum
	adc $d6e9,x
	sta checksum
	dex
	lda checksum+1
	adc $d6e9,x
	sta checksum+1
	dex
	bpl ndloop9

	lda checksum
	adc #$00
	sta checksum
	lda checksum+1
	adc #$00
	sta checksum+1
	lda checksum
	adc #$00
	sta checksum

	lda checksum
	cmp #$ff
	bne notndpacketdone
	lda checksum+1
	cmp #$ff
	beq ndpacketdone
notndpacketdone:
	eor #$ff
	sta checksum
	lda checksum+1
	eor #$ff
	sta checksum+1

ndpacketdone:
	lda checksum
	sta $39
	lda checksum+1
	sta $38

	; packet should now all be ready - hit TX button
	lda #$01
	sta $d6e4

	; Fall through to rest of packet parser (even though it won't pass
	; these tests -- it just saves a few bytes of code).

notnd:

	; is it UDP?
	;
	lda $16
	cmp #$11
	beq +
	jmp nextpacket
+

	; UDP port #4510
	;
	lda $3a
	cmp #>4510
	beq +
	jmp nextpacket
+
	lda $3b
	cmp #<4510
	beq +
	jmp nextpacket
+

	; packet body begins at $6840.
	; if it begins with $A9 = LDA immediate, then jsr to the packet body.
	; packet body can do whatever is required to load data, keeping this
	; programme very simple.
	;
	lda $40
	cmp #$a9
	beq +
	jmp loop
+

	; packet does begin with A9, so JSR there
	; The code in the packet will end with an RTS, bringing us back here,
	; allowing our loop to continue.
	lda #$01
	sta $d020
	lda #$00
	tab
	jsr $6840
	lda #$00
	sta $d020

	jmp loop

getnextframe:
	; we have detected that we have recieved a packet
	; so, clear eth RX signal, and leave ethernet tranceiver on
	; and make last used RX buffer visible
	lda #$01
	sta $d6e1
	lda #$03
	sta $d6e1
	rts

linklocaladdress:
	!byte $fe,$80,$00,$00,$00,$00,$00,$00,$00,$00,$00,$ff,$fe,$00,$00,$00
checksum:
	!word $0000

!source "src/utilities/version.asm"

	!if * > $9000 { !error "checkpc failed" }
	; (scend removed)
