// tb_garuda_perf.sv — cycle-counting + control-flow-stall instrumentation TB
// for the Garuda OoO core. Runs a program to a tohost store and reports:
//   * total cycles to completion
//   * retired instruction count (from RVFI/retire trace)
//   * cycles the FRONT-END stalled while the current instruction is a
//     control-flow op (branch/jal/jalr) whose issue is blocked (opportunity a
//     branch predictor could recover).
//   vvp sim/tb_garuda_perf +IMEM=programs/build/garuda_bench.hex
`timescale 1ns/1ps
module tb_garuda_perf;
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
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0;
  integer retired = 0;
  integer cf_stall = 0;   // cycles front-end held on a control-flow instr
  integer cf_seen  = 0;   // cycles the current instr is control-flow
  integer mdu_busy_c = 0; // cycles the MDU is busy (utilization)
  integer rob_full_c = 0; // cycles issue blocked by a full ROB

  // Peek core internals for instrumentation.
  wire is_cf   = dut.u_core.is_branch | dut.u_core.is_jal | dut.u_core.is_jalr;
  wire held    = dut.u_core.hold_front;

  always @(posedge clk) begin
    if (!rst) begin
      cycle <= cycle + 1;
      if (rv) retired <= retired + 1;
      if (is_cf) begin
        cf_seen <= cf_seen + 1;
        if (held) cf_stall <= cf_stall + 1;
      end
      if (dut.u_core.mdu_busy) mdu_busy_c <= mdu_busy_c + 1;
      if (dut.u_core.rob_structural) rob_full_c <= rob_full_c + 1;
    end
    if (tohost_we) begin
      $display("[PERF] tohost=0x%08x  cycles=%0d  retired=%0d  cf_cycles=%0d  cf_stall_cycles=%0d  mdu_busy=%0d  rob_full=%0d",
               tohost, cycle, retired, cf_seen, cf_stall, mdu_busy_c, rob_full_c);
      if (tohost == 32'd1) $display("[PERF] PASS");
      else                 $display("[PERF] FAIL code=%0d", tohost);
      $finish;
    end
    if (cycle > 5000000) begin $display("[PERF] TIMEOUT cycles=%0d retired=%0d", cycle, retired); $finish; end
  end
endmodule
