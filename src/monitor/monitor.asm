; This code currently assumes 65C02 instruction support.  I originally tried to keep
; it to just 6502 but the CMOS extensions are pretty useful and supporting the bigger
; instruction set doesn't require THAT many more recources.  The 6502 core could also
; be trimmed down a bit if we wanted to "unfix" the decimal flags issue.
;
; The main dependency on the 65C02 is really the desire to have the (zp) addressing
; mode.  It's used in the flags display code.  It could be eliminated by just stashing
; Y somewhere before the load, but since code size may eventually matter, and supporting
; the 65C02 instruction set doesn't require more block RAM resources, it seems like the
; resources tradeoff is the right one here.
;
; Ok, I lied. Now I make good use of the jmp (abs,x) instruction and a few other things
; too.
;
; Missing Features
;
; Matrix mode input/output
; Improved line editing?
;
;

; monitor memory map
;
; $0000-$00ff - zero page
; $0100-$01ff - stack
;
; $7000-$7fff - CPU State History (16 entries, 8 bytes each)
; $8000-$8017 - history memory read window (read only)
;
; $9000-$97ff - monitor hardware control registers
;
; $f000-$ffff - 4K Monitor ROM/RAM, also mirrored at $0000-$0fff

; monitor I/O memory map
      cpu_state_base = $7000
      cpu_state_addr = $7000; flat 32-bit access address
      cpu_rdata = $7004; data read from memory
      cpu_ustate = $7005; microcode state

      monitor_mem = $8000
      monitor_p = $8000
      monitor_a = $8001
      monitor_x = $8002
      monitor_y = $8003
      monitor_z = $8004
      monitor_PCLo = $8005
      monitor_PCHi = $8006
      monitor_StateLo = $8007
      monitor_StateHi = $8008
      monitor_WaitStates = $8009
      monitor_b = $800a
      monitor_SPLo = $800b
      monitor_SPHi = $800c
      monitor_MapLo1 = $800d
      monitor_MapLo2 = $800e
      monitor_Misc = $800f
      monitor_MapHi1 = $8010
      monitor_MapHi2 = $8011
      monitor_Opcode = $8012
      monitor_Arg1 = $8013
      monitor_Arg2 = $8014
      monitor_Instruction = $8015
      monitor_roms = $8016
      monitor_Unused1 = $8017

      hist_read_lo = $9000
      hist_read_hi = $9001
      hist_write_lo = $9002
      hist_write_hi = $9003
      mon_trace = $9004
      mon_trace_step = $9005
      flag_mask_lo = $9006
      flag_mask_hi = $9007
      uart_rx = $9008
      uart_tx = $9008
      keyboard_rx = $9009
      uart_status = $900A
      mon_reset = $900B

      bitrate_lo = $900C
      bitrate_hi = $900D

      break_addr = $900E; 16-bit address takes 2 bytes

      mem_addr = $9010; 28-bit address takes 4 bytes
      mem_read = $9014
      mem_write = $9015
      mem_status = $9016
      mem_inc = $9017

      watch_addr = $9018; 28-bit address takes 4 bytes
      state_cnt = $901C
      protected_hw = $901D
      monitor_char = $901E
      monitor_char_status = $901F

      ; Trace control bits
      ; Bit 0 - Trace mode: CPU single-steps, waiting for permission to execute the next instruction
      trace_en = $1
      trace_dis = $ff^$1
      ; Bit 1 - If enabled, then enable breaking on PC matching a provided value
      trace_flag_en = $2
      trace_flag_match = $2
      ; Bit 2 - If set, record recent CPU history
      trace_hist_en = $4
      trace_hist_dis = $ff^$4
      ; Bit 3 - Continuous CPU history tracing
      trace_hist_cont_en = $8
      trace_hist_cont_dis = $ff^$8
      ; Bit 4 - Disable IRQs if set
      trace_irq_dis = $10
      trace_irq_en = $ff^$10
      ; Bit 5 - Disable hypervisor traps (or halt on hypervisor traps?)
      trace_hyper_trap = $20
      ; Bit 6 - Enable watching a memory location for modification
      trace_watch_en = $40
      trace_watch_match = $40
      ; Bit 7 - Enable to halt CPU when PC matches provided value
      trace_break_en = $80
      trace_break_match = $80

      !macro printstr txt {
      lda #<txt
      ldx #>txt
      jsr printstr
      }

      ; Zero page variables
      ; (data removed)
      * = $0000

      ; Zero page location aliases

      string_ptr = *
    * = * + 2; address pointer for string output
      num_bytes = *
    * = * + 1
      y_save = *
    * = * + 1; y save area
      trace_continuous = *
    * = * + 1; monitor state flag
      fill_value = *
    * = * + 1; memory fill value
      in_matrix_mode = *
    * = * + 1
      in_secure_mode = *
    * = * + 1
      hex_value = *
    * = * + 4; 4 bytes for parsed hex value
      target_addr = *
    * = * + 4; 4 bytes for target hex address
      flag_ptr = *
    * = * + 2; pointer to flag byte
      flag_char_ptr = *
    * = * + 2; pointer to flag characters
      cmdchar = *
    * = * + 1; current command character
      cmdidx = *
    * = * + 1; current position in command (X save)
      mem_line_cnt = *
    * = * + 1; number of lines to dump
      cmdlen = *
    * = * + 1; # characters in command line
      top_addr = *
    * = * + 4; 4 bytes for top address
      use_cpu_perspective = *
    * = * + 1; 1 byte flag to indicate if addresses are normal or CPU perspective ($777xxxx)

      cmdbuf = *
    * = * + 64; 64 byte command string buffer

      opcode_mem = *
    * = * + 3; Local storage of all opcode bytes
      opcode_bytes = *
    * = * + 1; How many bytes for this instruction
      opcode_nameidx = *
    * = * + 1; Index into packed opcode name table(s)
      opcode_name = *
    * = * + 2; 16-bit packed opcode name
      opcode_data = *
    * = * + 1; 8-bit instruction metadata
      opcode_pre = *
    * = * + 1; opcode prefix mode
      opcode_post = *
    * = * + 1; opcode postfix mode
      opcode_chars = *
    * = * + 4; opcode characters + 0 byte
      rel_base = *
    * = * + 2; base addr for relative branches
      rel_offset = *
    * = * + 2; offset for relative branches
      eff_addr = *
    * = * + 2; final effective address

      !if * > $100 { !error "checkpc failed" }; Make sure we don't hit stack

      ; (text removed)
			* = $f000; ROM image starts here.  First 512 bytes will be padded and represent monitor RAM.

      !fill ($f200) - *; $200 is to avoid zero page and stack space up above that doesn't get output

