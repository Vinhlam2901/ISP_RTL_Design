---
document_type: asic_ip_design_specification
document_id: "ISP-UART-SPEC"
title: "UART Design Specification"
ip_name: "UART"
version: "0.1"
status: "Draft"
language: "English"
rtl_language: "SystemVerilog IEEE 1800-2017"
rtl_rules: "VLSIT RTL Design Rules v2, proposed"
---

# UART Design Specification

This draft records the proposed UART architecture and the approved RX sampling and buffering decisions. Section 20 tracks design decisions.

## 1. Purpose, scope, and product context

The Universal Asynchronous Receiver/Transmitter (UART) IP transfers bytes between the DE10 Cyclone V design and a laptop through an external USB-to-UART adapter. The image controller decodes an image size byte, stores the received pixels in the input frame buffer, and supplies bytes from the output frame buffer for transmission. This specification records the UART image interface and leaves denoise algorithm details to the ISP design.

## 2. Normative references and precedence

- Project context from [the ISP design report, sections 2 and 3.4](Bao_cao_khoi_khu_nhieu_ISP.md).
- Naming baseline proposed for review is [VLSIT RTL Design Rules v2](VLSIT_ASIC_SOC_AI_SKILLS/.claude/skills/vlsit-asic-ip-microspec/reference/templates/VLSIT_RTL_Design_Rule.md).
- Adapter part, applicable vendor datasheet and protocol clauses are open under DEC-001.

## 3. Requirements and traceability

The requirement groups cover serial transmission, serial reception, baud generation, the byte interface, and reset and recovery. The approved RX requirements are listed in Section 10 and mapped to verification cases in Section 19.

## 4. Features and configurations

| Feature | Configuration or behavior |
|---|---|
| Serial link | 2 Mbaud, 8N1 |
| FPGA clock | 50 MHz nominal |
| Transmitter (TX) | Integer divider for the initial operating point |
| Fractional baud rate | Fractional RX sampling enables with a fixed 16× oversampling ratio. |
| Majority vote | The RX bit value is the majority of three samples around the bit center. |
| RX resynchronization per bit | Both rising and falling edges can qualify near a predicted data-bit boundary. Section 10.3 defines the 16× phase rules. |
| Receive input | Two-flop RXD synchronizer, two-tick falling-edge qualification in idle, and start-bit confirmation by majority vote. |
| RX FIFO | Synchronous, 16 entries of 8 bits, in the shared 50 MHz clock domain. |
| Back-to-back characters | RX accepts consecutive 8N1 characters. TX sends consecutive 8N1 characters when the next byte is available at the stop boundary. |
| RX error reporting | One core-clock pulse for a framing error or a receive overrun. |
| System traffic | Reply to the size code with `ACK` or `ERROR`. After an accepted size, reply to the payload with `ACK` followed by the processed image, or with `ERROR` on failure. |

## 5. Architecture

The receive path is RXD → RX synchronizer and deserializer → RX FIFO → input frame RAM write port. RAM write logic consumes the FIFO's parallel byte output while the laptop is sending the image. After the input image has been received and denoised, the transmit path reads bytes from the output frame RAM and serializes them onto TXD.

## 6. External interfaces and ports

The synthesizable UART boundary uses ordinary module ports and one 50 MHz clock. The DE10-Standard top brings out two serial signals. All UART byte transfers and error flags stay inside the FPGA. `LEDR0` shows denoise frame completion.

| Port | Direction | Bits | Function |
|---|---|---:|---|
| `i_clk`, `ni_rst` | In | 1 each | Core clock and active-low reset |
| `i_rxd`, `o_txd` | In, out | 1 each | Serial receive and transmit, both idle high |
| `i_tx_data`, `i_tx_valid` | In | 8, 1 | Byte offered to the serializer and its valid flag |
| `o_tx_ready`, `o_tx_byte_done` | Out | 1 each | TX byte acceptance and one-clock pulse at the end of its stop bit |
| `o_rx_data`, `o_rx_valid` | Out | 8, 1 | Oldest RX FIFO byte and its availability |
| `i_rx_ready` | In | 1 | Controller can consume the RX byte |
| `o_rx_full` | Out | 1 | All 16 RX FIFO entries are occupied |
| `o_rx_framing_err`, `o_rx_overrun` | Out | 1 each | One-clock RX error pulses |

