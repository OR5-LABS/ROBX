// tb_garuda64.sv — RV64 smoke testbench for the Garuda64 SoC.
//   vvp sim/tb_garuda64 +IMEM=programs/build/garuda64_smoke.hex
// tohost == 1 -> PASS (checked value), any other value -> FAIL (code = failing
// test id).
`timescale 1ns/1ps
module tb_garuda64;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [63:0] tohost; logic tohost_we;
  logic rv; logic [63:0] rpc, rval; logic [31:0] rins; logic rwe; logic [4:0] rrd;

  garuda64_soc #(.XLEN(64)) dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 64'h0; end
    $display("[TB] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
    $display("[TB] Reset released");
  end

  logic [31:0] max_busy = 0;
  always @(posedge clk) if (!rst) begin
    if (dut.sb_busy_mask != 0) max_busy <= dut.sb_busy_mask;
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%016x at cycle %0d", tohost, cycle);
      $display("[TB] scoreboard: max busy mask seen = 0x%08x, OoO retires = %0d",
               max_busy, dut.sb_ooo_count);
      if (tohost == 64'd1)
        $display("[TB] PASS");
      else
        $display("[TB] FAIL (failing test id = %0d)", tohost);
      $finish;
    end
    if (cycle > 40000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
