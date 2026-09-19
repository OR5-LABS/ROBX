// tb_garuda_rob.sv — directed testbench for the Garuda REORDER BUFFER.
//   vvp sim/tb_garuda_rob +IMEM=programs/build/garuda_rob.hex
//
// Proves, from OUTSIDE the core, three things the ROB provides:
//   (1) OUT-OF-ORDER COMPLETION: a younger single-cycle op fills its ROB entry
//       (becomes `done`) BEFORE an older div — we watch rob_done[] via the
//       core's live SBLATE-style waiting count / occupancy.
//   (2) IN-ORDER COMMIT: the retire trace (one commit per cycle from the ROB
//       head) is in strict PROGRAM ORDER. We watch retire_pc and verify that an
//       older div's PC RETIRES BEFORE the younger ops that overtook it in
//       execution — i.e. commit order != completion order.
//   (3) PRECISE TRAP: when the ecall commits, the younger already-completed
//       store to the marker is FLUSHED and never reaches memory.
//
// tohost == 1 (program self-check PASS) AND the external commit-order / precise
// -trap observations must all hold -> [TB] PASS.
`timescale 1ns/1ps
module tb_garuda_rob;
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

  // ---- OoO-completion evidence: peek the ROB done-but-waiting count ---------
  // The core computes `late_waiters` = # of ROB entries that are DONE while an
  // OLDER entry is NOT done. Any cycle this is > 0 is direct evidence that a
  // younger op COMPLETED while an older op (the div) is still in flight, yet has
  // NOT committed (held by in-order commit). Track the max seen.
  integer max_late = 0;
  integer max_occ  = 0;
  always @(posedge clk) if (!rst) begin
    if (dut.u_core.late_waiters  > max_late) max_late <= dut.u_core.late_waiters;
    if (dut.u_core.rob_occupancy > max_occ ) max_occ  <= dut.u_core.rob_occupancy;
  end

  // ---- IN-ORDER-COMMIT evidence: record the retire trace, verify program
  //      order at the specific out-of-order-completion window. We capture the
  //      commit sequence and confirm that the div (identified by its funct7=1
  //      OP-encoding) retires and that the fast ops that overtook it in
  //      EXECUTION retire AFTER it in COMMIT.  We do this generally by checking
  //      that commit_id is strictly increasing by 1 on every retire (no gaps,
  //      no reordering of the head), which is the definition of in-order commit.
  integer prev_cid = -1;
  integer inorder_ok = 1;
  integer n_retire = 0;
  // A DIV committed and, on the SAME/earlier window, younger ops had completed.
  integer saw_div_commit = 0;
  integer div_commit_cid = -1;
  integer overtaker_after_div = 0;

  // Track the retire_pc of the div and of the ops that overtook it in EXECUTION
  // (the 9 addi at 0x48..0x68) to prove commit order == program order != the
  // out-of-order COMPLETION order.
  integer div_retire_pc      = -1;   // PC 0x44
  integer first_overtaker_pc = -1;   // first of the 9 addi to retire (0x48)
  always @(posedge clk) if (!rst && rv) begin
    n_retire <= n_retire + 1;
    // commit_id must advance by exactly 1 on every NON-TRAP retire (strict
    // in-order commit). A trap retire (flush) legitimately does not bump the
    // normal commit id, so exempt exactly that cycle.
    if (prev_cid >= 0 && !dut.u_core.flush &&
        dut.u_core.rob_commit_id != prev_cid + 1)
      inorder_ok <= 0;
    if (!dut.u_core.flush) prev_cid <= dut.u_core.rob_commit_id;
    // record div (pc 0x44) and first overtaker (pc 0x48) retire times
    if (rpc == 32'h44 && div_retire_pc < 0)      div_retire_pc      <= n_retire;
    if (rpc == 32'h48 && first_overtaker_pc < 0) first_overtaker_pc <= n_retire;
    if (rins[6:0] == 7'b0110011 && rins[31:25] == 7'b0000001 && rins[14:12] >= 3'b100)
      saw_div_commit <= 1;
  end

  // ---- PRECISE-TRAP evidence: watch for the trap flush, record how many
  //      YOUNGER already-executed entries were flushed, and confirm the marker
  //      memory (0x80000100) is NOT the squashed 0xDEADBEEF at PASS time. -----
  integer saw_trap = 0;
  integer trap_flushed = 0;
  always @(posedge clk) if (!rst) begin
    if (dut.u_core.flush) begin
      saw_trap <= 1;
      // # YOUNGER entries flushed = occupancy-1 (the trapping head is oldest).
      // > 0 proves younger ALREADY-EXECUTED ops were in the ROB and discarded —
      // a PRECISE exception w.r.t. out-of-order completion.
      trap_flushed <= (dut.u_core.rob_count >= 1) ? (dut.u_core.rob_count - 1) : 0;
      // read the head PC/instr COMBINATIONALLY (trap_epc_r/cause register on
      // THIS same edge, so sample the head directly for the log).
      $display("[TB] PRECISE TRAP at cycle %0d: epc(head_pc)=0x%08x instr=0x%08x (ecall) younger_flushed=%0d",
               cycle, dut.u_core.head_pc, dut.u_core.head_instr,
               (dut.u_core.rob_count >= 1) ? (dut.u_core.rob_count - 1) : 0);
    end
  end

  integer cycle = 0;
  // DRAM index for the marker word @0x80000100 (DRAM base 0x80000000)
  localparam integer MARKER_IDX = 32'h100 >> 2;

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%08x at cycle %0d", tohost, cycle);
      $display("[TB]   OoO-completion  : max done-but-waiting (SBLATE) = %0d, max ROB occ = %0d",
               max_late, max_occ);
      $display("[TB]   in-order commit : retires=%0d strict_inorder=%0d ooo_completions=%0d",
               n_retire, inorder_ok, dut.u_core.sb_ooo_count);
      $display("[TB]   commit-vs-exec  : div(pc0x44) retired as retire#%0d, first overtaker(pc0x48) as retire#%0d",
               div_retire_pc, first_overtaker_pc);
      $display("[TB]   precise trap    : seen=%0d younger_flushed=%0d marker[0x80000100]=0x%08x (squashed 0xDEADBEEF must be absent)",
               saw_trap, trap_flushed, dut.dram[MARKER_IDX]);
      if (tohost == 32'd1 &&
          max_late   >  0     &&        // younger ops completed & waited (OoO exec)
          inorder_ok == 1     &&        // commit strictly in program order
          dut.u_core.sb_ooo_count > 0 &&// at least one OoO completion recorded
          div_retire_pc >= 0 && first_overtaker_pc >= 0 &&
          div_retire_pc <  first_overtaker_pc &&  // div COMMITS before the ops
          saw_trap   == 1     &&        //   that overtook it in EXECUTION
          trap_flushed > 0    &&        // younger already-executed ops FLUSHED
          dut.dram[MARKER_IDX] == 32'hAAAAAAAA) // squashed store never committed
        $display("[TB] PASS");
      else if (tohost == 32'd1)
        $display("[TB] FAIL (PASS code but ROB evidence incomplete: late=%0d inorder=%0d ooo=%0d divR#=%0d ovR#=%0d trap=%0d flushed=%0d marker=0x%08x)",
                 max_late, inorder_ok, dut.u_core.sb_ooo_count,
                 div_retire_pc, first_overtaker_pc, saw_trap, trap_flushed, dut.dram[MARKER_IDX]);
      else
        $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > 40000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