A byte transfers on a rising edge when its ready and valid signals are both asserted. The image controller uses `o_tx_byte_done` to identify completion of the last byte of an image. Section 10.2 defines the RX FIFO-to-RAM and output RAM-to-TX transfers.

## 7. Clock, reset, and power

UART RX, both ports of the RX FIFO, and the input frame RAM write port use the same 50 MHz FPGA clock. The fractional RX sample tick is a clock enable in that domain. The two-flop synchronizer samples the asynchronous RXD pin on the 50 MHz clock. The UART RTL uses asynchronous active-low reset assertion. The DE10-Standard top synchronizes release over two core clock edges. Section 12 defines image-level reset behavior.

## 8. Parameters and elaboration configurations

The UART RTL uses a 50 MHz core clock, fixed 8N1 framing, 16× receive oversampling, and a 16-byte RX FIFO. Select baud at build time with `PARA_UART_DIV_INT` and `PARA_UART_FRT` in the DE10-Standard top. Those values feed `PARA_DIV_INT` and `PARA_FRT` in the UART. The default values are `16'd1` and `8'h90`, for 2 Mbaud.

The image RAM depth is fixed at build time. The one-byte size code selects a square 8-bit grayscale image per transaction.

| Size code | Supported dimensions | Pixel bytes per direction |
|---|---|---:|
| `0x04` | 16 × 16 | 256 |
| `0x06` | 64 × 64 | 4,096 |
| `0x07` | 128 × 128 | 16,384 |
| `0x08` | 256 × 256 | 65,536 |
| `0x09` | 512 × 512 | 262,144 |

The initial DE10-Standard build targets 256 × 256 grayscale images (`0x08`), matching the current fixed denoise dimensions. It uses two inferred single-port synchronous frame RAMs, each with 65,536 locations of 8 bits and a 16-bit address. The RAM arrays have no reset. The controller tracks frame validity and uses separate read and write phases for each RAM. Other size codes are reserved for builds that support their dimensions. Two full-size 512 × 512 frame RAMs would require 512 KiB of logical storage. Physical fit for that size remains open under DEC-012.

## 9. Data representation and arithmetic

Each character contains one low start bit, eight data bits sent LSB first, and one high stop bit. The shared scaled divisor is `Dscaled = {PARA_DIV_INT, PARA_FRT}`. Its eight fractional bits represent `Dscaled / 256`, and the baud rate is `fclk / (16 × Dscaled / 256)`.

For RX, the integer divisor `N = PARA_DIV_INT` sets the base sample interval. The sum of the current eight-bit residue and `PARA_FRT` is evaluated for the current interval. Its carry selects `N + 1` clocks and otherwise the interval lasts `N` clocks. At the sample edge, RX keeps the low eight bits of the sum as the next residue. Reset clears the residue and interval counter. For `N = 6` and `PARA_FRT = 0x40`, the intervals repeat `6, 6, 6, 7` core clocks.

At 50 MHz and 2 Mbaud, `PARA_DIV_INT = 1` and `PARA_FRT = 0x90` represent a divisor of `1 + 144/256`. Starting from zero residue, the RX sample intervals in core clocks are `1, 2, 1, 2, 1, 2, 1, 2, 2, 1, 2, 1, 2, 1, 2, 2`. The 16 intervals take 25 core clocks and return the residue to zero.

With `PARA_FRT = 0x00` and a valid integer divisor `N >= 1`, the fractional residue stays zero and the RX baud generator issues one sample enable every `N` core clocks. This gives an RX sample rate of `fclk / N` and an 8N1 baud rate of `fclk / (16 × N)`.

TX adds 16 each busy core clock to its bit-time accumulator and advances a bit when the sum reaches the same scaled divisor, retaining the remainder. The default scaled divisor is `24'h000190` (400), yielding exactly 25 core clocks per TX bit and 16 RX sample enables per 25 core clocks.

## 10. Detailed functional behavior

### 10.1 Modes and state transitions

