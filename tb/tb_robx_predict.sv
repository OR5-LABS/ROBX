// tb_robx_predict.sv - do the tagged predictor tables correct the fetch, and is the result right?
//   +IMEM=programs/build/robx_predict.hex
// The program checks its results (tohost 1). A wrong correction of the halfword buffer, of the
// list of targets or of the fetch address gives a wrong result there. This bench counts the
// corrections of each kind and requires every kind at least once, so that a pass means that
// the correction was used, and enough instructions, so that no wild jump to the end passes:
//   to taken, to not taken; in place of a transfer in the second word of the block; a call and
//   a return undone in the return stack; in the same cycle as a correction by the core.
// In every cycle the halfword buffer and the list of targets must fit together: as many
// halfwords end a predicted transfer as there are targets, and the newest target is the address
// of the block that is fetched after it.
`timescale 1ns/1ps
module tb_robx_predict;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  wire av, bv;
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

  integer cycle = 0, n_ret = 0, branches = 0, wrong = 0;
  integer taken = 0, not_taken = 0, second = 0, un_call = 0, un_ret = 0, with_core = 0;
  integer list_err = 0;
  logic [3:0] flags;
  logic new_tgt;
  always @(posedge clk) new_tgt <= !rst && !dut.u_core.u_fetch.fx && ((dut.u_core.u_fetch.accept && dut.u_core.u_fetch.tkn) || (dut.u_core.u_fetch.ovr && dut.u_core.u_fetch.ov_tk));
  always_comb begin
    flags = 4'd0;
    for (int k = 0; k < 8; k++) if (4'(k) < dut.u_core.u_fetch.hcnt) flags = flags + {3'd0, dut.u_core.u_fetch.hb_m[3'(dut.u_core.u_fetch.hr_p + 3'(k))].tk};
  end
  always @(posedge clk) begin
    if (!rst) begin
      cycle <= cycle + 1;
      if (flags != {1'b0, dut.u_core.u_fetch.tcnt} ||
          (new_tgt && dut.u_core.u_fetch.tl[2'(dut.u_core.u_fetch.tl_w - 2'd1)] != dut.u_core.u_fetch.pc_q)) list_err <= list_err + 1;
      n_ret <= n_ret + int'(av) + int'(bv);
      if (dut.u_core.x0_cf && dut.u_core.x0_p.br)  branches <= branches + 1;
      if (dut.u_core.x0_mis && dut.u_core.x0_p.br) wrong    <= wrong + 1;
      if (dut.u_core.u_fetch.ovr && dut.u_core.u_fetch.rdr) with_core <= with_core + 1;
      if (dut.u_core.u_fetch.ovr && !dut.u_core.u_fetch.fx) begin
        if (dut.u_core.u_fetch.ov_tk) taken <= taken + 1; else not_taken <= not_taken + 1;
        if (dut.u_core.u_fetch.ov_tk && dut.u_core.u_fetch.tkn_q) second <= second + 1;
        if (dut.u_core.u_fetch.un_push) un_call <= un_call + 1;
        if (dut.u_core.u_fetch.un_pop)  un_ret  <= un_ret + 1;
      end
    end
    if (tohost_we) begin
      $display("[TB] tohost=%0d cycles=%0d retired=%0d branches=%0d wrong=%0d", tohost, cycle, n_ret, branches, wrong);
      $display("[TB] corrections: to_taken=%0d to_not_taken=%0d instead_of_second_word=%0d call_undone=%0d return_undone=%0d with_core=%0d list_errors=%0d",
               taken, not_taken, second, un_call, un_ret, with_core, list_err);
      if (tohost == 32'd1 && n_ret > 140000 && taken > 0 && not_taken > 0 && second > 0 && un_call > 0 && un_ret > 0 && with_core > 0 && list_err == 0) $display("[TB] PASS");
      else $display("[TB] FAIL");
      $finish;
    end
    if (cycle > 1000000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