monitor_reset:
      sei                 ; disable interrupts
      cld                 ; disable decimal mode
      ldx         #$ff
      txs                 ; init stack

      ; Init a few important zero page locations
      lda         #>flag0_chars
      sta         flag_char_ptr+1
      lda         #>monitor_mem
      sta         flag_ptr+1
      lda         #0
      sta         trace_continuous
      sta         in_matrix_mode

      ;bra         watch_cmd               ; Tests for 4510/65CE02 opcode disassembly
      ;lda         (4,sp),y                ; ""
      ;bbs0        flag_ptr, first_banner  ;

      ; Fall through....
      ldy         #21
first_banner:
      jsr         print_crlf
      dey
      bne         first_banner

print_banner:
      +printstr banner_msg

next_command:
      +printstr prompt_str
      lda         #$00    ; reset cmdlen
      sta         cmdlen

accepting_input:
      jsr         check_protected_hw

; XXX - When we are in secure mode, we should ignore the UART, only
; read from the keyboard
      lda   	  in_matrix_mode
      bne .anon_0
      bit         uart_status
      bmi         get_uart_char
; Check for keyboard input
.anon_0     lda	  uart_status
      and 	  #$20
      bne	  get_keyboard_char

      bit         monitor_char_status ; Anything from the monitor?
      bmi         get_monitor_char

.anon_1     bit         mon_trace_step         ; See if we got a watch or break match
      bvc .anon_2
      jmp         break_or_watch_match
.anon_2     bpl .anon_3
      jmp         break_or_watch_match

      ; Nothing else to do, see if we're doing continuous tracing
.anon_3     lda         trace_continuous
      beq .anon_4
      jmp         trace_step

.anon_4     bra         accepting_input

check_protected_hw:
      bit         protected_hw
      bmi	  maybe_enter_secure_mode
      lda	  in_secure_mode
      bne	  leave_secure_mode
      bvs         maybe_enter_matrix_mode
      lda         #0
update_protected_hw:
      sta         in_matrix_mode
check_protected_hw_exit:
      rts
leave_secure_mode:
;	`printstr	securemode_exit_msg
	lda	#0
	sta	in_secure_mode
	rts

maybe_enter_secure_mode:
      lda	  in_secure_mode
      bne .anon_5
      ; XXX - We should indicate how much space is transfer
;      `printstr	  securemode_entry_msg
.anon_5     lda	  #$80
      sta	  in_secure_mode
      rts
maybe_enter_matrix_mode:
      lda         in_matrix_mode
      bne         check_protected_hw_exit
      +printstr banner_msg
      lda         #1
      bra         update_protected_hw

get_monitor_char:
      lda         monitor_char      ; get character from monitor
      jsr         output_char       ; send it along to UART (and perhaps back to monitor?)
      bra         accepting_input

get_uart_char:
      lda         uart_rx           ; get character (for now just from UART)
      ldx         #0
      stx         trace_continuous  ; disable tracing
      jmp	  character_received

get_keyboard_char:
      lda	  keyboard_rx

      ; Process new character (in A)
character_received:
      cmp         #$20
      bcc         otherchar         ; less than space
      cmp         #$7f
      bcs         otherchar         ; >= del

      ldx         cmdlen
      cpx         #64
      bcs         beep
      sta         cmdbuf,x
      inx
      stx         cmdlen
      jsr         output_char
      jmp         accepting_input

beep:
      lda         #$07
      jsr         output_char
      jmp         accepting_input

      ; check for "special" non printable character codes
otherchar:
      cmp         #$08            ; backspace
      beq         backspace
      cmp	  #$14		; C64 keyboard backspace
      beq	  backspace
      cmp         #$7f
      beq         backspace
      cmp	  #$11
      beq	  cursordown
      cmp	  #$F3     ; F3 key maps to $F3 via keymapper
      beq	  cursordown
      cmp	  #$F1     ; F1 key maps to $F1 via keymapper
      beq	  cursorup
      cmp	  #$F7
      beq	  wipememory
      cmp	  #$91
      beq	  cursorup
      cmp	  #$93
      beq	  clearscreen
      cmp         #13
      beq         enter_pressed
      cmp         #10
      beq         enter_pressed
      bra         beep

clearscreen:
	; 25 lines down, and then 25 lines back up to get to the top
	ldx	#25
.anon_6	lda	#$0a
	jsr	output_char
	dex
	bpl .anon_6
	ldx 	#25
.anon_7	lda 	#$91
	jsr	output_char
	dex
	bpl .anon_7
	jmp	next_command

wipememory:
	; XXX - Erase all RAM, IO registers, including palettes,
	; and install a minimal black and white palette.
	jsr   	erase_memory
	jmp	accepting_input

cursordown:
	; Subtract $80 from mem_addr, and act as though M was pressed
	; (actually subtract $100, since we want to end $80 behind)

	; XXX - Should actually skip over memory pages that are empty

	; We display exactly 8 rows, since it is 1/2 a screen with no visual
	; keyboard, or a full screen with visual keyboard on.
	lda   #8
	sta   mem_line_cnt
	lda   #$0d
	jsr   output_char

	lda 	   mem_addr+1
	sec
	sbc	#$01
	sta	mem_addr+1
	lda	mem_addr+2
	sbc	#$00
	sta	mem_addr+2
	lda	mem_addr+3
	sbc	#$00
	sta	mem_addr+3
; XXX It would be nice to have it remember if the previous command was M or D,
; and repeat accordingly.
	jmp	   dump_mem

cursorup:
	; display next page of memory

	; We display exactly 8 rows, since it is 1/2 a screen with no visual
	; keyboard, or a full screen with visual keyboard on.
	lda   #8
	sta   mem_line_cnt
	lda   #$0d
	jsr   output_char

	; XXX - Should actually skip over memory pages that are empty

; XXX It would be nice to have it remember if the previous command was M or D,
; and repeat accordingly.
	jmp	  dump_mem

backspace:
      ldx         cmdlen
      bne +
      jmp         beep
+
      dex
      stx         cmdlen
      +printstr backspace_msg
      jmp         accepting_input

; -------------------------------------
; "Empty" command
;
; This handles "empty" commands (like single step trace)
; Currently enables history record and then executes a trace step
;
; Might be nicer if this was contextual based on the last command... sortof a "continue"
; last command or something?
; -------------------------------------
empty_command:
      lda         #0                ; reset history index
      sta         hist_write_lo
      sta         hist_write_hi
      lda         mon_trace
      ora         #trace_hist_en    ; also record history
      sta         mon_trace
      jmp         trace_step

enter_pressed:
      jsr         print_crlf
      ldx         cmdlen
      beq         empty_command
      cpx	  #6
      beq	  accept_or_reject_command
not_accept_or_reject:
      ldx         #$00
      lda         cmdbuf,x
      sta         cmdchar                       ; save this in case we need it back...
      inx
.anon_8     ldy         #16                           ; assume 16 lines for upper case memory dumps...
      cmp         #'a'                           ; unless we're lower case
      bcc .anon_9                             ; A < 'a'  (i.e. upper case ASCII)
      ldy         #1                            ; lower case, so just 1 line