**REQ-RX-005 — Start-bit acquisition.** In `IDLE`, a sampled falling edge on synchronized RXD starts a candidate. At the next oversampling tick, RX enters `START` if RXD is still low. The edge tick is phase 0 and the confirmation tick is phase 1. If RXD has returned high, RX discards the candidate and stays in `IDLE`. In `START`, RX samples at phases 7, 8, and 9 and latches the majority result at phase 9. A low result validates the start bit and RX enters `DATA` at the next bit boundary. A high result returns RX to `IDLE`.

**REQ-RX-006 — Stop-bit validation and recovery.** RX enters `STOP` at the bit boundary after the eighth data bit. It samples at phases 7, 8, and 9 and evaluates the majority at phase 9. For a high result, RX submits the byte to the FIFO and re-arms start detection in time for a directly following character. For a low result, RX discards the byte, asserts `framing_error` for one core clock, and waits for a synchronized high sample before qualifying another falling edge.

**REQ-RX-007 — RX overrun.** A valid received byte may enter the FIFO only if the FIFO is nonfull before the active clock edge. If the FIFO is full, RX discards the new byte and asserts `overrun` for one core clock, even if the RAM write path pops an older byte on that edge. The pop proceeds normally and the freed entry is available on the next cycle. RX still re-arms start detection.

**REQ-TX-001 — Back-to-back transmission.** TX shall send one full stop bit. If the next byte is available when the stop bit ends, TX shall start the next character at that boundary. Otherwise TX shall hold the line high until a byte can be sent. The byte interface shall allow the next byte to be available by the stop boundary for a continuous stream.

Reset takes precedence over byte and image completion as defined in Section 12.

### 10.2 Operations

**REQ-RX-004 — Synchronous receive buffering.** The RX FIFO shall store up to 16 received bytes in order. The FIFO write and read operations and the input frame RAM write shall use the shared core clock. Each byte delivered from the FIFO to the RAM write path shall be written once, and the frame write address shall advance once per committed byte.

For each image, the RAM write path shall wait for the RX FIFO to first become full. At that point it enters the drain state and stays there until the expected number of image bytes has been committed to the input frame RAM. In the drain state it shall consume each available byte whenever the RAM write path can accept it, while UART RX continues to receive incoming bytes. If the FIFO becomes empty, the write path shall wait for the next byte and resume without waiting for the FIFO to fill again. The final RAM write completes reception of the image. An image using this start policy shall contain at least 16 bytes.

The RX FIFO shall use show-ahead output. When it is nonempty, its oldest byte shall be available at the output before a read request. During the drain state, when the FIFO is nonempty and RAM can accept a write, assert the FIFO read enable and RAM write enable together. On that same rising edge of the core clock, RAM stores the byte at the current write address, the FIFO pops it, and the write address advances. An empty FIFO or a blocked RAM write shall suppress both enables and preserve the address.

**REQ-SYS-001 — Image size and receive completion.** At the start of an image transaction, the image controller shall pop one UART RX FIFO byte as a size code before enabling the pixel drain to RAM. It shall decode a supported code, latch the width, height, and expected pixel count, and begin the payload at RAM address 0. The size byte leaves the FIFO before `ACK`, so the payload starts with an empty FIFO. Each following payload byte is one 8-bit grayscale pixel in row-major order. The selected image must fit within the configured RAM depth. The controller shall assert `image_ready` on completion of the final payload write and supply the latched dimensions to denoise. In the initial 256 × 256 build, the expected count is 65,536 bytes and the last write address is 65,535.

**REQ-SYS-002 — Invalid size code.** If the first UART byte contains an unsupported size code, the image controller shall assert a size-code error. It shall reject the transaction before enabling the pixel FIFO or frame RAM writes for that image and shall keep `image_ready` deasserted.

**REQ-SYS-003 — Size-code response.** The laptop shall send the size byte and wait for one status byte before sending pixels. For a supported size code, the image controller shall latch the dimensions and prepare the receive path, then send `ACK` (`0x06`) over UART TX. On `ACK`, the laptop shall send the expected pixel payload. For an unsupported size code, the controller shall send `ERROR` (`0x15`) over UART TX and be ready to receive a new size byte when that response finishes. On `ERROR`, the laptop may retry with a size byte.

