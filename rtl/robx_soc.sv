// ============================================================================
// robx_soc.sv - simulation SoC for ROBX: clocked memories. The instruction memory returns
// one even and one odd word per cycle; the data port reads and writes one word.
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module robx_soc
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000
)(
  input  logic clk, rst,
  output logic [XLEN-1:0] tohost, output logic tohost_we,
  output logic retA_valid, output logic [XLEN-1:0] retA_pc, retA_instr,
  output logic retA_rd_we, output logic [4:0] retA_rd, output logic [XLEN-1:0] retA_val,
  output logic retB_valid, output logic [XLEN-1:0] retB_pc, retB_instr,
  output logic retB_rd_we, output logic [4:0] retB_rd, output logic [XLEN-1:0] retB_val
);
  localparam int IAW = $clog2(IMEM_WORDS), DAW = $clog2(DRAM_WORDS);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  logic [XLEN-1:0] iaddr_e, iaddr_o, irdata_e, irdata_o, raddr, waddr, dwdata, drdata;
  logic dre, dwe; logic [3:0] dbe;

  robx_core u_core (.clk(clk), .rst(rst),
    .imem_addr_e(iaddr_e), .imem_addr_o(iaddr_o), .imem_rdata_e(irdata_e), .imem_rdata_o(irdata_o),
    .dmem_raddr(raddr), .dmem_re(dre), .dmem_rready(1'b1), .dmem_rsoon(dre), .dmem_rdata(drdata),
    .dmem_waddr(waddr), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dwdata), .dmem_wready(1'b1),
    .imem_stall(1'b0), .imem_en(), .irq_timer(irq_lines[0]), .irq_soft(irq_lines[1]), .irq_ext(irq_lines[2]),
    .retA_valid(retA_valid), .retA_pc(retA_pc), .retA_instr(retA_instr),
    .retA_rd_we(retA_rd_we), .retA_rd(retA_rd), .retA_val(retA_val),
    .retB_valid(retB_valid), .retB_pc(retB_pc), .retB_instr(retB_instr),
    .retB_rd_we(retB_rd_we), .retB_rd(retB_rd), .retB_val(retB_val),
    .sb_busy_mask(), .sb_ooo_count(), .rob_late(), .rob_occupancy(), .rob_commit_id());

  wire in_dram = (raddr >= DRAM_BASE) && (raddr < DRAM_BASE + DRAM_WORDS*4);
  wire wr_dram = (waddr >= DRAM_BASE) && (waddr < DRAM_BASE + DRAM_WORDS*4);
  wire in_imem = (raddr < IMEM_WORDS*4);
  wire [DAW-1:0] dramidx = raddr[DAW+1:2], dwidx = waddr[DAW+1:2];
  wire [IAW-1:0] didx    = raddr[IAW+1:2];
  // test device: a write to TOHOST_ADDR + 16 sets the interrupt lines {external, software, timer}
  // test devices whose reads are not what was written last:
  //   TOHOST_ADDR + 32  reads the inverse of the last write to it
  //   TOHOST_ADDR + 36  reads how often it was read before
  //   TOHOST_ADDR + 40  reads the last write to TOHOST_ADDR + 32
  logic [31:0] dev_w, dev_n;
  wire dev = (raddr[31:4] == TOHOST_ADDR[31:4] + 28'd2);
  logic [2:0] irq_lines;
  logic twe; logic [XLEN-1:0] tr; assign tohost = tr; assign tohost_we = twe;
  always_ff @(posedge clk) begin
    irdata_e <= imem[iaddr_e[IAW+1:2]];
    irdata_o <= imem[iaddr_o[IAW+1:2]];
    drdata   <= in_dram ? dram[dramidx] : in_imem ? imem[didx] : !dev ? 32'h0 : (raddr[3:2] == 2'd0) ? ~dev_w : (raddr[3:2] == 2'd1) ? dev_n : dev_w;
    if (rst) dev_n <= 32'd0; else if (dre && dev && raddr[3:2] == 2'd1) dev_n <= dev_n + 32'd1;
    if (rst) dev_w <= 32'd0; else if (dwe && waddr == TOHOST_ADDR + 32'd32) dev_w <= dwdata;
    twe <= 1'b0;
    if (rst) irq_lines <= 3'd0;
    else if (dwe && waddr == TOHOST_ADDR + 32'd16) irq_lines <= dwdata[2:0];
    if (dwe && !rst) begin
      if (wr_dram) begin
        for (int i = 0; i < 4; i++) if (dbe[i]) dram[dwidx][8*i +: 8] <= dwdata[8*i +: 8];
      end else if (waddr == TOHOST_ADDR) begin tr <= dwdata; twe <= 1'b1; end
    end
  end
endmodule
