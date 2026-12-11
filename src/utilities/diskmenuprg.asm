;-------------------------------------------------------------------------------
;BASIC interface
;-------------------------------------------------------------------------------
	* = $07FF;start 2 before load address so
						;we can inject it into the binary

	!byte $01, $08;load address

	!word @basNext, $000A;BASIC next addr and this line #
	!byte $9E;SYS command
	!text "2061", 0;2061 and line end
@basNext:
	!word $0000;BASIC prog terminator
	!if * != $080D {
		!error "BASIC Loader incorrect!"
	}
;-------------------------------------------------------------------------------

	!source 	"src/utilities/diskmenu.asm"

	!if * >= scratch_fileName {
		!error "Code overflows dynamic storage area!"
	}