**REQ-SYS-004 — Payload response.** After an accepted size, the laptop shall interpret the next FPGA response byte as payload status. On successful reception, the final RAM write asserts `image_ready` and the controller sends `ACK` (`0x06`). After denoise completes, the FPGA shall return exactly the selected width multiplied by the selected height in 8-bit row-major grayscale pixels. The laptop shall read that many bytes and display the result with the selected dimensions. The next image transaction can start after the laptop receives the complete result. On reception failure, the controller sends `ERROR` (`0x15`) without output pixels. The status occupies a separate byte position, and all byte values are valid within the pixel data.

**REQ-TX-002 — Output RAM read-ahead and image completion.** Once denoise completes, the image controller shall read output frame RAM in byte order and use a one-byte holding register ahead of the TX serializer. The output RAM read is synchronous with a target latency of one core clock. Track each outstanding read so its response has an empty holding register. Assert `tx_valid` when the holding register contains a byte, and hold both data and `tx_valid` until TX accepts it with `tx_ready` on a rising core-clock edge. While the serializer sends the current byte, fill the holding register with the next byte if one remains. TX shall be able to accept that byte at the stop-bit boundary for back-to-back transmission. The image-level `tx_done` event shall occur when the final byte's stop bit has finished on TXD.

### 10.3 Cycle-level behavior

Proposed waveform cases are one TX character, one RX character with the voting samples marked, consecutive characters, false start or invalid stop, downstream stall, and reset during a transfer. Review these cases before drawing timing diagrams.

#### RX bit-boundary resynchronization

The RX phase counter advances once per oversampling tick and normally wraps from 15 to 0. Phase 0 represents the predicted bit boundary. All phases in the table are evaluated at the tick being processed, before any phase correction.

| Oversampling ratio | Candidate edge phases | Majority sample phases |
|---|---|---|
| 16× | 14, 15, 0, 1, 2 | 7, 8, 9 |

1. **REQ-RX-001 — Edge qualification.** While data-bit resynchronization is enabled and unlocked, either a sampled rising edge (0 to 1) or a sampled falling edge (1 to 0) on synchronized RXD can start a candidate if its first tick falls in the candidate window. Store the new level and check RXD again on the immediately following oversampling tick, including when that tick falls outside the candidate window. Accept the edge if the second sample still has the new level. If RXD returns to its prior level, discard the candidate and keep the current phase schedule. The return transition on that confirmation tick is part of the rejected candidate and is ignored for new edge detection.
2. **REQ-RX-002 — Phase correction and vote timing.** Take the majority samples at phases 7, 8, and 9. Latch the current bit at phase 9 using all three samples, and keep the current bit position until the next bit boundary. An accepted edge makes its first tick phase 0 and its confirmation tick phase 1. The following tick is phase 2. If the edge is rejected or there is no candidate, keep the nominal phase schedule. Advance the RX bit position exactly once at each boundary between bits of the frame, following the table below.
3. **REQ-RX-003 — One correction per bit.** After accepting an edge, lock resynchronization until the vote for the current bit completes. Reopen eligibility for the next bit boundary after that vote.

| Boundary event | Next bit position | Phase at the event |
|---|---|---|
| Counter wraps from 15 to 0 with no edge confirmed on that tick | Advance once | 0 |
| Edge confirmed before the nominal wrap (nominal phase 15) | Advance once | 1 |
| Edge confirmed on the nominal wrap tick (nominal phase 0) | Advance once | 1 |
| Edge confirmed after the nominal wrap (nominal phases 1, 2, or 3) | Keep the position already entered at the wrap | 1 |

For example, a candidate can start at phase 2 and be confirmed at the tick originally scheduled as phase 3. If accepted, that tick becomes phase 1 and the vote uses corrected phases 7, 8, and 9. If rejected, phase 3 is preserved and the vote uses the original phases 7, 8, and 9. Confirmation can occur at nominal phases 15, 0, 1, 2, or 3, which are outside the voting phases. Qualification rejects a glitch observed on only one oversampling tick. A disturbance that holds the new level across both ticks can still qualify.

For example, sampled sequences `0, 1, 0` and `1, 0, 1` represent one-tick disturbances. Both are rejected, including when the return transition is also inside the candidate window. The idle-to-start transition uses the falling-edge rule in Section 10.1.