.anon_9     sty         mem_line_cnt

      ; Table lookup is cases insensitive.  If commands need to know they can grab cmdchar, stored above
.anon_10     cmp         #'a'
      bcc         is_upper
      cmp         #'z'+1
      bcs         is_upper
      and         #$ff-$20                      ; Convert a-z to upper case, leave everything else alone
is_upper:
      pha                                       ; save command char...
      jsr         skip_spaces                   ; skip whitespace after command char
      pla                                       ; restore command char
      phx                                       ; push X (popped by command handlers)
      ldx         #(cmd_jmp_table-cmd_jmp_cmds-1);
cmd_loop:
      cmp         cmd_jmp_cmds,x
      beq         do_jump
      dex
      bpl         cmd_loop
      plx                                       ; command not found, pop X again
      jmp         next_command
do_jump:
      txa
      asl
      tax
      jmp         (cmd_jmp_table,x)

reset_cmd:
	;; XXX - Debug spontaneous reset by shoring if the monitor thinks it sent the command.
	lda #$40
	jsr output_char
      lda         #255
      sta         mon_reset                     ; We probably won't make it past here...
      jmp         next_command

; Check if "ACCEPT" or "REJECT" were typed.
accept_or_reject_command:

	ldx	#0
.anon_11	lda	cmdbuf,x
	cmp	accept_string,x
	bne .anon_12
	inx
	cpx	#6
	bne .anon_11
	jmp 	accept_command
.anon_12	ldx	#0
.anon_13	lda	cmdbuf,x
	cmp	reject_string,x
	bne .anon_14
	inx
	cpx	#6
	bne .anon_13
	jmp	reject_command
.anon_14	bra	not_accept_or_reject

accept_string:	!text "ACCEPT"
reject_string:	!text "REJECT"

reject_command:
	; Erase all memory
	jsr	erase_memory
	; Return empty secure container back to hypervisor
	; (The hypervisor should already have been triggered, and the CPU stopped,
	;  so all we should need to do is to resume the CPU)

	; FALL THROUGH
accept_command:

	; Accept is like reject, except that we don't erase memory first.
	; It is up to the hypervisor to spot the difference.

	; Resume CPU by confirming mode change to/from secure mode
	lda   in_secure_mode
	sta   $901c
	; And then cancel matrix mode
	sta   $900a

	jmp	next_command

