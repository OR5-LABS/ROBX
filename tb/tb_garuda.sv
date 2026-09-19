// tb_garuda.sv — smoke testbench for the Garuda OoO-class SoC.
//   vvp sim/tb_garuda +IMEM=programs/build/garuda_smoke.hex
// tohost == 1 -> PASS, else FAIL.
`timescale 1ns/1ps
module tb_garuda;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  garuda_soc dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[TB] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
    $display("[TB] Reset released");
  end

  // Peek the DISTINCT core's scoreboard directly (proves the OoO groundwork is
  // real, not just program-visible): track the max register-busy mask seen and
  // the final out-of-order retire count reported by the core.
  logic [31:0] max_busy = 0;
  always @(posedge clk) if (!rst) begin
    if (dut.sb_busy_mask != 0) max_busy <= dut.sb_busy_mask;
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%08x at cycle %0d", tohost, cycle);
      $display("[TB] scoreboard: max busy mask seen = 0x%08x, OoO retires = %0d",
               max_busy, dut.sb_ooo_count);
      if (tohost == 32'd1 && dut.sb_ooo_count != 0 && max_busy != 0)
        $display("[TB] PASS");
      else if (tohost == 32'd1)
        $display("[TB] FAIL (PASS code but scoreboard inactive: busy=0x%08x ooo=%0d)",
                 max_busy, dut.sb_ooo_count);
      else
        $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > 20000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