## 11. Register and programming model

The image controller exchanges bytes through the valid/ready ports in Section 6. Select the FPGA baud with the build parameters in Section 8, then open the laptop's USB–UART port at the matching baud in 8N1 mode. At 50 MHz, `PARA_UART_DIV_INT = 16'd3` and `PARA_UART_FRT = 8'h64` provide the nominal 921600 baud profile for a classic CP2102 adapter.

## 12. Error handling and recovery

Section 10.1 defines false-start rejection, framing-error recovery, and overrun reporting. Section 10.2 defines rejection and retry for an unsupported size code.

**REQ-SYS-005 — Payload abort and retry.** While waiting for the expected pixels after the size `ACK`, a `framing_error`, an `overrun`, or 100 ms without a UART RX byte or error event shall abort the image if reception is incomplete. The timeout starts at the end of the size `ACK` and restarts on each RX byte or error event. On abort, inhibit `image_ready` and RAM writes, clear the receive count, and drain the RX FIFO with `i_rx_ready` while discarding its bytes. Keep draining any subsequent RX bytes during recovery. Send a single payload `ERROR` once the FIFO has drained and there has been a 100 ms interval without an RX byte or error event, measured from the last such event or the end of the size `ACK` if none has arrived. An abort takes precedence over receive completion on the same cycle. After `ERROR` finishes, return to the size-code state. The laptop shall send the pixels with gaps under 100 ms and shall wait for the payload response before retrying from the size byte.

**REQ-SYS-006 — Reset during an image transaction.** Reset shall cancel the current image transaction, drive TXD high, clear the FIFO and image counters, and invalidate both frame buffers. The RAM contents may be retained. After reset, the controller shall discard RX bytes and wait for 100 ms without an RX byte or error event before accepting a new size code. The next image shall start at RAM address 0. Denoise may start only after the number of committed input pixels matches the selected size. The laptop shall discard a partial result on a known reset or receive timeout, and shall only display a result after receiving the full expected pixel count for that transaction.

## 13. Performance, power, and area

At 2 Mbaud with 8N1 framing, a continuous RX stream delivers 200,000 payload bytes per second. The nominal interval between bytes is 5 µs, equivalent to 250 cycles at 50 MHz. The input RAM write port is available throughout normal image reception. After the first full condition, the path shall free at least one FIFO entry before the next received byte requires an entry and continue accepting bytes at the supported receive rate. The FIFO-to-RAM path can commit one byte per core cycle, so a full 16-byte FIFO drains in 16 transfer cycles (0.32 µs), excluding startup latency. The initial system target is a complete single-image round trip at 2 Mbaud.

At 2 Mbaud with 8N1 framing, TX takes 250 core cycles per byte at 50 MHz. The one-cycle output RAM read and one-byte holding register are intended to make the next byte available before the current stop bit ends. Supported baud mismatch and Quartus timing and resource criteria remain open.

## 14. RTL implementation contract

New UART RTL follows the denoise convention: `i_` and `o_` for ports, `ni_rst` for active-low reset, `reg_` for registered state, `w_` for combinational signals, and `u_` for instances. Use two-space indentation, aligned port maps and consecutive assignments, and descriptive labels and purpose comments for each `always` block. Prefer explicit, readable state and counter logic for the first implementation.

## 15. Verification specification

The executable UART cases and the pending image and board cases are listed in [UART_TESTPLAN.md](UART_TESTPLAN.md).

Proposed cases cover loopback, all byte values, consecutive bytes, fractional tick spacing, receive phase and baud offset, injected sampling glitches, FIFO-to-RAM delivery, invalid stop, overrun, reset in flight, and a complete board transaction. Section 19 defines the acceptance criteria for the approved RX and TX behavior.

## 16. DFT and testability

Review simulation observability and FPGA loopback or Signal Tap debug points.

## 17. Physical design and timing integration

