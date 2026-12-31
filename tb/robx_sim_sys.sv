// robx_sim_sys.sv - the core with memories of its own, for benches that run two cores side by side.
//   STALL = 1: instruction fetch waits at random, data reads are answered after a random time,
//   writes are accepted at random. Build with -DRISCV_DEBUG (halt and resume).
//   A write to 2000_0000 shows on th_we and th one cycle later.
`timescale 1ns/1ps
module robx_sim_sys #(parameter int STALL = 0, parameter int unsigned TAGE_N = 3, TAGE_BITS = 7, parameter bit [31:0] SEED0 = 32'h1) (
  input logic clk, rst, hreq, rreq, output wire halted,
  output wire av, bv, output wire [69:0] ar, br,        // {pc, code, we, rd}: values separately
  output wire [31:0] aval, bval, output logic th_we, output logic [31:0] th);
  wire [31:0] iae, iao, ra, da, dw, apc, ain, bpc, bin; wire ien, dre, dwe, awe, bwe; wire [3:0] dbe; wire [4:0] ard, brd;
  logic [31:0] imem [0:8191], dram [0:8191];
  logic [31:0] lf, ire, iro, iqe, iqo; logic busy;
  initial lf = SEED0;
  always_ff @(posedge clk) lf <= {lf[30:0], lf[31] ^ lf[21] ^ lf[1] ^ lf[0]};
  // instructions
  wire more = (STALL == 1) && lf[0] && lf[7];
  always_ff @(posedge clk) begin
    ire <= 32'hDEAD_BEEF; iro <= 32'hDEAD_BEEF;
    if (rst) busy <= 1'b0;
    else if (busy) begin if (!more) begin busy <= 1'b0; ire <= iqe; iro <= iqo; end end
    else if (ien) begin
      iqe <= imem[iae[14:2]]; iqo <= imem[iao[14:2]];
      if (more) busy <= 1'b1; else begin ire <= imem[iae[14:2]]; iro <= imem[iao[14:2]]; end
    end
  end
  // data: accepted in order, answered in order
  logic [31:0] q [0:15]; logic [3:0] qw, qr; logic [4:0] qn; logic [31:0] rd_q;
  wire rrdy = (STALL != 1) || (qn < 5'd12 && lf[3:2] != 2'b00), wrdy = (STALL != 1) || (lf[5:4] != 2'b00);
  wire acc = dre && rrdy;
  wire [31:0] now_w = ra[31] ? dram[ra[14:2]] : imem[ra[14:2]];
  wire same = acc && qn == 5'd0 && (STALL != 1 || lf[9:8] != 2'b00);
  wire old_ = (qn != 5'd0) && lf[10];
  always_ff @(posedge clk) begin
    rd_q <= same ? now_w : old_ ? q[qr] : 32'hDEAD_BEEF;
    if (rst) begin qw <= '0; qr <= '0; qn <= '0; end
    else begin
      if (acc && !same) begin q[qw] <= now_w; qw <= qw + 4'd1; end
      if (old_) qr <= qr + 4'd1;
      qn <= qn + 5'(acc && !same) - 5'(old_);
    end
    th_we <= !rst && dwe && wrdy && da == 32'h2000_0000; th <= dw;
    if (!rst && dwe && wrdy && da[31]) for (int i = 0; i < 4; i++) if (dbe[i]) dram[da[14:2]][8*i +: 8] <= dw[8*i +: 8];
  end
  robx_core #(.IMEM_WAIT(STALL == 1), .TAGE_N(TAGE_N), .TAGE_BITS(TAGE_BITS)) c (.clk, .rst, .imem_addr_e(iae), .imem_addr_o(iao), .imem_rdata_e(ire), .imem_rdata_o(iro),
    .imem_stall(busy), .imem_en(ien), .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0),
    .dmem_raddr(ra), .dmem_re(dre), .dmem_rready(rrdy), .dmem_rsoon(same || old_), .dmem_rdata(rd_q),
    .dmem_waddr(da), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_wready(wrdy),
    .retA_valid(av), .retA_pc(apc), .retA_instr(ain), .retA_rd_we(awe), .retA_rd(ard), .retA_val(aval),
    .retB_valid(bv), .retB_pc(bpc), .retB_instr(bin), .retB_rd_we(bwe), .retB_rd(brd), .retB_val(bval),
    .sb_busy_mask(), .sb_ooo_count(), .rob_late(), .rob_occupancy(), .rob_commit_id(),
    .haltreq(hreq), .resumereq(rreq), .dbg_halted(halted), .abs_start(1'b0), .abs_write(1'b0), .abs_regno(5'd0), .abs_wdata(32'd0),
    .abs_rdata(), .abs_done(), .dpc_o(), .dcsr_o());
  assign ar = {apc, ain, awe, awe ? ard : 5'd0}, br = {bpc, bin, bwe, bwe ? brd : 5'd0};
endmodule
