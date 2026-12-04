# Executing an Ethernet frame in HYPPO

The Ethernet controller recognises the existing magic signature and `$8000`
keycode, but delays that key event until the complete frame has been accepted
and committed to an RX buffer. It then suspends RX and forces that buffer into
the mapped RX window. The normal CPU-side ring position is retained. Ordinary
remote keyboard events still use the existing immediate path.

The controller waits for the CPU-side selection to be active before releasing
the special key event through the existing keyboard/hyperrupt wiring. No new
CPU trap or external Ethernet signal is needed. Frames rejected by the current
CRC/filter policy, frames dropped because the ring is full, and triggers while
Ethernet loading is disabled do not suspend RX or raise the event.

## Registers and buffer lifetime

* `$D6E0` bit 5 reads as one while a hyperrupt frame is forcibly presented.
* Writing command `$02` to `$D6E4` ACKs the hyperrupt: it releases the override
  and allows RX to resume. It does not pop or consume a queued frame.
* Ordinary `$D6E1` next-frame requests do not move the ring position while the
  override is active. ACK without a pending hyperrupt has no effect.
* Incoming frames during suspension are discarded. TX remains available.
  After ACK, RX waits for the wire to be idle before looking for a preamble.
* Reset releases the hold as well.

The triggering frame remains in the ordinary RX queue after ACK, in its
original order among any older frames. ETHLOAD's existing queue purge therefore
still removes it on the legacy path.

## Packet entry and return

HYPPO maps `$FFDE000-$FFDFFFF` at `$6000-$7FFF`, exposing RX at `$6800-$6FFF`.
The two leading buffer bytes contain length/status; the Ethernet header starts
at buffer offset 2. Offsets below include that prefix:

| Buffer offset | Wire-frame offset | Contents |
| --- | --- | --- |
| 100-109 | 98-107 | `65 47 53 4B 45 59 43 4F 44 45` signature, hexadecimal |
| 110-111 | 108-109 | `00 80` hyperrupt keycode |
| 112 | 110 | `$A9` selects instant execution and is its first opcode |

If the frame has enough data for at least `LDA #imm / RTS` before its FCS and
the byte at offset 112 is `$A9`, HYPPO calls `$6870`. For example, bytes
`A9 00 60` at offsets 112-114 form a returning no-op payload. The usual Ethernet
loading enable controls still apply.

The payload runs in HYPPO context. It must return with `RTS`, preserve HYPPO's
stack and base page, and leave the mapping and I/O usable by the caller. It must
leave the saved user-context registers untouched and avoid nested hypervisor
traps if it intends to resume the interrupted program. Any other machine state
it changes is its responsibility to restore. It can transmit while RX is held.
To receive further frames, it must relocate and arrange its own ACK/return
sequence instead of continuing to execute from a released RX buffer.

After a normal return, HYPPO writes ACK and exits through `$D67F`, restoring the
interrupted CPU context. On a nonmatching or short frame, it removes the
temporary mapping, ACKs, then follows the existing ETHLOAD.M65 load/start path.
Both decisions precede the legacy handler's changes to saved CPU/task state.
Trap `$48` without a pending Ethernet frame retains the original load path.

The FPGA Ethernet logic and HYPPO handler must be updated together: an older
handler does not issue the ACK needed to release the new hold.

## Verification

```
make ethhyperruptsimulate USE_LOCAL_GHDL=1
make ethhyperruptsimulate USE_LOCAL_GHDL=1 ETH_HYPERRUPT_ARGS=-gcpu_half_period_ns=7
make ethhyperruptsimulate USE_LOCAL_GHDL=1 ETH_HYPERRUPT_ARGS=-gten_megabit=true
make hyppoethernettest DO_SMU=0
```

The RMII regression uses four buffers and independent clocks to check completion
timing, forced visibility with older queued traffic, suspension, queue order,
ring wrap, ACK during incoming traffic, ordinary keys, rejected frames, full
buffers, disabled loading, and reset recovery. The optional 10 Mbit run bypasses
CRC checking because the existing receiver holds CRC `D_VALID` for multiple
50 MHz cycles at that speed; this also occurs before these changes. CRC
acceptance/rejection is covered by the default 100 Mbit run.

The HYPPO regression executes a returning payload and checks that saved CPU
state is unchanged, then checks the legacy, short-frame, and no-pending paths.
It stops at the hardware exit instruction because `hyppotest` does not emulate
CPU context restoration or the Ethernet handshake. No FPGA hardware validation
is implied by these simulations.