The DE10-Standard board top uses `CLOCK_50` (`PIN_AF14`) and `KEY0` (`PIN_AJ4`). It asserts reset from KEY0 and synchronizes release to the 50 MHz clock. `UART_RXD` is on JP1 `GPIO[0]` (`PIN_W15`) and `UART_TXD` is on JP1 `GPIO[1]` (`PIN_AK2`). `LEDR0` drives onboard `LEDR[0]` (`PIN_AA24`). It lights on the last valid denoise output and remains on until reset or the next image starts. The pin assignment fragment selects 3.3 V LVTTL. Connect a 3.3 V logic USB–UART adapter with TX and RX crossed and a common ground. The adapter model, Quartus timing constraints, and board tests remain open.

## 18. Security, safety, and reliability

Sections 10.2 and 12 define rejection and recovery for unsupported size codes, incomplete payloads, and UART RX errors during payload reception.

## 19. Requirement-to-verification traceability

| Requirement | Cases | Acceptance criterion |
|---|---|---|
| REQ-RX-001 | Stable rising and falling edges at the first and last window phases, one-tick positive and negative glitches with both transitions in the window, and edges outside the window | Both edge polarities can qualify in the data-bit resynchronization window. Glitches and out-of-window edges leave the phase schedule unchanged. A glitch return transition does not create a new candidate. A stable edge at phase 2 can qualify on the next tick outside the window. |
| REQ-RX-002 | No transition, accepted edge confirmed before, on, or after the nominal wrap, and rejected candidate at phase 2 | The vote latches the bit at phase 9 on the active schedule. The bit position advances exactly once at the next boundary. A late confirmation corrects the phase to 1 while retaining the bit position entered at the wrap. |
| REQ-RX-003 | Additional transition after an accepted correction, followed by a qualified edge at the next bit boundary | No additional correction occurs before the current vote completes. The next boundary can accept a qualified candidate. |
| REQ-RX-004 | Initial fill with back-to-back input at 2 Mbaud, concurrent RX and drain, empty FIFO, blocked RAM write, FIFO pointer wrap, and a final partial FIFO | The first full condition starts the drain and frees an entry before the next byte arrives. Each FIFO pop coincides with a RAM write and a single address advance. An empty FIFO or a blocked write preserves the address. Each accepted image byte reaches the expected RAM address once and in order, and completion occurs on the final RAM write. |
| REQ-RX-005 | One-tick low pulse in idle, qualified falling edge followed by a high center vote, and valid start bit | The one-tick pulse leaves RX in `IDLE`. A qualified edge sets phase 1 at confirmation. A high vote returns RX to `IDLE`. A low vote enters `DATA` at the next bit boundary. |
| REQ-RX-006 | Consecutive characters with exactly one stop bit between them, and invalid stop followed by a low interval and a valid new character | RX receives both consecutive valid bytes in order. An invalid stop produces a one-clock `framing_error` and no FIFO write. RX qualifies a new start after observing a high level. |
| REQ-RX-007 | Valid stop when the FIFO is full, both with and without a simultaneous pop | `overrun` is asserted for one core clock and the incoming byte is discarded. A simultaneous pop still delivers the oldest byte. The freed entry can accept a later byte. |
| REQ-TX-001 | Consecutive available TX bytes and a delayed next byte | A continuous stream has exactly one full stop bit between characters. TX holds a high line while waiting for a delayed byte. |
| REQ-TX-002 | First and last RAM reads, a held byte while TX is busy, and consecutive image bytes | Each RAM byte is accepted once in address order. Data and `tx_valid` stay stable while TX is busy. The next byte can start at the current stop boundary. The image completion event occurs when the last stop bit ends. |
| REQ-SYS-001 | Each supported image size and two successive transfers with different supported size codes | The size byte is decoded before pixel reception. The selected number of payload bytes is written to RAM, and the final write asserts `image_ready` with the selected dimensions. |
| REQ-SYS-002 | A header whose size code is outside the supported set | The size-code error is reported. The controller leaves the pixel FIFO and RAM write path disabled for that image and keeps `image_ready` deasserted. |
| REQ-SYS-003 | Supported size followed by payload after `ACK`, and unsupported size followed by retry after `ERROR` | The laptop receives one status byte per size code. The receiver is ready for the first pixel after `ACK`, or for a new size byte after `ERROR`. `image_ready` asserts on the final pixel write. |
| REQ-SYS-004 | Complete a laptop–FPGA image round trip, return `0x15` as the first pixel in a protocol test, and inject a failed payload | Success sends `0x06` before exactly the selected number of result pixels, and the laptop displays the processed image at the selected size. In the protocol test, the laptop interprets the first pixel `0x15` as data. Failure sends `0x15` in the status position and no pixels. |
| REQ-SYS-005 | No payload after the size acknowledgment, truncated payload, RX error with trailing bytes, and a valid retry | An aborted image never starts denoise. The FPGA discards trailing bytes, sends one error after the receive gap, and accepts the retry from RAM address 0. |
| REQ-SYS-006 | Reset during pixel reception, denoise, or result transmission, then retry after an RX gap | Reset invalidates the aborted image and discards trailing bytes until the RX gap elapses. The next complete image starts at address 0. The laptop displays only a complete result. |

