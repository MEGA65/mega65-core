
	 ; List of disk names begins at $1000 - $9FFF
	 ; 16 bytes each, so 36KB can hold 2,304 disks
	 disknamearray = $1000
	 ; Where to get Hypervisor to copy dirent structures
	 dirent = $0f00
	 ; temporary filename structure (must also be <32KB)
	 scratch_filename = $0e00
	 ; 16-bit pointers to current disk and number of
	 ; disks.
	 displaydiskpointer = $40
	 diskpointer = $fe
	 sortpointer = $f7
	 ; pointer for where we are drawing on screen
	 screenpointer = $f9

	 * = $0801

	 ; (scope removed)
	 !word @next, 10; Next line and current line number
	 !text $97, "2,0:", $9e, " 2014", $AA, "65",0; POKE 2,0 : SYS 2014+65
@next:	 !word 0

	 !if * > 2079 { !error "checkpc failed" }
	 !fill (2079) - *

	 ; Test goes here
	 ; Basically add pseudo random entries, call sort, and see if they end up
	 ; sorted at the end.  This is nice and easy to arrange, as we can just have
	 ; the list of entries at $1000 ready, and increase diskpointer to incorporate
	 ; more of the list each iteration.

addnextentry:
	 ; 1. Add next entry
	 ; diskpointer++
	 lda diskpointer
	 clc
	 adc #$10
	 sta diskpointer
	 lda diskpointer+1
	 adc #$00
	 sta diskpointer+1

	 ; See if we have gone past the end of the test data, if so, stop.
	 lda diskpointer+1
	 cmp #>endoftestdata
	 bcc definitelyok
	 lda diskpointer
	 cmp #<endoftestdata
	 bcc definitelyok

	 ; end of test

	 ; XXX - Finally compare sorted list with what we think it should look like.


	 rts

definitelyok:
	; 2. Apply sort.
	jsr sortnames

	; 3. Check that it worked


	jmp addnextentry

	 ; Include sort routine that we are testing
	 DEBUG_SORT = 0
	 USE_DMAGIC = 0
	 !source "src/utilities/diskmenu_sort.asm"

	 !if * > $1000 { !error "checkpc failed" }
	 !fill ($1000) - *
	 ; Test data goes here
	 ; We need to have entries that should go to the start, end, and in the middle of the list
	 ; and have enough entries to cover more than one page of RAM, to exercise the 16-bit calculations
	 !text "abcdefghijklmnop"
	 !text "0000000000000002"
	 !text "0000000000000001"
	 !text "zzzzzzzzzzzzzzzz"
	 !text "potato sauce    "
	 !text "A               "
	 !text "J               "
	 !text "D               "
	 !text "O               "
	 !text "G               "
	 !text "F               "
	 !text "O               "
	 !text "O               "
	 !text "D               "
	 !text "I               "
	 !text "S               "
	 !text "YUMMY           "
	 !text "We              "
	 !text "need            "
	 !text "to              "
	 !text "have            "
	 !text "more            "
	 !text "test            "
	 !text "entries         "


endoftestdata:

	 ; (scend removed)