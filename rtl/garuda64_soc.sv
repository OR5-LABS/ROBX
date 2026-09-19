// ============================================================================
// garuda64_soc.sv — RV64 SoC wrapper for garuda64_core.
//
// Instruction memory: 32-bit instruction words, byte-addressed (word index =
// addr[.. :2]).  Data memory: 64-bit-word DRAM with an 8-bit byte-enable, so
// naturally-aligned LD/SD are a single beat. tohost @ 0x2000_0000.
//
// Address map:  IMEM @0 · tohost @0x2000_0000 · DRAM @0x8000_0000.
// ============================================================================
module garuda64_soc #(
  parameter int unsigned XLEN        = 64,
  parameter int unsigned IMEM_WORDS  = 8192,   // 32-bit instruction words
  parameter int unsigned DRAM_DWORDS = 8192,   // 64-bit data words
  parameter logic [63:0] TOHOST_ADDR = 64'h2000_0000,
  parameter logic [63:0] DRAM_BASE   = 64'h8000_0000
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [31:0]       retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val
);
  logic [31:0]     imem [0:IMEM_WORDS-1];    // instruction words
  logic [XLEN-1:0] dram [0:DRAM_DWORDS-1];   // 64-bit data words

  logic [XLEN-1:0] imem_addr;
  logic [31:0]     imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            dmem_re, dmem_we;
  logic [7:0]      dmem_be;

  logic [31:0] sb_busy_mask, sb_ooo_count;
  garuda64_core #(.XLEN(XLEN)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val),
    .sb_busy_mask(sb_busy_mask), .sb_ooo_count(sb_ooo_count)
  );

  // ---- instruction fetch (32-bit word) -------------------------------------
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  assign imem_rdata = imem[imem_idx];

  // ---- data memory decode (64-bit words) -----------------------------------
  wire in_dram = (dmem_addr >= DRAM_BASE) &&
                 (dmem_addr < DRAM_BASE + DRAM_DWORDS*8);
  wire [$clog2(DRAM_DWORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_DWORDS)+2:3] - DRAM_BASE[$clog2(DRAM_DWORDS)+2:3];

  assign dmem_rdata = in_dram ? dram[dram_idx] : '0;

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  // per-byte merge of the 64-bit store word under the byte-enable
  wire [XLEN-1:0] cur = dram[dram_idx];
  logic [XLEN-1:0] merged;
  integer bi;
  always_comb begin
    for (bi = 0; bi < 8; bi = bi + 1)
      merged[bi*8 +: 8] = dmem_be[bi] ? dmem_wdata[bi*8 +: 8] : cur[bi*8 +: 8];
  end

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      // nothing to reset in memory
    end else begin
      if (dmem_we) begin
        if (in_dram) dram[dram_idx] <= merged;
        else if (dmem_addr == TOHOST_ADDR) begin
          tohost_r <= dmem_wdata; tohost_we_r <= 1'b1;
        end
      end
    end
  end
endmodule
