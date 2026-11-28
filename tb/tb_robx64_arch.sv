// ============================================================================
// tb_robx64_arch.sv — Architectural compliance testbench for ROBX (RV64).
//
//   sim/tb_robx64_arch +IMEM=<code.hex> +DRAM=<data.hex> +SIGNATURE=<sig_out> \
//                      +SIG_BEGIN=0x... +SIG_END=0x...
//
// Harvard memory like robx64_soc: 32-bit-word IMEM at 0x0 (reset PC), 64-bit-word
// DRAM at 0x4000_0000 (see target/robx64/link.ld), tohost store at 0x2000_0000.
// 4 MB IMEM and 1 MB DRAM so the larger compliance tests fit. The signature region is dumped
// as 32-bit words, low word first, which is the format of the rv64i_m reference
// files.
// ============================================================================
`timescale 1ns/1ps

module tb_robx64_arch;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  localparam int IWORDS  = 1048576;              // 4 MB of instructions
  localparam int DDWORDS = 131072;               // 1 MB of data
  localparam [63:0] DRAM_BASE = 64'h4000_0000;
  localparam [63:0] TOHOST    = 64'h2000_0000;
  localparam int IAW = $clog2(IWORDS);
  localparam int DAW = $clog2(DDWORDS);

  logic [31:0] imem [0:IWORDS-1];
  logic [63:0] dram [0:DDWORDS-1];

  logic [63:0] imem_addr;
  logic [31:0] imem_rdata;
  logic [63:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [7:0]  dmem_be;

  robx64_core #(.XLEN(64)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(),
    .retire_rd(), .retire_rd_val(),
    .sb_busy_mask(), .sb_ooo_count()
  );

  assign imem_rdata = imem[imem_addr[IAW+1:2]];

  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DDWORDS*8);
  wire [DAW-1:0] dram_idx = dmem_addr[DAW+2:3];  // DRAM_BASE is 1 MB aligned
  assign dmem_rdata = in_dram ? dram[dram_idx] : 64'h0;

  wire [63:0] cur = dram[dram_idx];
  logic [63:0] merged;
  always_comb
    for (int b = 0; b < 8; b++)
      merged[b*8 +: 8] = dmem_be[b] ? dmem_wdata[b*8 +: 8] : cur[b*8 +: 8];

  logic        tohost_we;
  logic [63:0] tohost_val;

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
  logic [63:0] dw;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file) || !$value$plusargs("DRAM=%s", dram_file)) begin
      $display("FATAL: +IMEM=<file> and +DRAM=<file> are required");
      $finish;
    end
    if ($value$plusargs("MAXCYCLES=%d", max_cycles)) ;
    for (i = 0; i < IWORDS; i = i + 1)  imem[i] = 32'h0000_0013;
    for (i = 0; i < DDWORDS; i = i + 1) dram[i] = 64'h0;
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
          for (integer a = sig_begin; a < sig_end; a = a + 4) begin
            dw = dram[(a - 32'h4000_0000) >> 3];
            $fdisplay(sig_fd, "%08x", a[2] ? dw[63:32] : dw[31:0]);
          end
          $fclose(sig_fd);
        end else begin
          $display("ERROR: could not open signature file: %s", sig_file);
        end
      end
      if (tohost_val[31:0] == 32'd1) $display("RESULT: PASS");
      else                           $display("RESULT: FAIL code=%0d", tohost_val[31:0]);
      $finish;
    end

    if (cycle > max_cycles) begin
      $display("RESULT: FAIL timeout");
      $finish;
    end
  end
endmodule
