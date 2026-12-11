module tb_subblock_noise_reduction();
  import package_param::*;

  localparam int TOTAL_PIXELS = WIDTH * LENGTH;

  // Khai báo tín hiệu
  logic                   i_clk;
  logic                   ni_rst;
  logic                   i_ready;
  logic [WIDTH_PIXEL-1:0] threshold_i;
  logic [WIDTH_PIXEL-1:0] i_pix;
  logic                   valid_o;
  logic [WIDTH_PIXEL-1:0] pix_filt_o;

  // ROM ảo chứa ảnh đầu vào
  logic [7:0] img_rom [0:TOTAL_PIXELS-1];
  
  // File handler để ghi ảnh đầu ra
  integer file_out;
  int output_count;

  // Gọi (Instantiate) Mạch Design của bạn
  subblock_noise_reduction dut (
    .i_clk(i_clk),
    .ni_rst(ni_rst),
    .i_ready(i_ready),
    .threshold_i(threshold_i),
    .i_pix(i_pix),
    .valid_o(valid_o),
    .pix_filt_o(pix_filt_o)
  );

  // Tạo Clock (100MHz)
  initial begin
    i_clk = 0;
    forever #5 i_clk = ~i_clk; 
  end
  initial begin
    $dumpfile("wave.vcd");
    $dumpvars(0, tb_subblock_noise_reduction); 
  end
  // Khối đẩy dữ liệu đầu vào (Stimulus)
  initial begin
    // 1. Nạp ảnh từ file hex vào ROM ảo trong Testbench
    $readmemh("../02_sim/python_sim/image_in.hex", img_rom);
    // 2. Mở file để chuẩn bị ghi kết quả
    file_out = $fopen("../02_sim/python_sim/image_out.hex", "w");
    if (!file_out) begin
      $display("LỖI: Không thể tạo file image_out.hex");
      $finish;
    end
    // 3. Khởi tạo tín hiệu và Reset mạch
    ni_rst = 0;
    i_ready = 0;
    i_pix = 0;
    threshold_i = 8'd50; // Đặt ngưỡng nhiễu muối tiêu (tùy bạn tinh chỉnh)
    repeat (4) @(negedge i_clk);
    ni_rst = 1; // Nhả reset
    @(negedge i_clk);

    // Đổi dữ liệu ở cạnh xuống để mạch lấy mẫu ổn định ở cạnh lên.
    i_ready = 1;
    for (int i = 0; i < TOTAL_PIXELS; i++) begin
      i_pix = img_rom[i];
      @(negedge i_clk);
    end
    
    // Top tự đưa các pixel cuối qua hai bộ lọc sau khi nguồn ảnh dừng.
    i_ready = 0;
    repeat (2 * WIDTH + 64) @(negedge i_clk);
    if (output_count != TOTAL_PIXELS) begin
      $fatal(1, "Expected %0d output pixels, received %0d", TOTAL_PIXELS, output_count);
    end

    $fclose(file_out);
    $display("MÔ PHỎNG HOÀN TẤT. Hãy dùng Python để xem image_out.hex");
    $finish;
  end

  // Khối hứng dữ liệu đầu ra (Monitor)
  always @(posedge i_clk) begin
    if (valid_o) begin
      output_count++;
      // Cứ mỗi khi mạch nhả valid_o = 1, ghi pixel đó vào file hex
      $fdisplay(file_out, "%02x", pix_filt_o);
    end
  end

endmodule