erase_memory:
	; XXX - Implement me.
	; Erase all RAM.
	; Erase all IO registers (including all banks of palette, and
	; all the other funny bits, like ethernet frame buffer, SD card buffers etc.
	; basically we have to prevent ANY state being leaked out.  This is actually
	; the hardest part of the whole system to get right.

	; 1. Fill the first 1MB of address space
	lda #$00
	ldx #3
.anon_15	sta mem_addr,x
	sta top_addr,x
	dex
	bpl .anon_15
	; Set top to 1MB mark
	ldy #$10
	sty top_addr+2
	jsr fill_loop

	; 2. Fill the IO address space $FF00000-$FFEFFFF
	; ($FFFxxxx has the hypervisor memory, which we need to leave alone)
	;
	lda #$0F
	sta mem_addr+3
	sta top_addr+3
	lda #$f0
	sta mem_addr+2
	ldy #$fe
	sty top_addr+2
	jsr fill_loop

	; 3. XXX - Fill other colour palettes and other funny memories around
	; the place.
	; XXX - We could lock colour palette bank in secure mode to make life
	; simpler for us here.

	rts

bad_bitrate:
      +printstr bad_bitrate_msg
      jmp         next_command

; -------------------------------------
; Set Bit Rate Divisor Command (+)
; -------------------------------------
set_bitrate_cmd:
      plx                               ; pop x
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         bad_bitrate
      cpy         #5                    ; Only accept 2 byte address
      bcs         bad_bitrate
      lda         hex_value+0
      sta         bitrate_lo
      lda         hex_value+1
      sta         bitrate_hi
      jmp         next_command

; -------------------------------------
; Fill Memory Command (f or F)
; -------------------------------------
fill_mem_cmd:
      plx                               ; pop x
      jsr         parse_addr32          ; get 32-bit value, or abort to next command

      jsr         copy_hex_value_to_target_address

      jsr         parse_addr32          ; get 32-bit address, or abort to next command

      phx
      ldx         #3
.anon_16     lda         hex_value,x           ; copy hex value to top_address
      sta         top_addr,x
      dex
      bpl .anon_16
      plx

      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         bad_fill
      cpy         #3                    ; Fill value >= 3 digits?
      bcs         bad_fill

      lda         hex_value             ; get fill value
      tay                               ; stash in Y

      jsr	do_memory_fill
      jmp	next_command

do_memory_fill:

      ; Compare current address to top address using 32-bit unsigned compare (or subtract, in this case)
fill_loop:
      lda         mem_addr+0
      cmp         top_addr+0
      lda         mem_addr+1
      sbc         top_addr+1
      lda         mem_addr+2
      sbc         top_addr+2
      lda         mem_addr+3
      sbc         top_addr+3
      bcs         fill_done             ; mem_addr >= top_addr, do we're done

      sty         mem_write             ; initiate write of fill value
fill_wait:
      bit         mem_status            ; is it done?
      bvs         mem_write_error       ; oops, error
      bpl         fill_wait             ; still not done... try again
      stx         mem_inc               ; increment write address
      bra         fill_loop             ; do next byte

fill_bad_addr:
      jmp         dump_bad_addr

bad_fill:
      +printstr bad_fill_msg
fill_done:
      rts

; -------------------------------------
; Set Memory Command (s or S)   S forces upper address bytes to $0777
; -------------------------------------
set_mem_cmd:
      plx                               ; pop x
      jsr         parse_addr32          ; get 32-bit address, or abort to next command

      lda         cmdchar
      cmp         #'s'
      beq         set_mem_start
      lda         #$77                  ; override top address bytes
      sta         hex_value+2
      lda         #$07
      sta         hex_value+3

set_mem_start:
      jsr         copy_hex_value_to_target_address

set_mem_loop:
      jsr         parse_hex_value
      cpy         #0
      bne +
      jmp         next_command
+
      cpy         #3
      beq         bad_fill

      lda         hex_value             ; get parsed value
      sta         mem_write             ; write to mem...
set_mem_wait:
      bit         mem_status            ; is it done?
      bvs         mem_write_error       ; oops, error
      bpl         set_mem_wait          ; still not done... try again
      stx         mem_inc               ; increment write address
      bra         set_mem_loop          ; do next byte

; This is here mostly for locality reasons to keep branches within range of all of the
; memory store codepaths.
mem_write_error:
      +printstr write_timeout_msg
      jmp         next_command

; -------------------------------------
; Load Memory Command (l or L)
;
; First argument - base address
; Second argument - 16 bits of top end address
; -------------------------------------
load_mem_cmd:
      plx                               ; pop x
      jsr         parse_addr32          ; get 32-bit address, or abort to next command

      jsr         copy_hex_value_to_target_address

      jsr         parse_addr16          ; get 16-bit address, or abort to next command

      lda         hex_value+0
      sta         top_addr+0
      lda         hex_value+1
      sta         top_addr+1

      ; Do address check first
load_byte_loop:
      lda         mem_addr+0
      cmp         top_addr+0
      bne         load_byte
      lda         mem_addr+1
      cmp         top_addr+1
      bne         load_byte
      jmp         next_command          ; all done

load_byte:
      bit         uart_status
      bpl         load_byte             ; not yet, wait for byte

      lda         uart_rx               ; load byte
      sta         mem_write             ; initiate memory write
load_byte_wait:
      bit         mem_status
      bvs         mem_write_error       ; oops, error
      bpl         load_byte_wait        ; still not done... try again
      stx         mem_inc               ; increment write address
      bra         load_byte_loop        ; do next byte

; -------------------------------------
; Set PC Command (g or G)
; -------------------------------------
set_pc_cmd:
      plx                               ; pop x
      jsr         parse_addr16
      jsr         copy_hex_value_to_target_address
      lda         #$80                  ; Setting high bit in mem_read causes it to perform a PC update
      sta         mem_read
set_pc_wait:
      bit         mem_status
      bvs         set_pc_error
      bmi         set_pc_done
      bra         set_pc_wait
set_pc_error:
      +printstr set_pc_err_msg
set_pc_done:
      jmp         next_command

dump_bad_addr:
      jsr         bad_addr
      jmp         next_command

; -------------------------------------
; Dump CPU Memory Command (@)
; -------------------------------------
; (scope removed)
dump_cpu_memory_cmd:
	lda #$01
	sta use_cpu_perspective
      plx                               ; pop x
      ; we really should make sure it is only a 16-bit address,
      ; but it isn't that important
      jsr         parse_addr32_or_continue
      jmp         dump_mem

; -------------------------------------
; Dump Memory Command (m or M)
; -------------------------------------
dump_memory_cmd:
      lda	#$00
      sta	use_cpu_perspective
      plx                               ; pop x
      jsr         parse_addr32_or_continue          ; get 32-bit address, or abort to next command

dump_mem:
      ; x will count bytes we've read (16 per line).  y will count lines printed
      ldy         mem_line_cnt
dump_mem_bytes:

      lda         #$3a                      ; display leading : before address
      jsr         output_char

	; display current memory address
      ldx         #3
.anon_17     lda         mem_addr,x
      jsr         print_hex_byte
      dex
      bpl .anon_17

      lda         #$3a                      ; display : between address and data
      jsr         output_char

      ldx         #16
dump_mem_loop:
      ; initiate read via any write (without high bit set) to mem_read
      stx         mem_read
      ; wait for N or V flag to get set.  check for error first.
@wait_byte:
      bit         mem_status
      bvs         dump_mem_read_error
      bpl         @wait_byte
      lda         mem_read
      jsr         print_hex_byte
      stx         mem_inc             ; Dummy write to increment read address
      dex
      bne         dump_mem_loop
      jsr         print_crlf
      dey
      bne         dump_mem_bytes      ; do next line
      jmp         next_command

; (scend removed)

dump_mem_read_error:
      +printstr read_timeout_msg
      jmp         next_command

bad_addr:
      +printstr bad_addr_msg
      rts

is_space:
      inx                           ; skip space...
skip_spaces:
      cpx         cmdlen            ; are we at end of command?
      bcs         end_spaces        ; no more characters to parse...
      lda         cmdbuf,x
      cmp         #$20              ; is it a space?
      beq         is_space          ; yep, try again
                                    ; otherwise fall through and don't consume it
end_spaces:
      rts

; ----------------------------------------
; Parse (up to) 32-bit address value
; If this fails it will print an error message, pop
; the return address of the stack and go directly to the
; next command.
; ----------------------------------------
parse_addr32_or_continue:
	jsr parse_hex_value
	cpy #0
	beq pa_continue
	cpy #9
	bcs bad_address_error_pop
	jsr copy_hex_value_to_target_address
pa_continue:
	; keep last value in mem_addr to continue from where last
	; command finished

      ; Patch memory address to CPU perspective, if required
      lda 	  use_cpu_perspective
      beq	  dm_addrpatched
      lda         #$77
      sta         mem_addr+2
      sta	  target_addr+2
      lda         #$07
      sta         mem_addr+3
      sta	  target_addr+3

dm_addrpatched:

	rts

parse_addr32:
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         bad_address_error_pop
      cpy         #9                    ; Address >8 digits?
      bcs         bad_address_error_pop
      rts                               ; otherwise return

parse_addr16:
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         bad_address_error_pop
      cpy         #5                    ; Address >8 digits?
      bcs         bad_address_error_pop
      rts                               ; otherwise return

bad_address_error_pop:
      pla
      pla                               ; pop return address off stack
      +printstr bad_addr_msg
      jmp         next_command

      ; Y is used to count how many digits we've parsed so far (up to 8).
parse_hex_value:
      jsr         skip_spaces
      ; clear hex value accumulator - this could probably be made a few bytes shorter
      ldy         #0
      sty         hex_value+0
      sty         hex_value+1
      sty         hex_value+2
      sty         hex_value+3
      ; Fall through...
next_hex_digit:
      sty         y_save            ; remember Y
      cpx         cmdlen            ; are we at end of command?
      bcs         end_nibble        ; no more characters to parse...
      lda         cmdbuf,x
      cmp         #'0'
      bcc         end_nibble        ; A < '0'
      cmp         #'9'+1
      bcc         dec_digit         ; A < '9' + 1
      cmp         #'A'
      bcc         end_nibble        ; A < 'A'
      and         #$ff-$20          ; convert to upper case.
      cmp         #'F'+1
      bcs         end_nibble        ; A >= 'F' + 1
      sbc         #'A'-1-10
      bra         shift_msb
dec_digit:
      sbc         #'0'-1
shift_msb:
      asl                           ; shift nibble into upper 4 bits
      asl                           ; in preparation for shifting into
      asl                           ; address accumulator below
      asl
      phx
      ldx         #4                ; 4 bit shift
shift_value:
      asl
      rol         hex_value+0
      rol         hex_value+1
      rol         hex_value+2
      rol         hex_value+3
      dex
      bne         shift_value
      plx
      inx         ; consume character
      iny         ; one more hex digit parsed
end_nibble:
      cpy         y_save          ; did we parse anything?
      bne         next_hex_digit  ; keep going if we parsed something
      rts                         ; done... leave X with next character index, Y with # chars parsed

      ; copy hex_value to target_address and mem_addr. preserves X.
; (scope removed)
copy_hex_value_to_target_address:
      phx
      ldx         #3
@copy_addr:
      lda         hex_value,x
      sta         target_addr,x
      sta         mem_addr,x
      dex
      bpl         @copy_addr
      plx
      rts
; (scend removed)

; -------------------------------------
; IRQ command
; -------------------------------------
irq_cmd:
      plx                           ; pop x
      ldx         #$A
      lda         cmdchar
      cmp         #'i'               ; Enable IRQs
      beq         do_trace
      ldx         #$C               ; Otherwise Disable IRQs
      bra         do_trace

; -------------------------------------
; Trace command
; -------------------------------------
trace_cmd:
      plx                           ; pop x
      cpx         cmdlen            ; are we at end of command?
      bcs         trace_step        ; no more characters to parse, just do single step

      lda         cmdbuf,x
      cmp         #'1'               ; Stop CPU with IRQs disabled
      bne .anon_18
      ldx         #0
      bra         do_trace
      cmp         #'2'               ; Stop CPU with IRQs enabled
      bne .anon_18
      ldx         #$16
      bra         do_trace
.anon_18     cmp         #'0'               ; Let CPU free run, but begin recording history
      bne .anon_19
      ldx         #2
      bra         trace_hist
.anon_19     cmp         #'C'               ; trace continuous with IRQs enabled
      bne .anon_20
      ldx         #4
      bra         trace_cont
.anon_20     cmp         #'c'               ; trace continuous with IRQs disabled
      bne .anon_21
      ldx         #6
      bra         trace_cont
.anon_21     cmp         #'l'               ; Let CPU free run, but begin recording continous history
      bne .anon_22
      ldx         #8
      bra         trace_hist
.anon_22     jmp         next_command

trace_hist:
      stz         hist_write_lo
      stz         hist_write_hi
      bra         do_trace

trace_cont:
      lda         #1
      sta         trace_continuous

do_trace:
      lda         mon_trace
      and         trace_table,x
      ora         trace_table+1,x
      sta         mon_trace
      jmp         next_command

trace_table:
      !byte $ff,trace_irq_dis + trace_en; $00 - Trace Enabled, IRQ Disabled     '1'
      !byte $ff - trace_en - trace_irq_dis - trace_hist_cont_en,trace_hist_en; $02 - CPU Run, Record history         '0'
      !byte $ff - trace_irq_dis, trace_en; $04 - Trace Enable Continuous, IRQ ena 'C'
      !byte $ff, trace_irq_dis + trace_en; $06 - Trace Enable Continuous, IRQ dis 'c'
      !byte $ff - trace_en - trace_irq_dis,trace_hist_en + trace_hist_cont_en; $08 - CPU Run, Record continuous history 'l'
      !byte $ff - trace_irq_dis, $00; $0A - IRQ enabled
      !byte $ff, trace_irq_dis; $0C - IRQ disabled
      !byte $ff - trace_hyper_trap, $00; $0E - Hypervisor trap disable
      !byte $ff, trace_hyper_trap; $10 - Hypervisor trap enable
      !byte $ff - trace_flag_en, $00; $12 - Flag break disable
      !byte $ff, trace_flag_en; $14 - Flag break enable
      !byte $ff - trace_irq_dis, trace_en; $16 - Trace Enabled, IRQ Enabled

trace_step:
      lda         mon_trace_step
      eor         #1                   ; Toggle trace flag
      sta         mon_trace_step
      jmp         show_registers_cmd  ; Then display registers

; -------------------------------------
; Hypervisor Trap command
; -------------------------------------
hyper_trap_cmd:
      plx                               ; pop x
      cpx         cmdlen
      bcs         hyper_trap_dis        ; nothing to parse, treat like zero
      lda         cmdbuf,x
      ldx         #$10                  ; Assume hypervisor trap enable
      cmp         #'1'
      beq         do_trace

hyper_trap_dis:
      ldx         #$0E
      bra         do_trace

; -------------------------------------
; Debug command
; -------------------------------------
; Allow setting and display of various flags and things
debug_cmd:
      plx                               ; pop x
      cpx         cmdlen
      bcs         debug_cmd_simple      ; nothing to parse, treat like disable

      ; Parse hex value and set monitor trace flags with the value
      lda     	  hex_value+0
      sta     	  mon_trace

      ; FALL THROUGH
debug_cmd_simple:
	; Display mon_trace_step value
	lda	mon_trace_step
	jsr 	print_hex_byte
	lda	#$20
	jsr	output_char_monitor
	; Display current mon_trace value
	lda	mon_trace
	jsr 	print_hex_byte

	jsr	print_crlf
	jmp 	next_command

; -------------------------------------
; Flag break command
; -------------------------------------
flag_break_cmd:
      plx                               ; pop x
      cpx         cmdlen
      bcs         flag_break_dis        ; nothing to parse, treat like disable

      ;Try to parse flag mask
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         bad_mask
      cpy         #4                    ; require 4 hex digits
      bne         bad_mask
      lda         hex_value+0
      sta         flag_mask_lo
      lda         hex_value+1
      sta         flag_mask_hi
      ldx         #$14
      jmp         do_trace

bad_mask:
      +printstr bad_mask_msg
flag_break_dis:
      ldx         #$12
      jmp         do_trace

; -------------------------------------
; Print CPU State Command (z or Z with no arguments)
; -------------------------------------
state_cmd:
      +printstr state_msg
      ldy         #0                    ; init Y at zero
state_loop:
      cpy         state_cnt
      bcs         state_done
      tya                               ; get current index
      asl                               ; multiply by 8
      asl
      asl
      tax                               ; back to X for indexing
      lda         cpu_ustate,x
      jsr         print_hex_byte
      jsr         print_space
      lda         cpu_state_addr+3,x
      jsr         print_hex_byte
      lda         cpu_state_addr+2,x
      jsr         print_hex_byte
      lda         cpu_state_addr+1,x
      jsr         print_hex_byte
      lda         cpu_state_addr+0,x
      jsr         print_hex_byte
      lda         #$3a
      jsr         output_char
      lda         cpu_rdata,x
      jsr         print_hex_byte
      jsr         print_crlf
      iny
      bra         state_loop

state_done:
      jmp         next_command

bad_index:
      +printstr bad_index_msg
      jmp         next_command

; -------------------------------------
; Print CPU History Command (z or Z with index argument)
; -------------------------------------
history_cmd:
      plx                               ; pop x
      cpx         cmdlen
      beq         state_cmd
      ;Try to parse index
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         bad_index
      cpy         #4                    ; accept up to 3 hex digits
      bcs         bad_index
      ; compare index to 1023.  Well, ok, just compare upper byte.
      lda         hex_value+1
      cmp         #3
      bcs         bad_index
      sta         hist_read_hi
      lda         hex_value+0
      sta         hist_read_lo
      jsr         print_history
      jmp         next_command

; -------------------------------------
; Show Registers Command (r or R)
; -------------------------------------

      ; We wait a little bit for whatever the current instruction
      ; executing is to finish, then enable history record to the top
      ; location, then display that.
      ; Note: what should we do if continous tracing is enabled.  Just
      ; turn that off?  If we don't then the history stuff is going to be
      ; all wonky.

; (scope removed)
show_registers_cmd:
      ldx         #128
@lp:  dex
      bne         @lp

      ; Set history read and write indices to max hardware index.  Controller will drop unimplemented bits.
      lda         #$ff
      sta         hist_write_lo
      sta         hist_write_hi
      sta         hist_read_lo
      sta         hist_read_hi
      lda         mon_trace
      ora         #trace_hist_en
      sta         mon_trace           ; This should enable history writes, which should
                                      ; only take one cycle to execute and then should auto-disable.
      jsr         print_history       ; Display current history
      jmp         next_command
; (scend removed)

       ; This code formats and displays the currently selected history memory entry
       ;
       ; We use Y to index into format as we go, and X to index into jump table or monitor memory.
       ; See comment at history_fmt for table description.
; (scope removed)
print_history:
      +printstr history_msg
      ldy         #$ff
@history_loop:
      iny
      lda         history_fmt,y
      bmi         @history_space          ; print space first
@history_lookup:
      cmp         #$20
      bcs         @history_jmp            ; >= 32, do jump table lookup
      tax
      lda         monitor_mem,x
      jsr         print_hex_byte
      bra         @history_loop

@history_space:
      and         #$7f                    ; mask off "print space" bit
      tax
      jsr         print_space
      txa
      bra         @history_lookup

@history_jmp_table:
	      !word @history_end_of_display,@history_opcode,@history_io,@history_flags0,@history_flags1,@history_hypervisor,@history_roms,@history_print_padding_spaces

      ; Do table lookup.  Note, we don't subtract $20 here. Instead, subtract $40 from base of jump table.
@history_jmp:
      asl
      tax
      jmp         (@history_jmp_table-$40,x)

      ; Specialized display code for showing instruction opcode bytes
@history_end_of_display:
	jsr	print_crlf
	; Now display the next instruction that would be executed
	; We copy the PC to mem_addr, set the upper part of the address to $0777
	; for CPU context, and then call disassemble_one_instruction
	lda   monitor_mem+$05
	sta   mem_addr+0
	lda   monitor_mem+$06
	sta   mem_addr+1
	lda   #$77
	sta   mem_addr+2
	lda   #$07
	sta   mem_addr+3
	jmp   disassemble_one_instruction

@history_print_padding_spaces:
      ldx	#3
@history_space_loop:
      jsr	print_space
      dex
      bpl	@history_space_loop
      bra	@history_loop
@history_opcode:
      lda         monitor_Misc
      and         #3                          ; get # instruction bytes
      sta         num_bytes
      ldx         #0
@hist_arg_loop:
      cpx         num_bytes
      beq         @hist_space_loop
      lda         monitor_Opcode,x
      jsr         print_hex_byte
      inx
      bra         @hist_arg_loop
@hist_space_loop:
      jsr         print_two_spaces
      inx
      cpx         #4
      bne         @hist_space_loop
      bra         @history_loop

      ; Specialized display code for showing bit flags
@history_roms:
      lda         #<monitor_roms
      sta         flag_ptr
      lda         #<flag2_chars
      sta         flag_char_ptr
      ldx         #$8
      bra         @flagsLoopStart
@history_flags1:
      lda         #<monitor_Misc
      sta         flag_ptr
      lda         #<flag1_chars
      sta         flag_char_ptr
      ldx         #$4
      bra         @flagsLoopStart
@history_flags0:
      lda         #<monitor_p
      sta         flag_ptr
      lda         #<flag0_chars
      sta         flag_char_ptr
      ldx         #$8                         ; Display all 8 bits from P
@flagsLoopStart:
      phy
      ldy         #$00
@flagLoop:
      ldz #0
      lda         (flag_ptr),z                  ; 65C02 addressing mode
      and         flag_bits,y
      beq         @zeroFlag0
      lda         (flag_char_ptr),y
      bra         @printFlag
@zeroFlag0:
      lda         #'.'
@printFlag:
      jsr         output_char
      iny
      dex
      bne         @flagLoop
      ply
      jmp         @history_loop

      ; FastIO read/write/none
@history_io:
      lda         monitor_Misc
      and         #$08
      beq         @checkFastIORead
      lda         #'W'
      bne         @printFastIO
@checkFastIORead:
      lda         monitor_Misc
      and         #$04
      beq         @noRead
      lda         #'R'
      bne         @printFastIO
@noRead:
      lda         #$2d
@printFastIO:
      jsr         output_char
      jsr         print_space
      jmp         @history_loop

@history_hypervisor:
      lda         mem_status
      and         #$4
      beq         @noRead
      lda         #'H'
      bra         @printFastIO

      ; TODO - Monitor Hypervisor mode - need bit exposed in a register
      ; since this is "live" and not recorded state.

; (scend removed)

; Note: The code for watch setup and break setup are nearly identical so it might be worth
; trying to figure out how to unify them to save some code space.  The main differences are
; how many digits to accept, where to copy the hex_value to, and which bit to use to enable/disable
; watch versus trace.  This could maybe be done with some table lookups or something.
; ----------------------------------------
; Watch Command
; ----------------------------------------
watch_cmd:
      plx                               ; pop x
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         watch_disable
      cpy         #9
      bcs         watch_bad_addr

      ldx         #3                    ; copy hex value to watch address
.anon_23     lda         hex_value,x
      sta         watch_addr,x
      dex
      bpl .anon_23
      lda         mon_trace
      ora         #trace_watch_en       ; enable watch mode
      sta         mon_trace
      jmp         next_command
watch_bad_addr:
      jsr         bad_addr
watch_disable:
      lda         mon_trace
      and         #($ff - trace_watch_en) ; disable watch mode
      sta         mon_trace
      jmp         next_command

; ----------------------------------------
; Watch Matched "Command"
;
; For now this just displays register state and leaves the CPU in trace mode, which
; should have been auto-enabled by the controller hardware.
; ----------------------------------------

break_or_watch_match:
      ; Clear watch/break match status
      lda         mon_trace_step
      sta         mon_trace_step
      ; Print a ! to indicate that a watch or breakpoint has been hit
      lda	  #'!'
      jsr	  output_char
      ; Then dump the current register status
      jmp         show_registers_cmd

; ----------------------------------------
; Break Command
; ----------------------------------------
break_cmd:
      plx                               ; pop x
      jsr         parse_hex_value       ; returns with # of hex digits parsed in Y, X pointing at next index
      cpy         #0
      beq         break_disable
      cpy         #5
      bcs         break_bad_addr

      ldx         #1                    ; copy hex value to watch address
.anon_24     lda         hex_value,x
      sta         break_addr,x
      dex
      bpl .anon_24
      lda         mon_trace
      ora         #trace_break_en       ; enable break mode
      sta         mon_trace
      jmp         next_command
break_bad_addr:
      jsr         bad_addr
break_disable:
      lda         mon_trace
      and         #($ff - trace_break_en) ; disable break mode
      sta         mon_trace
      jmp         next_command

disassemble_done:
      jmp         next_command

; ----------------------------------------
; Disassemble Command
;
; Open Question: Use CPU view or allow disassembly of anywhere in 28 bit address space?
;
; For now to keep things simple I'm just going to do the 16-bit PC stuff.  It wouldn't be
; too hard to change if we don't care about wraparound (which wouldn't work, anyway).
;
; ----------------------------------------
disassemble_mem_cmd:
      plx                               ; pop x
      jsr         parse_addr32_or_continue

      ; We display mem_line_cnt instructions before stopping
      ; (which we keep track of in top_addr)
      lda  mem_line_cnt
      sta  top_addr

      ; Let's start out really simple and just print addresses and instruction bytes
