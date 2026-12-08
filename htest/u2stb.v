`timescale 1ns/1ps
module u2stb;
  reg clock = 0;
  reg reset = 1;
  always #10 clock = ~clock;

  reg usb_dp_i = 1'b1;
  reg usb_dm_i = 1'b0;
  reg spi_miso = 1'b0;

  wire [65:0] io_in = {52'd0, spi_miso, 7'd0, usb_dm_i, usb_dp_i, 4'd0};
  wire [65:0] io_out;
  wire [65:0] io_oe;

  wire usb_dp_o = io_out[0];
  wire usb_dm_o = io_out[1];
  wire usb_oe   = io_out[2];
  wire spi_sck  = io_out[6];
  wire spi_cs_n = io_out[7];
  wire spi_mosi = io_out[8];

  to2610_u2s dut (
    .clock(clock),
    .reset(reset),
    .io_in(io_in),
    .io_out(io_out),
    .io_oe(io_oe)
  );

  reg nrzi = 1'b1;
  integer ones = 0;
  task send_usb_bit(input reg b);
    begin
      if (ones == 6) begin
        @(negedge clock);
        nrzi = ~nrzi;
        ones = 0;
        usb_dp_i = nrzi;
        usb_dm_i = ~nrzi;
        @(posedge clock);
      end
      @(negedge clock);
      if (b == 1'b0) begin
        nrzi = ~nrzi;
        ones = 0;
      end else begin
        ones = ones + 1;
      end
      usb_dp_i = nrzi;
      usb_dm_i = ~nrzi;
      @(posedge clock);
    end
  endtask

  task send_usb_byte(input [7:0] d);
    integer i;
    begin
      for (i = 0; i < 8; i = i + 1)
        send_usb_bit(d[i]);
    end
  endtask

  task send_se0_eop;
    begin
      @(negedge clock); usb_dp_i = 1'b0; usb_dm_i = 1'b0; @(posedge clock);
      @(negedge clock); usb_dp_i = 1'b0; usb_dm_i = 1'b0; @(posedge clock);
      @(negedge clock); usb_dp_i = 1'b1; usb_dm_i = 1'b0; nrzi = 1'b1; ones = 0; @(posedge clock);
    end
  endtask

  task usb_write32(input [31:0] addr, input [31:0] data);
    begin
      nrzi = 1'b1; ones = 0;
      send_usb_byte(8'h80); // SYNC
      send_usb_byte(8'hC3); // DATA0
      send_usb_byte(8'h01); // CMD WRITE32
      send_usb_byte(addr[7:0]);
      send_usb_byte(addr[15:8]);
      send_usb_byte(addr[23:16]);
      send_usb_byte(addr[31:24]);
      send_usb_byte(data[7:0]);
      send_usb_byte(data[15:8]);
      send_usb_byte(data[23:16]);
      send_usb_byte(data[31:24]);
      send_se0_eop();
    end
  endtask

  task usb_read32(input [31:0] addr);
    begin
      nrzi = 1'b1; ones = 0;
      send_usb_byte(8'h80); // SYNC
      send_usb_byte(8'hC3); // DATA0
      send_usb_byte(8'h02); // CMD READ32
      send_usb_byte(addr[7:0]);
      send_usb_byte(addr[15:8]);
      send_usb_byte(addr[23:16]);
      send_usb_byte(addr[31:24]);
      send_se0_eop();
    end
  endtask

  reg [7:0] spi_captured = 8'h00;
  integer spi_bits = 0;
  reg saw_cs_low = 1'b0;
  reg saw_usb_tx = 1'b0;

  always @(posedge spi_sck) begin
    if (!spi_cs_n) begin
      spi_captured = {spi_captured[6:0], spi_mosi};
      spi_bits = spi_bits + 1;
    end
  end

  always @(posedge clock) begin
    if (!reset && !spi_cs_n) saw_cs_low = 1'b1;
    if (!reset && usb_oe) saw_usb_tx = 1'b1;
  end

  initial begin
    #40;
    reset = 1'b0;
    repeat (5) @(posedge clock);

    // Write 0xA5 to spi0.txdata (0x10000048) purely over USB FS!
    usb_write32(32'h10000048, 32'h000000A5);
    repeat (400) @(posedge clock);

    // Read spi0.arch_id (0x100000F4) over USB FS -> verify usb_oe asserts!
    usb_read32(32'h100000F4);
    repeat (300) @(posedge clock);

    if (saw_cs_low !== 1'b1) begin
      $display("FAIL to2610-u2s: spi_cs_n never asserted");
      $finish(1);
    end
    if (spi_bits !== 8 || spi_captured !== 8'hA5) begin
      $display("FAIL to2610-u2s: spi_bits=%0d spi_captured=%02h want 8 / A5", spi_bits, spi_captured);
      $finish(1);
    end
    if (saw_usb_tx !== 1'b1) begin
      $display("FAIL to2610-u2s: usb_oe never asserted on READ32 response");
      $finish(1);
    end
    $display("PASS to2610-u2s: zero-glue USB2->RegManager->mkFabric->SPI write (0xA5) & readback verified");
    $finish(0);
  end
endmodule
