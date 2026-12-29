// ============================================================================
// tb_robx_debug.sv — self-checking RISC-V Debug-Module testbench for the
// out-of-order core robx_core.
//
// ROBX exposes a HART-SIDE debug port (haltreq / resumereq / abstract-GPR
// command) that is only present under -DRISCV_DEBUG, so the compliance / SoC
// build is byte-for-byte unaffected. This TB instantiates robx_core DIRECTLY
// with a small imem/dmem model and drives that debug port:
//
//   1. Run a counter loop (x1++ ; store x1 -> DRAM ; loop) for a while.
//   2. Assert haltreq -> confirm the hart HALTS (dbg_halted), ROB drained,
//      and dpc is a SANE address inside the loop (0x04..0x0C).
//   3. Abstract READ x1 -> confirm it is the non-zero counter the program built.
//   4. Abstract WRITE a fresh value into x1.
//   5. Read x1 back -> confirm the write took effect (register readback).
//   6. Resume -> the running loop stores x1 to DRAM. Confirm the DRAM value now
//      reflects the DEBUG-WRITTEN counter (it advanced FROM the written base),
//      proving the debug write is architecturally in effect after resume.
//   7. NEGATIVE CONTROL: re-check the readback against a deliberately WRONG
//      expectation -> the check FAILS (proving the check is load-bearing), then
//      against the correct value -> PASS.
//
// Reports DEBUG: PASS / DEBUG: FAIL(...).  Build with run_debug.sh.
// ============================================================================
`timescale 1ns/1ps

module tb_robx_debug;
  localparam int XLEN = 32;

  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;

  // ---- memory model ---------------------------------------------------------
  localparam int IMEM_WORDS = 4096;
  localparam int DRAM_WORDS  = 4096;
  logic [31:0] imem [0:IMEM_WORDS-1];
  logic [31:0] dram [0:DRAM_WORDS-1];
  localparam logic [31:0] DRAM_BASE = 32'h8000_0000;

  // ---- core <-> memory wires ------------------------------------------------
  wire  [31:0] iae, iao, ra, da, dw; wire dre, dwe; wire [3:0] dbe;
  logic [31:0] ire, iro, dr;
  wire  [31:0] rob_occ;

  // ---- DEBUG port -----------------------------------------------------------
  logic        haltreq, resumereq;
  logic        abs_start, abs_write;
  logic [4:0]  abs_regno;
  logic [31:0] abs_wdata, abs_rdata;
  logic        abs_done, dbg_halted;
  logic [31:0] dpc, dcsr;

  // ---- DUT ------------------------------------------------------------------
  robx_core #(.RESET_PC(32'h0)) dut (.clk, .rst,
    .imem_addr_e(iae), .imem_addr_o(iao), .imem_rdata_e(ire), .imem_rdata_o(iro), .imem_stall(1'b0), .imem_en(),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0),
    .dmem_raddr(ra), .dmem_re(dre), .dmem_rready(1'b1), .dmem_rsoon(dre), .dmem_rdata(dr),
    .dmem_waddr(da), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_wready(1'b1),
    .retA_valid(), .retA_pc(), .retA_instr(), .retA_rd_we(), .retA_rd(), .retA_val(),
    .retB_valid(), .retB_pc(), .retB_instr(), .retB_rd_we(), .retB_rd(), .retB_val(),
    .sb_busy_mask(), .sb_ooo_count(), .rob_late(), .rob_occupancy(rob_occ), .rob_commit_id(),
    .haltreq, .resumereq, .abs_start, .abs_write, .abs_regno, .abs_wdata, .abs_rdata, .abs_done,
    .dbg_halted, .dpc_o(dpc), .dcsr_o(dcsr));

  // ---- clocked memories: data one cycle after the address --------------------
  wire [11:0] dram_idx = da[13:2];
  always_ff @(posedge clk) begin
    ire <= imem[iae[13:2]]; iro <= imem[iao[13:2]];
    dr  <= ra[31] ? dram[ra[13:2]] : imem[ra[13:2]];
    if (!rst && dwe && da[31]) for (int b = 0; b < 4; b++) if (dbe[b]) dram[dram_idx][8*b +: 8] <= dw[8*b +: 8];
  end

  // ==========================================================================
  // Test sequence
  // ==========================================================================
  integer i, errors = 0;
  reg [31:0] x1_halt, x1_after, dram_val;
  localparam logic [31:0] NEWX1 = 32'h0000_1000;   // debug-written base value

  task automatic step(input int n); begin
    for (i = 0; i < n; i = i + 1) @(posedge clk);
  end endtask

  // one abstract command (start pulse), returns after abs_done
  task automatic abs_cmd(input bit wr, input [4:0] rno, input [31:0] wd,
                         output [31:0] rd);
    begin
      @(negedge clk);
      abs_regno = rno; abs_wdata = wd; abs_write = wr; abs_start = 1'b1;
      @(posedge clk);              // command sampled this edge
      @(negedge clk); abs_start = 1'b0;
      // abs_done pulses the cycle after start; abs_rdata holds the read value.
      @(posedge clk);
      rd = abs_rdata;
    end
  endtask

  task automatic chk(input [255:0] nm, input [31:0] got, input [31:0] exp);
    begin
      if (got !== exp) begin
        $display("[DBG] FAIL %0s: got %08x exp %08x", nm, got, exp);
        errors = errors + 1;
      end else $display("[DBG] ok   %0s = %08x", nm, got);
    end
  endtask

  initial begin
    // ---- program: counter loop that stores x1 to DRAM every iteration ------
    for (i = 0; i < IMEM_WORDS; i = i + 1) imem[i] = 32'h0000_0013; // nop
    for (i = 0; i < DRAM_WORDS;  i = i + 1) dram[i] = 32'h0;
    imem[0] = 32'h8000_0337;   // lui  x6, 0x80000     (x6 = DRAM base)
    imem[1] = 32'h0010_8093;   // addi x1, x1, 1       (loop: x1++)
    imem[2] = 32'h0013_2023;   // sw   x1, 0(x6)        mem[0x80000000]=x1
    imem[3] = 32'hff9f_f06f;   // jal  x0, -8           back to imem[1]

    haltreq = 0; resumereq = 0; abs_start = 0; abs_write = 0;
    abs_regno = 0; abs_wdata = 0;

    rst = 1'b1; step(6); rst = 1'b0;

    // let the loop run and build up a counter in x1
    step(60);

    // ---------------- 2. HALT ------------------------------------------------
    @(negedge clk); haltreq = 1'b1;
    // wait for halt (drain to ROB-empty then enter Debug Mode)
    for (i = 0; i < 40; i = i + 1) begin @(posedge clk); if (dbg_halted) i = 40; end
    @(negedge clk); haltreq = 1'b0;
    if (!dbg_halted) begin
      $display("[DBG] FAIL: hart did not halt"); errors = errors + 1;
    end else $display("[DBG] ok   hart halted (dcsr=%08x, cause=%0d)",
                      dcsr, dcsr[8:6]);

    // dpc must be a sane address inside the loop body (0x04..0x0C)
    if (dpc >= 32'h4 && dpc <= 32'hC)
      $display("[DBG] ok   dpc = %08x (inside loop)", dpc);
    else begin
      $display("[DBG] FAIL: dpc=%08x out of loop range", dpc);
      errors = errors + 1;
    end
    chk("dcsr.cause(haltreq)", dcsr[8:6], 3'd3);

    // confirm ROB actually drained (occupancy 0 while halted)
    chk("rob drained", rob_occ, 32'd0);

    // ---------------- 3. abstract READ x1 -----------------------------------
    abs_cmd(1'b0, 5'd1, 32'd0, x1_halt);
    if (x1_halt == 32'd0) begin
      $display("[DBG] FAIL: x1 read as 0 (loop should have incremented it)");
      errors = errors + 1;
    end else $display("[DBG] ok   x1 (at halt) = %0d", x1_halt);

    // ---------------- 4. abstract WRITE x1 = NEWX1 --------------------------
    abs_cmd(1'b1, 5'd1, NEWX1, dram_val /*unused*/);

    // ---------------- 5. read x1 back, confirm the write landed -------------
    abs_cmd(1'b0, 5'd1, 32'd0, x1_after);
    // NEGATIVE CONTROL: check against a WRONG expectation first -> must FAIL.
    begin
      integer pre_err; pre_err = errors;
      $display("[DBG] --- negative control (expect a FAIL line next) ---");
      chk("neg-ctrl readback(BAD exp)", x1_after, NEWX1 + 32'd1);
      if (errors == pre_err) begin
        $display("[DBG] FAIL: negative control did NOT trip (check not load-bearing)");
        errors = errors + 1;   // the check failed to catch a wrong value
      end else begin
        $display("[DBG] ok   negative control tripped as expected; restoring");
        errors = errors - 1;   // undo the intcentional neg-ctrl failure
      end
      $display("[DBG] --- end negative control ---");
    end
    // real check: the readback equals exactly what we wrote.
    chk("x1 readback == written", x1_after, NEWX1);

    // ---------------- 6. RESUME, confirm debug write is in effect -----------
    // Clear DRAM cell so the post-resume store is unambiguous.
    dram[0] = 32'hDEAD_DEAD;
    @(negedge clk); resumereq = 1'b1; @(posedge clk);
    @(negedge clk); resumereq = 1'b0;
    if (dbg_halted) begin
      $display("[DBG] FAIL: hart still halted after resume"); errors = errors + 1;
    end else $display("[DBG] ok   hart resumed");

    // let the loop run a few iterations; it stores x1 to mem[0x80000000].
    step(40);
    dram_val = dram[0];
    // After resume the counter continues FROM the debug-written base NEWX1, so
    // the stored value must be > NEWX1 (advanced) and well above the old halt
    // value + small margin — i.e. it reflects the debug write, not the old x1.
    if (dram_val > NEWX1 && dram_val <= NEWX1 + 32'd60) begin
      $display("[DBG] ok   DRAM store reflects debug-written x1: %08x (base %08x)",
               dram_val, NEWX1);
    end else begin
      $display("[DBG] FAIL: DRAM store = %08x does not reflect debug write (base %08x)",
               dram_val, NEWX1);
      errors = errors + 1;
    end

    if (errors == 0) $display("DEBUG: PASS");
    else             $display("DEBUG: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin #500000; $display("DEBUG: FAIL (timeout)"); $finish; end
endmodule