disassemble_loop:
      ; See if we are done
      lda         top_addr
      bne .anon_25
      jmp         next_command
.anon_25     dec	  top_addr

      ; Also check UART.  If we get a char, then stop disassembly so we can get out if needed.
      bit         uart_status
      bmi         disassemble_done

      jsr	  disassemble_one_instruction

      jmp	  disassemble_loop

disassemble_one_instruction:

	; print leading comma before disassembled instructions
	lda	#$2C	; comma
	jsr	output_char

      ; Print address of instruction
      ldx         #3
.anon_26     lda         mem_addr,x
      jsr         print_hex_byte
      dex
      bpl .anon_26

      jsr         print_space

      ; Fetch instruction opcode byte
      lda         #0
      sta         mem_read
@wait_opcode:
      bit         mem_status
      bvs         disassemble_read_error
      bpl         @wait_opcode
      lda         mem_read
      sta         opcode_mem
      stx         mem_inc             ; Dummy write to increment read address

      tax                             ; move to X for metadata lookup
      lda         opdata,x
      pha
      and         #3
      sta         opcode_bytes
      pla                             ; reload
      lsr                             ; shift away 2 bit count
      lsr
      pha                             ; save intermediate
      and         #7                  ; mask off post mode
      sta         opcode_post
      pla                             ; reload partially shifted value
      lsr
      lsr
      lsr
      sta         opcode_pre

      lda         opnameidx,x         ; get name index
      tax
      lda         opnames_lo,x
      sta         opcode_name+0
      lda         opnames_hi,x
      sta         opcode_name+1

      ; Continue fetching opcode bytes as needed
      ldx         #1
