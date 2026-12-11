module uart_rx (
  input  logic       i_clk,
  input  logic       ni_rst,
  input  logic       i_rxd,
  input  logic       i_sample_en,
  output logic [7:0] o_data,
  output logic       o_push,
  output logic       o_framing_err
);

  typedef enum logic [2:0] {
    ST_IDLE, ST_START, ST_DATA, ST_STOP, ST_WAIT_HIGH
  } rx_state_t;

  (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *)
  logic       reg_rxd_meta, reg_rxd_sync;
  logic       reg_stable_rxd;
  logic       reg_edge_pending;
  logic       reg_start_candidate;
  logic       reg_resync_candidate;
  rx_state_t  reg_state;
  logic [3:0] reg_phase;
  logic [2:0] reg_bit_idx;
  logic [7:0] reg_data;
  logic       reg_resync_locked;
  logic       reg_sample_7, reg_sample_8;
  logic       w_early_window;
  logic       w_late_window;
  logic       w_resync_window;
  logic       w_edge_confirm;
  logic       w_start_confirm;
  logic       w_resync_confirm;
  logic       w_bit_boundary;
  logic       w_vote;
  logic       w_stop_vote;

  // Cross the asynchronous RXD pin into the core clock before sampling it.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_rxd_sync
    if (!ni_rst) begin
      reg_rxd_meta <= 1'b1;
      reg_rxd_sync <= 1'b1;
    end else begin
      reg_rxd_meta <= i_rxd;
      reg_rxd_sync <= reg_rxd_meta;
    end
  end

  // At phases 14, 15, and 0 the FSM still identifies the preceding bit.
  // At phases 1 and 2 it already identifies the target data bit.
  assign w_early_window   = ((reg_phase >= 4'd14) || (reg_phase == 4'd0)) &&
                            ((reg_state == ST_START) || ((reg_state == ST_DATA) && (reg_bit_idx != 3'd7)));
  assign w_late_window    = ((reg_phase == 4'd1) || (reg_phase == 4'd2)) && (reg_state == ST_DATA);
  assign w_resync_window  = !reg_resync_locked && (w_early_window || w_late_window);
  assign w_edge_confirm   = reg_edge_pending && (reg_rxd_sync != reg_stable_rxd);
  assign w_start_confirm  = w_edge_confirm && reg_start_candidate;
  assign w_resync_confirm = w_edge_confirm && reg_resync_candidate;

  // Qualify every level transition against the last stable level. Tag a candidate
  // on its first tick for start acquisition or resync. Its second tick confirms
  // the change or absorbs a one-tick glitch, including the return transition.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_edge_candidate
    if (!ni_rst) begin
      reg_stable_rxd       <= 1'b1;
      reg_edge_pending     <= 1'b0;
      reg_start_candidate  <= 1'b0;
      reg_resync_candidate <= 1'b0;
    end else if (i_sample_en) begin
      if ((reg_state == ST_WAIT_HIGH) && reg_rxd_sync) begin
        reg_stable_rxd       <= 1'b1;
        reg_edge_pending     <= 1'b0;
        reg_start_candidate  <= 1'b0;
        reg_resync_candidate <= 1'b0;
      end else if (reg_edge_pending) begin
        if (w_edge_confirm) begin
          reg_stable_rxd <= reg_rxd_sync;
        end
        reg_edge_pending     <= 1'b0;
        reg_start_candidate  <= 1'b0;
        reg_resync_candidate <= 1'b0;
      end else if (reg_rxd_sync != reg_stable_rxd) begin
        reg_edge_pending     <= 1'b1;
        reg_start_candidate  <= (reg_state == ST_IDLE) && !reg_rxd_sync;
        reg_resync_candidate <= w_resync_window;
      end
    end
  end

  // reg_phase is the phase of the tick about to be processed. An early
  // confirmation can replace the nominal phase-0 boundary with a phase-1 tick.
  assign w_bit_boundary = (reg_phase == 4'd0) || ((reg_phase == 4'd15) && w_resync_confirm);
  assign w_vote         = (reg_sample_7 & reg_sample_8) |
                          (reg_sample_7 & reg_rxd_sync) |
                          (reg_sample_8 & reg_rxd_sync);
  assign w_stop_vote    = i_sample_en && (reg_state == ST_STOP) && (reg_phase == 4'd9);
  assign o_push         = ni_rst && w_stop_vote && w_vote;
  assign o_data         = reg_data;

  // Acquire a frame, collect each center vote, and move the bit index only at
  // the boundary. A late resync adjusts phase while keeping the current index.
  always_ff @(posedge i_clk or negedge ni_rst) begin : p_ff_receive
    if (!ni_rst) begin
      reg_state         <= ST_IDLE;
      reg_phase         <= '0;
      reg_bit_idx       <= '0;
      reg_data          <= '0;
      reg_resync_locked <= 1'b0;
      reg_sample_7      <= 1'b0;
      reg_sample_8      <= 1'b0;
      o_framing_err     <= 1'b0;
    end else begin
      o_framing_err <= w_stop_vote && !w_vote;
      if (i_sample_en) begin
        case (reg_state)
          ST_IDLE: begin
            if (w_start_confirm) begin
              reg_state   <= ST_START;
              reg_phase   <= 4'd2;
              reg_bit_idx <= '0;
            end
          end

          ST_WAIT_HIGH: begin
            if (reg_rxd_sync) begin
              reg_state <= ST_IDLE;
            end
          end

          ST_START, ST_DATA, ST_STOP: begin
            if (w_resync_confirm) begin
              // The confirmation tick is phase 1, so the next tick is phase 2.
              reg_phase         <= 4'd2;
              reg_resync_locked <= 1'b1;
            end else begin
              reg_phase <= reg_phase + 1'b1;
            end

            case (reg_phase)
              4'd7: reg_sample_7 <= reg_rxd_sync;
              4'd8: reg_sample_8 <= reg_rxd_sync;
              4'd9: begin
                reg_resync_locked <= 1'b0;
                case (reg_state)
                  ST_START: if (w_vote) reg_state <= ST_IDLE;
                  ST_DATA:  reg_data <= {w_vote, reg_data[7:1]};
                  ST_STOP:  reg_state <= w_vote ? ST_IDLE : ST_WAIT_HIGH;
                  default: ;
                endcase
              end
              default: ;
            endcase

            if (w_bit_boundary) begin
              case (reg_state)
                ST_START: reg_state <= ST_DATA;
                ST_DATA: begin
                  if (reg_bit_idx == 3'd7) begin
                    reg_state <= ST_STOP;
                  end else begin
                    reg_bit_idx <= reg_bit_idx + 1'b1;
                  end
                end
                default: ;
              endcase
            end
          end

          default: reg_state <= ST_IDLE;
        endcase
      end
    end
  end

endmodule
