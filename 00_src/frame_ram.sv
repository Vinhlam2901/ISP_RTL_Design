// Single-port frame storage. The same address port serves reads and writes.
module frame_ram #(
  parameter int PARA_ADDR_WIDTH = 16
) (
  input  logic                       i_clk,
  input  logic                       i_en,
  input  logic                       i_wr_en,
  input  logic [PARA_ADDR_WIDTH-1:0] i_addr,
  input  logic [7:0]                 i_wr_data,
  output logic [7:0]                 o_rd_data
);

  // Allocate one byte at every address representable by i_addr.
  localparam int LPARA_DEPTH = 2 ** PARA_ADDR_WIDTH;

  // Direct Quartus inference toward the Cyclone V M10K memory blocks.
  (* ramstyle = "M10K" *) logic [7:0] memory [0:LPARA_DEPTH-1];

  // At a rising edge with i_en high, i_wr_en selects a write to memory[i_addr].
  // Otherwise, that enabled edge captures memory[i_addr] into o_rd_data.
  // The output holds its last read value during writes and idle cycles.
  // The controller resets frame validity separately and marks a new frame valid
  // after all of its pixels have been written.
  always_ff @(posedge i_clk) begin : p_ff_ram_access
    if (i_en) begin
      if (i_wr_en) begin
        memory[i_addr] <= i_wr_data;
      end else begin
        o_rd_data <= memory[i_addr];
      end
    end
  end

endmodule