get_opcode_bytes_loop:
      cpx         opcode_bytes
      beq         show_opcode_bytes
      lda         #0
      sta         mem_read
@wait_byte:
      bit         mem_status
      bvs         disassemble_read_error
      bpl         @wait_byte
      lda         mem_read
      sta         opcode_mem,x        ; save opcode byte
      stx         mem_inc             ; Dummy write to increment read address
      inx
      cpx         #2                  ; have we fetched just one byte?
      bne         get_opcode_bytes_loop ; not at two
      jsr         copy_base_addr
      bra         get_opcode_bytes_loop

copy_base_addr:
      lda         mem_addr+0            ; BBR/BBS branch offsets are relative to the next instruction
      sta         rel_base+0
      lda         mem_addr+1
      sta         rel_base+1
      rts

disassemble_read_error:
      jmp         dump_mem_read_error

show_opcode_bytes:
      ldx         #0
show_opcode_bytes_loop:
      lda         opcode_mem,x
      jsr         print_space_hex_byte
      inx
      cpx         opcode_bytes
      bne         show_opcode_bytes_loop

pad_opcode_bytes:
      cpx         #3
      beq         disassemble_instruction
      jsr         print_space
      jsr         print_two_spaces
      inx
      bra         pad_opcode_bytes

disassemble_instruction:
      jsr         print_two_spaces

      ; unpack instruction name
      ldy         #0
