// ROBX with one clocked memory for instructions and data (256 KB, repeated over the address
// space). The retire ports show the instructions that left the reorder buffer one cycle ago.
// cosim.cpp takes A, then B. The p_* outputs show what enters, finishes and leaves the
// reorder buffer; the reference of the custom instructions is computed from them.
// STALL=1: instruction fetch waits at random, data reads are answered after a random time (up to
// eight on the way), writes are accepted at random. STALL=2: data reads always take LAT cycles.
// IO: device regions. A device read must come once, for the oldest instruction, after all older stores:
// the ports p_dev* let cosim.cpp check that.
// BTB_BITS and BTB_TAG: a small target buffer makes entries of different instructions collide.
// TAGE_N, TAGE_BITS: tagged predictor tables of the core (0 = off) and their size, for the same purpose.
module dut #(parameter int STALL = 0, LAT = 1, parameter bit [15:0] IO = 16'h0002, parameter bit IRQ_EN = 1, parameter int unsigned BTB_BITS = 9, BTB_TAG = 6, parameter int unsigned TAGE_N = 3, TAGE_BITS = 7) (
  input wire clk, rst, input wire [2:0] irq,      // external, software, timer
  output wire        av, bv, atrap, aintr, awe, bwe,
  output wire [31:0] apc, ain, aval, bpc, bin, bval, apcw, bpcw, ars1v, ars2v, brs1v, brs2v,
  output wire [4:0]  ard, brd, ars1, ars2, brs1, brs2,
  output wire [3:0]  awmask, bwmask,              // RVFI: the instruction stored
  output logic [2:0] rmip,                        // interrupt lines when the CSR was read
  output wire        irq_now,                     // an interrupt is taken in this cycle, after the instructions above
  output logic [2:0] pmip,                        // lines when the core chose it
  output wire [3:0]  irq_cause, output wire [31:0] irq_pc,
  output wire        wv, output wire [31:0] wa, wd, output wire [3:0] wb,   // data write in this cycle
  output wire [31:0] c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval, output wire [63:0] c_minstret,
  output logic       perr,                        // the core broke the memory protocol
  output wire        irdr,                        // fetch starts an instruction again
  output wire [2:0]  p_full,                      // a load, a store, an instruction waits because the load queue, store queue, reorder buffer is full
  output wire        p_far, p_farr,               // a JALR, a return was predicted at an address that is wrong only above bit 15
  output wire        p_ph, p_phx,                 // D corrects the fetch behind a plain instruction; an older branch executes just then
  output wire        p_sq, p_fpush,
  output wire [6:0]  p_ov,                        // the tagged tables correct the fetch, see below
  output logic       p_list,                      // fetch: buffer, its count and the list of targets do not fit together
  output logic       p_age, p_an, p_nowr,         // rules inside the core, see below
  output wire [2:0]  p_one, p_two,                // queue k has one free place; both instructions want it
  output wire        p_dev, p_devsq,              // a device region is read; the read had to wait
  output wire        p_da, p_db, p_wea, p_web, p_cus, p_ca, p_cb, p_fl, p_ser,
  output wire [2:0]  p_f3, output wire [4:0] p_rda, p_rdb, output wire [3:0] p_tail, p_fin, output wire [15:0] p_ftag);
  wire [31:0] ia_e, ia_o, ra, da, dw, dr; wire ien, dre, dwe; wire [3:0] dbe;
  logic [31:0] memc [0:65535] /*verilator public_flat_rw*/;
  logic [31:0] lfsr, l2, ire, iro, iqe, iqo; logic busy, ip;
  always_ff @(posedge clk) begin
    lfsr <= rst ? 32'h1 : {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    l2   <= rst ? 32'h5A5A_1234 : {l2[0], l2[31:1]} ^ (l2[0] ? 32'h0020_0003 : 32'd0);
  end
  // ---- instructions
  wire wait_more = (STALL == 1) && lfsr[0] && lfsr[7];
  always_ff @(posedge clk) begin
    ire <= 32'hDEAD_BEEF; iro <= 32'hDEAD_BEEF;
    if (rst) begin busy <= 1'b0; ip <= 1'b0; perr <= 1'b0; end
    else if (busy) begin
      if (ien) perr <= 1'b1;
      if (!wait_more) begin busy <= 1'b0; if (ip) begin ire <= iqe; iro <= iqo; end end
    end else if (ien) begin
      ip <= ien; iqe <= memc[ia_e[17:2]]; iqo <= memc[ia_o[17:2]];
      if (wait_more) busy <= 1'b1; else begin ire <= memc[ia_e[17:2]]; iro <= memc[ia_o[17:2]]; end
    end
    if (!rst && (ia_e[2] || !ia_o[2] || (ra[1:0] != 2'b00 && dre) || (da[1:0] != 2'b00 && dwe) || (dwe && dbe == 4'd0))) perr <= 1'b1;
    if (dwe && dwrdy && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) memc[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    // what the core offered and was not accepted must stay
    ho_r <= !rst && dre && !drrdy; ho_ra <= ra; ho_w <= !rst && dwe && !dwrdy; ho_wa <= {da, dw, dbe};
    if (ho_w && (!dwe || ho_wa != {da, dw, dbe})) perr <= 1'b1;
  end
  // a read of a device region: nothing older may be under way, and it must not be thrown away
  logic dev_v; logic [3:0] dev_t;
  always_ff @(posedge clk) begin
    if (rst) dev_v <= 1'b0;
    else begin
      if (acc && IO[ra[31:28]]) begin
        dev_v <= !c.s_busy; dev_t <= c.m_tag;
        if (c.sq_cnt != 0 || !(c.s_busy || (c.cnt != 0 && c.m_tag == c.head))) perr <= 1'b1;
      end
      if (dev_v && c.flush_q && c.vld[dev_t]) perr <= 1'b1;
      if (c.cmA && c.head == dev_t) dev_v <= 1'b0;
    end
  end
  logic held; always_ff @(posedge clk) held <= !rst && c.m_v && c.m_ld && c.m_dev && !c.dev_ok && (c.sq_cnt != 0 || c.cnt > 1);
  logic was; always_ff @(posedge clk) was <= !rst && c.m_v && c.m_hold && (was || held);
  assign p_dev = acc && IO[ra[31:28]] && !c.s_busy, p_devsq = was || held;
  logic ho_r, ho_w; logic [31:0] ho_ra; logic [67:0] ho_wa;
  // ---- data reads: accepted in order, answered in order
  logic [31:0] q [0:15]; logic [7:0] qt [0:15]; logic [3:0] qw, qr; logic [4:0] qn; logic [31:0] rd_q;
  wire slow = l2[20];                             // long and short answer times alternate
  wire drrdy = (STALL != 1) || (qn < 5'd12 && (lfsr[3:2] != 2'b00));
  wire dwrdy = (STALL != 1) || (lfsr[5:4] != 2'b00);
  wire acc = dre && drrdy;
  // bytes written in the same cycle are undefined
  wire [31:0] now_w = memc[ra[17:2]] ^ ((dwe && dwrdy && da[17:2] == ra[17:2]) ? {{8{dbe[3]}}, {8{dbe[2]}}, {8{dbe[1]}}, {8{dbe[0]}}} : 32'd0);
  wire same = acc && qn == 5'd0 && ((STALL == 0) || (STALL == 1 && lfsr[9:8] != 2'b00) || (STALL == 2 && LAT == 1));
  wire old_ = (qn != 5'd0) && ((STALL == 1) ? (slow ? lfsr[13:10] == 4'd0 : lfsr[10]) : (qt[qr] == 8'd0));
  wire soon = same || old_;
  always_ff @(posedge clk) begin
    rd_q <= soon ? (same ? now_w : q[qr]) : 32'hDEAD_BEEF;
    if (rst) begin qw <= '0; qr <= '0; qn <= '0; end
    else begin
      if (acc && !same) begin q[qw] <= now_w; qw <= qw + 4'd1; end
      if (old_) qr <= qr + 4'd1;
      qn <= qn + 5'(acc && !same) - 5'(old_);
    end
    for (int i = 0; i < 16; i++) if (qt[i] != 8'd0) qt[i] <= qt[i] - 8'd1;
    if (acc) qt[qw] <= 8'(LAT - 2);
  end
  assign dr = rd_q;
  assign wv = dwe && dwrdy && !rst, wa = da, wd = dw, wb = dbe;
  wire        fv[0:1], ftr[0:1], fit[0:1]; wire [31:0] fpcw[0:1], fr1[0:1], fr2[0:1]; wire [4:0] fa1[0:1], fa2[0:1]; wire [3:0] fwm[0:1];
  assign atrap = ftr[0], aintr = fit[0], apcw = fpcw[0], bpcw = fpcw[1], ars1 = fa1[0], ars2 = fa2[0], brs1 = fa1[1], brs2 = fa2[1];
  assign ars1v = fr1[0], ars2v = fr2[0], brs1v = fr1[1], brs2v = fr2[1], awmask = fwm[0], bwmask = fwm[1];
  robx_core #(.TAGE_N(TAGE_N), .TAGE_BITS(TAGE_BITS), .RESET_PC(32'd0), .IRQ_EN(IRQ_EN), .IMEM_WAIT(STALL == 1), .IO_REGION(IO), .BTB_BITS(BTB_BITS), .BTB_TAG(BTB_TAG)) c (.clk, .rst, .imem_stall(busy), .imem_en(ien),
    .imem_addr_e(ia_e), .imem_addr_o(ia_o), .imem_rdata_e(ire), .imem_rdata_o(iro),
    .dmem_raddr(ra), .dmem_re(dre), .dmem_rready(drrdy), .dmem_rsoon(soon), .dmem_rdata(dr),
    .dmem_waddr(da), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_wready(dwrdy),
    .irq_timer(irq[0]), .irq_soft(irq[1]), .irq_ext(irq[2]),
    .retA_valid(av), .retA_pc(apc), .retA_instr(ain), .retA_rd_we(awe), .retA_rd(ard), .retA_val(aval),
    .retB_valid(bv), .retB_pc(bpc), .retB_instr(bin), .retB_rd_we(bwe), .retB_rd(brd), .retB_val(bval),
    .sb_busy_mask(), .sb_ooo_count(), .rob_late(), .rob_occupancy(), .rob_commit_id(),
    .rvfi_valid(fv), .rvfi_order(), .rvfi_insn(), .rvfi_trap(ftr), .rvfi_halt(), .rvfi_intr(fit), .rvfi_mode(), .rvfi_ixl(),
    .rvfi_rs1_addr(fa1), .rvfi_rs2_addr(fa2), .rvfi_rs1_rdata(fr1), .rvfi_rs2_rdata(fr2), .rvfi_rd_addr(), .rvfi_rd_wdata(),
    .rvfi_pc_rdata(), .rvfi_pc_wdata(fpcw), .rvfi_mem_addr(), .rvfi_mem_rmask(), .rvfi_mem_wmask(fwm), .rvfi_mem_rdata(), .rvfi_mem_wdata());
  assign irdr = c.u_fetch.irdr;
  assign irq_now = !rst && c.s_do && c.s_int, irq_cause = c.s_icause, irq_pc = {c.s_pc, 1'b0};
  always_ff @(posedge clk) begin
    if (c.st == 3'd1) rmip <= irq;
    if (c.take_irq) pmip <= irq;
  end
  generate for (genvar k = 0; k < 3; k++) begin : g_p
    assign p_one[k] = c.dspA && c.rs_cnt[k] == 3'd3, p_two[k] = p_one[k] && c.qA == 2'(k) && c.q1v && c.qB == 2'(k);
  end endgenerate
  // Rules that no comparison with Spike shows directly:
  // p_age: in each queue the age bits of the waiting instructions are a strict order. Of two, exactly one is
  //        older, and no instruction waits for a place that is empty.
  // p_an:  nobody waits for the tag of a multiply or divide without destination (rd = x0). p_nowr counts how
  //        often one ends.
  // p_sq:  the store queue never holds fewer stores than have retired. A store that executes in the cycle of a
  //        flush (p_fpush counts them) would go to the place behind the last one, so never over a retired store,
  //        and the new count, taken from the retired stores alone, does not include it.
  // p_list: in the halfword buffer as many halfwords end a predicted transfer as there are targets in the list,
  //        and the number of halfwords is the distance between the write and the read position. The newest target
  //        in the list is the address of the block that is fetched after it.
  // p_ov counts the corrections by the tagged tables: 0 to taken, 1 to not taken, 2 in place of a transfer in the
  //        second word of the block, 3 a call, 4 a return undone in the return stack, 5 at the same time as a
  //        correction by the core, 6 as a fetch that starts an instruction again.
  wire ov = !rst && c.fce && c.u_fetch.ovr, ov_a = ov && !c.u_fetch.fx;
  assign p_ov = {ov && c.u_fetch.irdr && !c.u_fetch.rdr, ov && c.u_fetch.rdr, ov_a && c.u_fetch.un_pop, ov_a && c.u_fetch.un_push,
                 ov_a && c.u_fetch.ov_tk && c.u_fetch.tkn_q, ov_a && !c.u_fetch.ov_tk, ov_a && c.u_fetch.ov_tk};
  logic new_tgt;
  always_ff @(posedge clk) new_tgt <= !rst && c.fce && !c.u_fetch.fx && ((c.u_fetch.accept && c.u_fetch.tkn) || (c.u_fetch.ovr && c.u_fetch.ov_tk));
  always_comb begin
    logic [3:0] nt; nt = 4'd0;
    for (int i = 0; i < 8; i++) if (4'(i) < c.u_fetch.hcnt) nt = nt + {3'd0, c.u_fetch.hb_m[3'(c.u_fetch.hr_p + 3'(i))].tk};
    p_list = !rst && (nt != {1'b0, c.u_fetch.tcnt} || c.u_fetch.hcnt > 4'd8 || c.u_fetch.hcnt[2:0] != 3'(c.u_fetch.hw_p - c.u_fetch.hr_p) ||
                      (new_tgt && c.u_fetch.tl[2'(c.u_fetch.tl_w - 2'd1)] != c.u_fetch.pc_q));
  end
  assign p_sq = !rst && (c.sq_nc > c.sq_cnt || c.sq_cnt > 3'd4), p_fpush = !rst && c.flush_q && c.m_acc && !c.m_ld;
  wire no_wr = (c.x1_mul && !c.x1_we) || (!c.x1_mul && c.div_inj && !c.div_we);
  logic bad_age, bad_an;
  always_comb begin
    bad_age = 1'b0; bad_an = 1'b0;
    for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) if (c.u_q0.v[i] && c.u_q0.old[i][j] && (!c.u_q0.v[j] || i == j || c.u_q0.old[j][i])) bad_age = 1'b1;
    for (int i = 0; i < 4; i++) for (int j = 0; j < i; j++) if (c.u_q0.v[i] && c.u_q0.v[j] && !c.u_q0.old[i][j] && !c.u_q0.old[j][i]) bad_age = 1'b1;
    for (int i = 0; i < 4; i++) if (c.u_q0.v[i] && no_wr && ((!c.u_q0.a[i].rdy && c.u_q0.a[i].tag == c.an_tag[8]) || (!c.u_q0.b[i].rdy && c.u_q0.b[i].tag == c.an_tag[8]))) bad_an = 1'b1;
    for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) if (c.u_q1.v[i] && c.u_q1.old[i][j] && (!c.u_q1.v[j] || i == j || c.u_q1.old[j][i])) bad_age = 1'b1;
    for (int i = 0; i < 4; i++) for (int j = 0; j < i; j++) if (c.u_q1.v[i] && c.u_q1.v[j] && !c.u_q1.old[i][j] && !c.u_q1.old[j][i]) bad_age = 1'b1;
    for (int i = 0; i < 4; i++) if (c.u_q1.v[i] && no_wr && ((!c.u_q1.a[i].rdy && c.u_q1.a[i].tag == c.an_tag[8]) || (!c.u_q1.b[i].rdy && c.u_q1.b[i].tag == c.an_tag[8]))) bad_an = 1'b1;
    for (int i = 0; i < 4; i++) for (int j = 0; j < 4; j++) if (c.u_q2.v[i] && c.u_q2.old[i][j] && (!c.u_q2.v[j] || i == j || c.u_q2.old[j][i])) bad_age = 1'b1;
    for (int i = 0; i < 4; i++) for (int j = 0; j < i; j++) if (c.u_q2.v[i] && c.u_q2.v[j] && !c.u_q2.old[i][j] && !c.u_q2.old[j][i]) bad_age = 1'b1;
    for (int i = 0; i < 4; i++) if (c.u_q2.v[i] && no_wr && ((!c.u_q2.a[i].rdy && c.u_q2.a[i].tag == c.an_tag[8]) || (!c.u_q2.b[i].rdy && c.u_q2.b[i].tag == c.an_tag[8]))) bad_an = 1'b1;
    for (int r = 0; r < 32; r++) if (no_wr && c.rat_busy[r] && c.rat_tag[r] == c.an_tag[8]) bad_an = 1'b1;
  end
  assign p_age = !rst && bad_age, p_an = !rst && bad_an, p_nowr = !rst && no_wr;
  assign p_full = {3{!rst}} & {c.m_v && c.m_ld && c.lq_cnt == 4'd8, c.m_v && !c.m_ld && c.sq_cnt == 3'd4, c.go && !c.dA.ser && c.cnt == 5'd16};
  wire far = !rst && c.x0_cf && c.x0_p.jalr && c.x0_p.ptaken && c.x0_p.ptgt[15:1] == c.jsum[15:1] && c.x0_p.ptgt[31:16] != c.jsum[31:16];
  assign p_far = far && !c.x0_p.ret, p_farr = far && c.x0_p.ret;
  assign p_ph = !rst && c.ph_go, p_phx = p_ph && c.x0_cf;
  assign p_da = c.dspA, p_db = c.dspB, p_wea = c.dA.wr, p_web = c.dB.wr, p_cus = c.dA.cus, p_ca = c.cmA, p_cb = c.cmB, p_fl = c.flush_d, p_ser = c.s_ok;
  assign p_f3 = c.q0.instr[14:12], p_rda = c.rdA, p_rdb = c.rdB, p_tail = c.tail, p_fin = {c.st_fin, c.w_done}, p_ftag = {c.st_fin_tag, c.w_tag};
  assign c_mstatus = {c.u_csr.mstatus[31:13], 2'b11, c.u_csr.mstatus[10:0]};   // as software reads it
  assign c_mie = c.u_csr.mie, c_mtvec = c.u_csr.mtvec, c_mscratch = c.u_csr.mscratch, c_mepc = c.u_csr.mepc;
  assign c_mcause = c.u_csr.mcause, c_mtval = c.u_csr.mtval, c_minstret = c.u_csr.minstret;
endmodule
