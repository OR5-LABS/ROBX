// formal/robx_formal.sv — Formal SVA verification harness for ROBX RV32IM OoO core
`default_nettype none

module robx_formal (
  input  logic        clk,
  input  logic        rst,
  input  logic [31:0] imem_rdata,
  input  logic [31:0] dmem_rdata
);

  logic [31:0] imem_addr;
  logic [31:0] dmem_addr;
  logic        dmem_re;
  logic        dmem_we;
  logic [3:0]  dmem_be;
  logic [31:0] dmem_wdata;

  logic        retire_valid;
  logic [31:0] retire_pc;
  logic [31:0] retire_instr;
  logic        retire_rd_we;
  logic [4:0]  retire_rd;
  logic [31:0] retire_rd_val;

  logic [31:0] sb_busy_mask;
  logic [31:0] sb_ooo_count;
  logic [31:0] rob_occupancy;
  logic [31:0] rob_commit_id;

  logic        rvfi_valid;
  logic [63:0] rvfi_order;
  logic [31:0] rvfi_insn;
  logic        rvfi_trap;
  logic        rvfi_halt;
  logic        rvfi_intr;
  logic [1:0]  rvfi_mode;
  logic [1:0]  rvfi_ixl;
  logic [4:0]  rvfi_rs1_addr;
  logic [4:0]  rvfi_rs2_addr;
  logic [31:0] rvfi_rs1_rdata;
  logic [31:0] rvfi_rs2_rdata;
  logic [4:0]  rvfi_rd_addr;
  logic [31:0] rvfi_rd_wdata;
  logic [31:0] rvfi_pc_rdata;
  logic [31:0] rvfi_pc_wdata;
  logic [31:0] rvfi_mem_addr;
  logic [3:0]  rvfi_mem_rmask;
  logic [3:0]  rvfi_mem_wmask;
  logic [31:0] rvfi_mem_rdata;
  logic [31:0] rvfi_mem_wdata;

  robx_core #(
    .RESET_PC(32'h0000_0000),
    .ROB_N(16)
  ) dut (
    .clk          (clk),
    .rst          (rst),
    .imem_addr    (imem_addr),
    .imem_rdata   (imem_rdata),
    .dmem_addr    (dmem_addr),
    .dmem_re      (dmem_re),
    .dmem_we      (dmem_we),
    .dmem_be      (dmem_be),
    .dmem_wdata   (dmem_wdata),
    .dmem_rdata   (dmem_rdata),
    .retire_valid (retire_valid),
    .retire_pc    (retire_pc),
    .retire_instr (retire_instr),
    .retire_rd_we (retire_rd_we),
    .retire_rd    (retire_rd),
    .retire_rd_val(retire_rd_val),
    .sb_busy_mask (sb_busy_mask),
    .sb_ooo_count (sb_ooo_count),
    .rob_occupancy(rob_occupancy),
    .rob_commit_id(rob_commit_id),
    .rvfi_valid   (rvfi_valid),
    .rvfi_order   (rvfi_order),
    .rvfi_insn    (rvfi_insn),
    .rvfi_trap    (rvfi_trap),
    .rvfi_halt    (rvfi_halt),
    .rvfi_intr    (rvfi_intr),
    .rvfi_mode    (rvfi_mode),
    .rvfi_ixl     (rvfi_ixl),
    .rvfi_rs1_addr(rvfi_rs1_addr),
    .rvfi_rs2_addr(rvfi_rs2_addr),
    .rvfi_rs1_rdata(rvfi_rs1_rdata),
    .rvfi_rs2_rdata(rvfi_rs2_rdata),
    .rvfi_rd_addr (rvfi_rd_addr),
    .rvfi_rd_wdata(rvfi_rd_wdata),
    .rvfi_pc_rdata(rvfi_pc_rdata),
    .rvfi_pc_wdata(rvfi_pc_wdata),
    .rvfi_mem_addr(rvfi_mem_addr),
    .rvfi_mem_rmask(rvfi_mem_rmask),
    .rvfi_mem_wmask(rvfi_mem_wmask),
    .rvfi_mem_rdata(rvfi_mem_rdata),
    .rvfi_mem_wdata(rvfi_mem_wdata)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      // In reset, occupancy should be zero
      assert (rob_occupancy == 32'h0);
      assert (sb_busy_mask == 32'h0);
    end else begin
      // ROB occupancy bounded by ROB_N (16)
      assert (rob_occupancy <= 32'd16);
      // Register x0 cannot be marked busy in scoreboard
      assert (sb_busy_mask[0] == 1'b0);
      // When retire occurs with rd=0, rd write enable should not write non-zero
      if (retire_valid && retire_rd_we && retire_rd == 5'd0) begin
        assert (retire_rd_val == 32'h0);
      end
    end
  end

endmodule