unpack_loop:
      lda         opcode_name+0
      and         #31
      clc
      adc         #'A'
      sta         opcode_chars,y
      ldx         #5
shift_name:
      ror         opcode_name+1
      ror         opcode_name+0
      dex
      bne         shift_name
      ; Done with iteration... see if we need more
      iny
      cpy         #3
      bne         unpack_loop

      ; Terminate string (probably not required)
      lda         #0
      sta         opcode_chars,y
      +printstr opcode_chars

      ; get original high bit from opcode_name (which has now been shifted to the bottommost bit)
      ; If this is set then it means this is an instruction that needs a 0-7 appended to the name.
      ; i.e. BBRi, BBSi, TRBi, TSBi
      lda         opcode_name+0
      and         #1
      beq         not_bit

      lda         opcode_mem            ; grab original opcode
      lsr
      lsr
      lsr
      lsr
      and         #7
      clc
      adc         #'0'
      jsr         output_char
      jsr         was_bit

      ; need to display 0-7
not_bit:
      jsr         print_space
was_bit:
      jsr         print_two_spaces

      lda         opcode_bytes
      cmp         #2
      bcc         all_done              ; < 2 bytes, all done
      lda         opcode_mem
      and         #$f
      cmp         #$f                   ; is it BBR/BBS?
      bne         not_bb                ; nope, not BB

      ; BBR/BBS require special handling because they have two arguments, so we handle displaying them
      ; manually.
      lda         opcode_mem+1
      jsr         print_dollar_hex_byte
      lda         #$2c
      jsr         output_char
      jsr         copy_base_addr
      lda         opcode_mem+2
      bra         calc_branch_offset8

not_bb:
      ldx         opcode_pre
      beq         show_argument         ; 0 means no prefix (and not relative)
      dex                               ; subtract one for table lookup
      lda         prefix_chars,x        ; grab char...
      beq         relative_addr         ; if it's zero it's a relative address
      jsr         output_char

show_argument:
      ldx         opcode_bytes
      dex                               ; subtract one for opcode...
      beq         show_post             ; none left
      lda         #$24                  ; $
      jsr         output_char
show_argument_byte:
      lda         opcode_mem,x
      jsr         print_hex_byte
      dex
      bne         show_argument_byte
      bra         show_post             ; go do postfix if needed

relative_addr:
      lda         opcode_bytes
      cmp         #3
      bne         branch8               ; not 3 bytes, so must be one byte relative addr
branch16:
      lda         opcode_mem+1
      sta         rel_offset+0
      lda         opcode_mem+2
      sta         rel_offset+1
      bra         sum_branch_offset
branch8:
      stz         rel_offset+1          ; clear high byte (assume positive branch offset)
      lda         opcode_mem+1          ; load branch offset
calc_branch_offset8:
      sta         rel_offset+0          ; store to low byte
      bpl         sum_branch_offset
      lda         #$ff
      sta         rel_offset+1          ; "sign extend" branch offset
