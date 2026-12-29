// Verification top: ROBX with its memory ports, interrupt inputs and both RVFI channels
// exposed. The clocked memories and the devices are modelled in vtop.cpp. The memories
// answer in the next cycle (see verif/spike for other answer times).
module vtop #(
  parameter logic [31:0] RESET_PC = 32'h8000_0000,
  parameter bit          IRQ_EN   = 1'b1
)(
  input  wire        clk, rst,
  output wire [31:0] imem_addr_e, imem_addr_o, input wire [31:0] imem_rdata_e, imem_rdata_o,
  output wire [31:0] dmem_raddr, dmem_waddr, output wire dmem_re, dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata,
  input  wire        irq_timer, irq_soft, irq_ext,
  // channel 0 is older than channel 1
  output wire        rvfi_valid0, rvfi_valid1, rvfi_trap0, rvfi_intr0,
  output wire [31:0] rvfi_insn0, rvfi_insn1, rvfi_pc_rdata0, rvfi_pc_rdata1, rvfi_rd_wdata0, rvfi_rd_wdata1,
  output wire [4:0]  rvfi_rd_addr0, rvfi_rd_addr1,
  output wire [3:0]  rvfi_mem_wmask0, rvfi_mem_wmask1
);
  wire        v[0:1], tr[0:1], it[0:1]; wire [31:0] in[0:1], pc[0:1], wd[0:1]; wire [4:0] ra[0:1]; wire [3:0] wm[0:1];
  assign rvfi_valid0 = v[0], rvfi_valid1 = v[1], rvfi_trap0 = tr[0], rvfi_intr0 = it[0], rvfi_insn0 = in[0], rvfi_insn1 = in[1];
  assign rvfi_pc_rdata0 = pc[0], rvfi_pc_rdata1 = pc[1], rvfi_rd_wdata0 = wd[0], rvfi_rd_wdata1 = wd[1];
  assign rvfi_rd_addr0 = ra[0], rvfi_rd_addr1 = ra[1], rvfi_mem_wmask0 = wm[0], rvfi_mem_wmask1 = wm[1];
  robx_core #(.RESET_PC(RESET_PC), .IRQ_EN(IRQ_EN)) u_core (
    .clk, .rst, .imem_stall(1'b0), .imem_en(), .imem_addr_e, .imem_addr_o, .imem_rdata_e, .imem_rdata_o,
    .dmem_raddr, .dmem_re, .dmem_rready(1'b1), .dmem_rsoon(dmem_re), .dmem_rdata,
    .dmem_waddr, .dmem_we, .dmem_be, .dmem_wdata, .dmem_wready(1'b1), .irq_timer, .irq_soft, .irq_ext,
    .retA_valid(), .retA_pc(), .retA_instr(), .retA_rd_we(), .retA_rd(), .retA_val(),
    .retB_valid(), .retB_pc(), .retB_instr(), .retB_rd_we(), .retB_rd(), .retB_val(),
    .sb_busy_mask(), .sb_ooo_count(), .rob_late(), .rob_occupancy(), .rob_commit_id(),
    .rvfi_valid(v), .rvfi_order(), .rvfi_insn(in), .rvfi_trap(tr), .rvfi_halt(), .rvfi_intr(it), .rvfi_mode(), .rvfi_ixl(),
    .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rs1_rdata(), .rvfi_rs2_rdata(), .rvfi_rd_addr(ra), .rvfi_rd_wdata(wd),
    .rvfi_pc_rdata(pc), .rvfi_pc_wdata(), .rvfi_mem_addr(), .rvfi_mem_rmask(), .rvfi_mem_wmask(wm), .rvfi_mem_rdata(), .rvfi_mem_wdata());
endmodule