## 20. Assumptions, dependencies, and decisions

| Decision | Topic | Design impact |
|---|---|---|
| DEC-001 | Exact board, USB-to-UART adapter, vendor reference, and supported serial profile | Establishes electrical and framing requirements |
| DEC-002 | Approved. Use the FIFO full flag before the active clock edge for RX acceptance. A simultaneous pop from a full FIFO frees its entry for the next cycle | Defines FIFO acceptance and overrun behavior |
| DEC-003 | Approved. Build-time integer and fractional parameters define one shared Q8 divisor. Default 2 Mbaud at 50 MHz, fixed 8N1 and 16× RX oversampling. Open. Guaranteed baud mismatch tolerance | Defines the serial build profile and receive sampling verification |
| DEC-004 | Approved. Reset cancels the image and invalidates both frame buffers. The controller waits for a 100 ms RX gap before accepting a new size code. The initial RTL implements the core reset timing in Section 7 | Determines restart behavior on reset |
| DEC-005 | RTL naming convention and timing targets | Determines naming and implementation acceptance |
| DEC-006 | Approved. Fixed 16× RX oversampling, two-tick qualification of both edge polarities for data-bit resynchronization, vote latch at phase 9, and bit advance at the boundary | Defines RX sampling, phase correction, and bit progression |
| DEC-007 | Approved. Single-clock RX FIFO with 16 entries of 8 bits. UART RX, FIFO, and input frame RAM write port share the 50 MHz clock | Defines receive buffering and the RX-to-RAM clock domain |
| DEC-008 | Approved. Two-tick falling-edge qualification in idle, start-bit vote at phase 9, and transition to data at the next bit boundary | Defines the RX frame entry sequence |
| DEC-009 | Approved. Stop vote at phase 9, one-clock framing and overrun error pulses, and back-to-back 8N1 operation in RX and TX | Defines byte completion, error reporting, and continuous serial traffic |
| DEC-010 | Approved. Start the input RAM drain on the first full condition, then use show-ahead FIFO output for a same-edge FIFO pop and RAM write through the final image byte | Defines the RX FIFO-to-RAM transfer policy |
| DEC-011 | Approved. Read one byte ahead from output RAM, transfer via `tx_valid` and `tx_ready`, and report image transmit completion at the end of the final stop bit | Defines the output RAM-to-TX transfer and completion timing |
| DEC-012 | Approved. Initial 256 × 256 build with two 65,536 × 8 frame RAMs. Build-time capacity with the one-byte size codes in Section 8, matching input and output dimensions, and rejection of unsupported codes. Open. Target-board memory fit for 512 × 512 | Defines frame storage, size selection, and the returned image format |
| DEC-013 | Approved. Use a one-byte status (`ACK` = `0x06`, `ERROR` = `0x15`) after the size code and after the payload. Abort an incomplete or failed payload and use a 100 ms receive gap before reporting the error and allowing retry | Defines image status and recovery sequencing |

## 21. Glossary

- **8N1** means eight data bits, no parity, and one stop bit.
- **RX and TX** mean receiver and transmitter.
- **Oversampling** means taking multiple samples within each serial bit period.

## 22. References used to shape this template

- [ISP design report](Bao_cao_khoi_khu_nhieu_ISP.md).
- [VLSIT ASIC IP Design Specification Template](VLSIT_ASIC_SOC_AI_SKILLS/.claude/skills/vlsit-asic-ip-microspec/reference/templates/VLSIT_ASIC_IP_Design_Specification_Template.md).
