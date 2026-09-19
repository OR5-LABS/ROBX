// ============================================================================
// tb_garuda_debug.sv — self-checking RISC-V Debug-Module testbench for the
// Garuda OoO-groundwork core (garuda_core, ROB-based, from-scratch RV32IM).
//
// Garuda exposes a HART-SIDE debug port (haltreq / resumereq / abstract-GPR
// command) that is only present under -DRISCV_DEBUG, so the compliance / SoC
// build is byte-for-byte unaffected. This TB instantiates garuda_core DIRECTLY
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

module tb_garuda_debug;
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
  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [3:0]  dmem_be;

  // retire trace / observability (unused checks, but must be connected)
  logic        rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;
  logic [31:0] sb_busy, sb_ooo, rob_occ, rob_cid;

  // RVFI (must be connected; unused here)
  logic        rvfi_valid; logic [63:0] rvfi_order; logic [31:0] rvfi_insn;
  logic        rvfi_trap, rvfi_halt, rvfi_intr; logic [1:0] rvfi_mode, rvfi_ixl;
  logic [4:0]  rvfi_rs1a, rvfi_rs2a, rvfi_rda;
  logic [31:0] rvfi_rs1v, rvfi_rs2v, rvfi_rdw, rvfi_pcr, rvfi_pcw;
  logic [31:0] rvfi_maddr, rvfi_mrd, rvfi_mwd; logic [3:0] rvfi_mrm, rvfi_mwm;

  // ---- DEBUG port -----------------------------------------------------------
  logic        haltreq, resumereq;
  logic        abs_start, abs_write;
  logic [4:0]  abs_regno;
  logic [31:0] abs_wdata, abs_rdata;
  logic        abs_done, dbg_halted;
  logic [31:0] dpc, dcsr;

  // ---- DUT ------------------------------------------------------------------
  garuda_core #(.RESET_PC(32'h0)) dut (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .sb_busy_mask(sb_busy), .sb_ooo_count(sb_ooo),
    .rob_occupancy(rob_occ), .rob_commit_id(rob_cid),
    .rvfi_valid(rvfi_valid), .rvfi_order(rvfi_order), .rvfi_insn(rvfi_insn),
    .rvfi_trap(rvfi_trap), .rvfi_halt(rvfi_halt), .rvfi_intr(rvfi_intr),
    .rvfi_mode(rvfi_mode), .rvfi_ixl(rvfi_ixl),
    .rvfi_rs1_addr(rvfi_rs1a), .rvfi_rs2_addr(rvfi_rs2a),
    .rvfi_rs1_rdata(rvfi_rs1v), .rvfi_rs2_rdata(rvfi_rs2v),
    .rvfi_rd_addr(rvfi_rda), .rvfi_rd_wdata(rvfi_rdw),
    .rvfi_pc_rdata(rvfi_pcr), .rvfi_pc_wdata(rvfi_pcw),
    .rvfi_mem_addr(rvfi_maddr), .rvfi_mem_rmask(rvfi_mrm),
    .rvfi_mem_wmask(rvfi_mwm), .rvfi_mem_rdata(rvfi_mrd),
    .rvfi_mem_wdata(rvfi_mwd),
    // debug port
    .haltreq(haltreq), .resumereq(resumereq),
    .abs_start(abs_start), .abs_write(abs_write), .abs_regno(abs_regno),
    .abs_wdata(abs_wdata), .abs_rdata(abs_rdata), .abs_done(abs_done),
    .dbg_halted(dbg_halted), .dpc_o(dpc), .dcsr_o(dcsr)
  );

  // ---- imem: combinational word read (drop addr[1:0]) -----------------------
  assign imem_rdata = imem[imem_addr[$clog2(IMEM_WORDS)+1:2]];

  // ---- dmem: combinational read, registered byte-write ----------------------
  wire        in_dram   = (dmem_addr >= DRAM_BASE) &&
                          (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [11:0] dram_idx  = dmem_addr[$clog2(DRAM_WORDS)+1:2]
                          - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire        in_imem   = (dmem_addr < IMEM_WORDS*4);
  wire [11:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];

  assign dmem_rdata = in_dram ? dram[dram_idx]
                    : in_imem ? imem[imem_didx] : 32'h0;

  wire [31:0] cur_w = dram[dram_idx];
  wire [31:0] merged = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_w[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_w[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_w[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_w[7:0]
  };
  always_ff @(posedge clk)
    if (!rst && dmem_we && in_dram) dram[dram_idx] <= merged;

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
