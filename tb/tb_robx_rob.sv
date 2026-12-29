// tb_robx_rob.sv - directed testbench for the reorder buffer of ROBX.
//   +IMEM=programs/build/robx_rob.hex
// The program checks itself (tohost 1). From outside, this bench also requires:
//   (1) instructions finished while an older one was unfinished (rob_late, sb_ooo_count);
//   (2) every instruction retired in program order: each pc follows the one before it, or a
//       control transfer or trap lies between, and the first divide retired before the
//       instructions that finished ahead of it;
//   (3) a wrong prediction threw away instructions that had already finished;
//   (4) the store on the wrong path and the one behind the trap never reached memory.
`timescale 1ns/1ps
module tb_robx_rob;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  wire av, bv; wire [31:0] apc, bpc, ain, bin;
  robx_soc dut(.clk, .rst, .tohost, .tohost_we,
    .retA_valid(av), .retA_pc(apc), .retA_instr(ain), .retA_rd_we(), .retA_rd(), .retA_val(),
    .retB_valid(bv), .retB_pc(bpc), .retB_instr(bin), .retB_rd_we(), .retB_rd(), .retB_val());

  string imem_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0, n_ret = 0, max_late = 0, max_occ = 0, order_err = 0, thrown = 0, div_at = -1, next_at = -1, marker_err = 0;
  logic [31:0] ppc, pin, div_pc; logic have = 1'b0;
  function automatic logic is_div(input logic [31:0] x); is_div = (x[6:0] == 7'h33) && (x[31:25] == 7'd1) && x[14]; endfunction
  task automatic seen(input logic [31:0] pc, input logic [31:0] in);
    // branches, jumps and system instructions may continue elsewhere
    if (have && pin[6:4] != 3'b110 && pin[6:0] != 7'h73 && pc != ppc + 32'd4) order_err = order_err + 1;
    if (div_at < 0 && is_div(in)) begin div_at = n_ret; div_pc = pc; end
    else if (div_at >= 0 && next_at < 0 && pc == div_pc + 32'd4) next_at = n_ret;
    ppc = pc; pin = in; have = 1'b1; n_ret = n_ret + 1;
  endtask
  always @(posedge clk) begin
    if (!rst) begin
      cycle <= cycle + 1;
      if (av) seen(apc, ain);
      if (bv) seen(bpc, bin);
      if (dut.u_core.rob_late > max_late)      max_late = dut.u_core.rob_late;
      if (dut.u_core.rob_occupancy > max_occ)  max_occ = dut.u_core.rob_occupancy;
      if (dut.u_core.flush_d) thrown = thrown + $countones(dut.u_core.vld & dut.u_core.done) - 1 - int'(dut.u_core.cmB);
      if (dut.dram[64] == 32'hDEAD_BEEF) marker_err = marker_err + 1;
    end
    if (tohost_we) begin
      $display("[TB] tohost=%0d cycles=%0d retired=%0d order_errors=%0d most_waiting=%0d most_in_flight=%0d out_of_order=%0d thrown_away=%0d divide=#%0d next=#%0d marker_errors=%0d",
               tohost, cycle, n_ret, order_err, max_late, max_occ, dut.u_core.sb_ooo_count, thrown, div_at, next_at, marker_err);
      if (tohost == 32'd1 && order_err == 0 && max_late >= 9 && dut.u_core.sb_ooo_count > 0 && thrown > 0 &&
          div_at >= 0 && next_at == div_at + 1 && marker_err == 0 && dut.dram[64] == 32'hAAAA_AAAA) $display("[TB] PASS");
      else $display("[TB] FAIL");
      $finish;
    end
    if (cycle > 40000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
