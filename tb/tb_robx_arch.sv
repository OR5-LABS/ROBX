// ============================================================================
// tb_robx_arch.sv — Architectural compliance testbench for ROBX (RV32).
//
//   sim/tb_robx_arch +IMEM=<code.hex> +DRAM=<data.hex> +SIGNATURE=<sig_out> \
//                    +SIG_BEGIN=0x... +SIG_END=0x...
//
// Harvard memory like robx_soc (IMEM at 0x0 = reset PC, DRAM at 0x8000_0000,
// tohost store at 0x2000_0000), but 4 MB IMEM and 1 MB DRAM so the larger
// compliance tests fit. Loads of IMEM through the data port are allowed, stores to IMEM are not.
// The signature region is dumped (one 32-bit word per line) on the tohost write.
// ============================================================================
`timescale 1ns/1ps

module tb_robx_arch;
  import three_sipp_esr_pkg::*;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  localparam int IWORDS = 1048576;               // 4 MB IMEM (jal-01 is ~1.7 MB)
  localparam int WORDS  = 262144;                // 1 MB DRAM
  localparam [31:0] DRAM_BASE = 32'h8000_0000;
  localparam [31:0] TOHOST    = 32'h2000_0000;
  localparam int AW  = $clog2(WORDS);
  localparam int IAW = $clog2(IWORDS);

  logic [31:0] imem [0:IWORDS-1];
  logic [31:0] dram [0:WORDS-1];

  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [3:0]  dmem_be;

  robx_core u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(),
    .retire_rd(), .retire_rd_val(),
    .sb_busy_mask(), .sb_ooo_count(), .rob_occupancy(), .rob_commit_id(),
    .rvfi_valid(), .rvfi_order(), .rvfi_insn(), .rvfi_trap(), .rvfi_halt(),
    .rvfi_intr(), .rvfi_mode(), .rvfi_ixl(), .rvfi_rs1_addr(), .rvfi_rs2_addr(),
    .rvfi_rs1_rdata(), .rvfi_rs2_rdata(), .rvfi_rd_addr(), .rvfi_rd_wdata(),
    .rvfi_pc_rdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(), .rvfi_mem_rmask(),
    .rvfi_mem_wmask(), .rvfi_mem_rdata(), .rvfi_mem_wdata()
  );

  assign imem_rdata = imem[imem_addr[IAW+1:2]];

  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + WORDS*4);
  wire in_imem = (dmem_addr < IWORDS*4);
  wire [AW-1:0] dram_idx = dmem_addr[AW+1:2];   // DRAM_BASE is 1 MB aligned
  wire [IAW-1:0] imem_didx = dmem_addr[IAW+1:2];
  assign dmem_rdata = in_dram ? dram[dram_idx] : in_imem ? imem[imem_didx] : 32'h0;

  wire [31:0] cur = dram[dram_idx];
  wire [31:0] merged = {
    dmem_be[3] ? dmem_wdata[31:24] : cur[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur[7:0]
  };

  logic        tohost_we;
  logic [31:0] tohost_val;

  always_ff @(posedge clk) begin
    tohost_we <= 1'b0;
    if (dmem_we) begin
      if (in_dram) dram[dram_idx] <= merged;
      else if (dmem_addr == TOHOST) begin
        tohost_val <= dmem_wdata;
        tohost_we  <= 1'b1;
      end
    end
  end

  string imem_file, dram_file, sig_file;
  integer sig_begin = 0, sig_end = 0;
  integer sig_fd;
  integer i, cycle = 0;
  integer max_cycles = 2000000;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file) || !$value$plusargs("DRAM=%s", dram_file)) begin
      $display("FATAL: +IMEM=<file> and +DRAM=<file> are required");
      $finish;
    end
    if ($value$plusargs("MAXCYCLES=%d", max_cycles)) ;
    for (i = 0; i < IWORDS; i = i + 1) imem[i] = 32'h0000_0013;
    for (i = 0; i < WORDS; i = i + 1)  dram[i] = 32'h0;
    $readmemh(imem_file, imem);
    $readmemh(dram_file, dram);
    rst = 1'b1;
    repeat (4) @(posedge clk);
    rst = 1'b0;
  end

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;

    if (tohost_we) begin
      if ($value$plusargs("SIGNATURE=%s", sig_file) &&
          $value$plusargs("SIG_BEGIN=0x%x", sig_begin) &&
          $value$plusargs("SIG_END=0x%x", sig_end)) begin
        sig_fd = $fopen(sig_file, "w");
        if (sig_fd) begin
          for (integer a = sig_begin; a < sig_end; a = a + 4)
            $fdisplay(sig_fd, "%08x", dram[(a - DRAM_BASE) >> 2]);
          $fclose(sig_fd);
        end else begin
          $display("ERROR: could not open signature file: %s", sig_file);
        end
      end
      if (tohost_val == 32'd1) $display("RESULT: PASS");
      else                     $display("RESULT: FAIL code=%0d", tohost_val);
      $finish;
    end

    if (cycle > max_cycles) begin
      $display("RESULT: FAIL timeout");
      $finish;
    end
  end
endmodule
