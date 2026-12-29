// tb_robx_halt.sv — halt/resume at random moments while sw/directed/halt_stress.S runs.
// +IMEM=<hex> [+SEED=<n>]. Clocked memories, as in robx_soc.
`timescale 1ns/1ps
module tb_robx_halt;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst = 1'b1;
  wire  [31:0] iae, iao, ra, da, dw; wire dre, dwe; wire [3:0] dbe;
  logic [31:0] ire, iro, dr; logic [31:0] imem [0:8191], dram [0:8191];
  logic hreq = 0, rreq = 0; wire halted;
  always @(posedge clk) begin ire <= imem[iae[14:2]]; iro <= imem[iao[14:2]]; dr <= ra[31] ? dram[ra[14:2]] : imem[ra[14:2]]; end
  integer i, halts = 0, seed = 1; string f;
  always @(posedge clk) if (!rst && dwe) begin
    if (da[31]) begin for (i = 0; i < 4; i = i + 1) if (dbe[i]) dram[da[14:2]][8*i +: 8] <= dw[8*i +: 8]; end
    else if (da == 32'h2000_0000) begin
      if (dw == 32'd1) $display("HALT: PASS (%0d halts)", halts); else $display("HALT: FAIL (code %0d, %0d halts)", dw, halts);
      $finish;
    end
  end
  robx_core dut (.clk, .rst, .imem_addr_e(iae), .imem_addr_o(iao), .imem_rdata_e(ire), .imem_rdata_o(iro), .imem_stall(1'b0), .imem_en(),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0),
    .dmem_raddr(ra), .dmem_re(dre), .dmem_rready(1'b1), .dmem_rsoon(dre), .dmem_rdata(dr),
    .dmem_waddr(da), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_wready(1'b1),
    .retA_valid(), .retA_pc(), .retA_instr(), .retA_rd_we(), .retA_rd(), .retA_val(),
    .retB_valid(), .retB_pc(), .retB_instr(), .retB_rd_we(), .retB_rd(), .retB_val(),
    .sb_busy_mask(), .sb_ooo_count(), .rob_late(), .rob_occupancy(), .rob_commit_id(),
    .haltreq(hreq), .resumereq(rreq), .dbg_halted(halted), .abs_start(1'b0), .abs_write(1'b0), .abs_regno(5'd0), .abs_wdata(32'd0),
    .abs_rdata(), .abs_done(), .dpc_o(), .dcsr_o());
  initial begin
    if (!$value$plusargs("IMEM=%s", f)) begin $display("no +IMEM"); $finish; end
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;          // another pattern of halts
    for (i = 0; i < 8192; i = i + 1) begin imem[i] = 32'h13; dram[i] = 0; end
    $readmemh(f, imem);
    repeat (5) @(negedge clk); rst = 0; repeat (20) @(negedge clk);
    forever begin
      repeat (1 + ($urandom(seed) % 23)) @(negedge clk); seed = seed + 1;
      hreq = 1; do @(negedge clk); while (!halted); hreq = 0;
      halts = halts + 1; repeat (1 + ($urandom(seed) % 7)) @(negedge clk); seed = seed + 1;
      rreq = 1; @(negedge clk); rreq = 0;
    end
  end
  initial begin #2000000; $display("HALT: FAIL (timeout, %0d halts)", halts); $finish; end
endmodule