sum_branch_offset:
      clc
      lda         rel_base+0
      adc         rel_offset+0
      sta         eff_addr+0
      lda         rel_base+1
      adc         rel_offset+1
      sta         eff_addr+1
      jsr         print_dollar_hex_byte
      lda         eff_addr+0
      jsr         print_hex_byte

      ; handle post
show_post:
      lda         opcode_post
      beq         all_done
      dec
      asl                               ; mult by two (could split table in two to avoid this and a register transfer)
      tay
      lda         post_str_ptrs+0,y
      ldx         post_str_ptrs+1,y
      jsr         printstr

      ; go do next instruction
all_done:
      jsr         print_crlf

      rts

      ; Bring in generated disassembly data
      !source "src/monitor/monitor_dis.asm"

; ----------------------------------------
; Output utilities
; ----------------------------------------
; (scope removed)
printstr:
      sta         string_ptr
      stx         string_ptr+1
      phy
      ldy         #$00
@lp:  lda         (string_ptr), y
      beq         @done
      jsr         output_char
      iny
      bne         @lp
@done:
      ply
      rts
; (scend removed)

print_crlf:
      +printstr crlf_str
      rts

print_two_spaces:
      lda         #$20
      jsr         output_char

print_space:
      lda         #$20
      jmp         output_char

print_dollar_hex_byte:
      pha
      lda         #$24
      jsr         output_char
      pla
      bra         print_hex_byte

print_space_hex_byte:
      pha
      lda         #$20
      jsr         output_char
      pla
      ; fall through...

; This little bit of code inspired by Woz's Apple I monitor.
print_hex_byte:
      pha
      lsr
      lsr
      lsr
      lsr
      jsr         print_hex_nibble
      pla

print_hex_nibble:
      and         #$0f
      ora         #'0'
      cmp         #'9'+1
      bcc         output_char
      adc         #6
      ;
      ; Intentional fallthrough
      ;

      ; Preserves all registers, always returns with N flag set, which may prove useful
      ; for doing shorter branches.
output_char:
      bit         uart_status
      bvc         output_char
      sta         uart_tx
      bit         protected_hw              ; check protected hw(6)
      bvc         output_char_done
output_char_monitor:
      bit         monitor_char_status       ; check if terminal emulator is ready for us...
      bvc         output_char_monitor       ; if not, wait....
      sta         monitor_char
output_char_done:
      rts

      ; Start Data section at a known page address so that certain things will be guaranteed
      ; not to straddle different pages
      !if * > $fe00 { !error "checkpc failed" }
      !fill ($fe00) - *, $00
flag0_chars:
      !text "NVEBDIZC"
flag1_chars:
      !text "MRGP"
flag2_chars:
      !text "reca8lhc"
flag_bits:
      !byte $80,$40,$20,$10,$08,$04,$02,$01

      !if * > $ff00 { !error "checkpc failed" }

cmd_jmp_cmds:
	; @ = dump memory from CPU perspective (was D)
	; D = disassemble instructions (was $)
      !text "!@M?HRTZWBG+I#EFSLDJ"
cmd_jmp_table:
      !word reset_cmd; !
      !word dump_cpu_memory_cmd; @ (show memory from CPU context)
      !word dump_memory_cmd; M
      !word print_banner; ? = help
      !word print_banner; H = help
      !word show_registers_cmd; R = show registers
      !word trace_cmd; T = set CPU trace/run mode
      !word history_cmd; Z = CPU history
      !word watch_cmd; W = Set/clear memory write watch point
      !word break_cmd; B = Set/clear CPU execution break point
      !word set_pc_cmd; G = Set CPU program counter
      !word set_bitrate_cmd; + = Set UART bitrate divisor
      !word irq_cmd; I = Enable/disable CPU interrupts
      !word hyper_trap_cmd; # = Enable/disable CPU hypervisor traps
      !word flag_break_cmd; E = Set/clear CPU flags watch point
      !word fill_mem_cmd; F = Fill memory with a value
      !word set_mem_cmd; S = Set memory contents
      !word load_mem_cmd; L = Load data into memory
      !word disassemble_mem_cmd; D = Disassemble memory
      !word debug_cmd; J = Various debug functions for the monitor itself

;securemode_entry_msg:
;	.byte   "All storage and communications devices have been disconnected.",13,10
;	.byte   "To proceed, type ACCEPT, or to abort, type REJECT.",13,10
;	.byte 0

;securemode_exit_msg:
;	.byte	"Check that only what you expect is in memory before proceeding.",13,10
;	.byte	"To release the data, type ACCEPT, or destroy it by typing REJECT."
;	.byte 13,10,0

banner_msg:
      !text "MEGA65 Serial Monitor",13,10
      !text "build "
      !source    "src/monitor/version.asm"
crlf_str:
      !byte 13,10,0

prompt_str:
      !text 13,10,".",0
backspace_msg:
      !text 8," ",8,0
state_msg:
      !text 13,10,"uS Address  Rd",13,10,0

history_msg:
      !text 13,10,"PC   A  X  Y  Z  B  SP   MAPH MAPL LAST-OP In     "
      !text "P  P-FLAGS   RGP uS IO ws h RECA8LHC",13,10,0

history_fmt:
      ; $00 - $1f : Offset into memory to print hex value from
      ; >= $20    : Table lookup to jump table
      ; $20 - Disassemble instruction and end
      ; $21 - Opcode
      ; $22 - IO
      ; $23 - Flags0
      ; $24 - Flags1
      ; $25 - Hypervisor
      ; $26 - ROM enables
      ; $27 - print five spaces
      ; High bit set implies printing a space first.
      !byte $06,$05,$81,$82,$83,$84,$8a,$8c,$0b,$90,$11,$8d,$0e,$80+$21,$15,$27
      !byte $80+$00,$80+$23,$80+$24,$88,$80+$22,$89,$80+$25,$00+$26,$20

bad_bitrate_msg:
      !text 13,10,"Bad bit rate divisor",13,10,0
set_pc_err_msg:
      !text 13,10,"Set PC timeout",13,10,0
read_timeout_msg:
      !text 13,10,"Read timeout",13,10,0
write_timeout_msg:
      !text 13,10,"Write timeout",13,10,0
bad_addr_msg:
      !text 13,10,"Address parse error",13,10,0
bad_index_msg:
      !text 13,10,"Bad index (must be 0-1023)",13,10,0
bad_mask_msg:
      !text 13,10,"Bad flag mask",13,10,0
bad_fill_msg:
      !text 13,10,"Bad fill value",13,10,0

monitor_nmi:
      rti

monitor_irq:
      rti

; NMI/Reset/IRQ vectors
			!if * > $fffa { !error "checkpc failed" }
			!fill ($fffa) - *, $00

      !word monitor_nmi
      !word monitor_reset
      !word monitor_irq
