// tb_robx_perf.sv - runs a program to its tohost store and reports cycles, retired
// instructions, wrong predictions and the cycles without dispatch because the reorder buffer was full.
//   +IMEM=programs/build/robx_bench.hex
`timescale 1ns/1ps
module tb_robx_perf;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we; wire av, bv;
  robx_soc dut(.clk, .rst, .tohost, .tohost_we,
    .retA_valid(av), .retA_pc(), .retA_instr(), .retA_rd_we(), .retA_rd(), .retA_val(),
    .retB_valid(bv), .retB_pc(), .retB_instr(), .retB_rd_we(), .retB_rd(), .retB_val());
  string imem_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0, retired = 0, wrong = 0, full = 0;
  always @(posedge clk) begin
    if (!rst) begin
      cycle   <= cycle + 1;
      retired <= retired + int'(av) + int'(bv);
      if (dut.u_core.x0_mis) wrong <= wrong + 1;
      if (dut.u_core.q0v && !dut.u_core.rob1) full <= full + 1;
    end
    if (tohost_we) begin
      $display("[PERF] tohost=0x%08x  cycles=%0d  retired=%0d  wrong_predictions=%0d  rob_full=%0d", tohost, cycle, retired, wrong, full);
      if (tohost == 32'd1) $display("[PERF] PASS");
      else                 $display("[PERF] FAIL code=%0d", tohost);
      $finish;
    end
    if (cycle > 5000000) begin $display("[PERF] TIMEOUT cycles=%0d retired=%0d", cycle, retired); $finish; end
  end
endmodule
