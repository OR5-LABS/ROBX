// ============================================================================
// robx_fetch.sv - fetch of ROBX: two instructions per cycle from a clocked memory.
//
//   F1  reads a block of two neighbouring words. The next block follows from the predictor
//       alone: the target of the first predicted transfer in the block, or the next 8 bytes.
//       What the block contains is not looked at, so nothing but the predictor lies between
//       two memory accesses.
//   HB  halfword buffer (8 entries) behind the memory outputs.
//   F2  cuts up to two instructions of 16 or 32 bits out of the buffer, expands them, and
//       puts them into a queue of four. Decode takes one or two from its head.
//
// The predictor (one target entry per word and one 2-bit gshare counter per word, in block
// RAM) is read with the addresses of the instruction memory. An entry belongs to the LAST
// halfword of the branch or jump, so everything up to it is fetched before the target.
// The core checks every prediction; a wrong, stale or aliased entry costs time, never
// correctness. An entry that would cut a 32-bit instruction in two makes the stage fetch
// that instruction again without prediction.
//
// Tagged tables (TAGE_N > 0, module robx_tage below). The predictor above alone decides the
// next address. While the block is on the memory outputs, small tables with a longer history
// are looked up from registers. If they disagree about a branch of the block, the next cycle
// (ovr) corrects the buffer and fetches from the other side of that branch; one fetch cycle is
// lost. No part of the lookup lies in front of a memory address in the same cycle.
//   History: one bit for each taken transfer, made of its target. A block has at most one.
//   hist belongs to the block on the outputs, histp to the block before it, xh to the
//   transfers that have executed; a correction from the core copies xh.
//   Training computes index and tag again from xh, so nothing travels with the instruction.
// TAGE_N = 0 removes all of it: the predictor of release c8d6af0, cycle for cycle.
// ============================================================================
`include "robx_pkg.sv"

module robx_fetch
  import robx_pkg::*;
#(
  parameter logic [31:0] RESET_PC = 32'h0000_0000,
  parameter bit          RVC_PAIR = 1'b1,   // a 16-bit instruction can be one of the two
  parameter int unsigned BTB_BITS = 9,      // index bits of each of the two target banks
  parameter int unsigned BTB_TAG  = 6,
  parameter int unsigned TAGE_N    = 3,     // tagged tables: 0 (off) to 3
  parameter int unsigned TAGE_BITS = 7,     // index bits of each of the two banks of a table
  parameter int unsigned TAGE_TAG  = 8,     // tag bits
  parameter int unsigned TAGE_H1 = 6, TAGE_H2 = 14, TAGE_H3 = 35,   // history lengths, rising
  parameter bit          TAGE_BIM  = 1'b0   // 1: the 2-bit counters are read without history (only with tables)
)(
  input  logic        clk,
  input  logic        rst,
  input  logic        ce,                   // 0: the core stands still (memory wait)
  output logic [31:0] imem_addr_e,          // address of an even word (bit 2 = 0)
  output logic [31:0] imem_addr_o,          // address of an odd word  (bit 2 = 1)
  input  logic [31:0] imem_rdata_e,         // one clock later
  input  logic [31:0] imem_rdata_o,
  // correction from the core, from registers; high in the first cycle after reset
  input  logic        rdr,
  input  logic [31:1] rdr_tgt,
  // queue head
  output logic        q0_valid, q1_valid,
  output qent_t       q0, q1,
  input  logic [1:0]  pop,                  // instructions taken this cycle
  output logic [31:1] f_pc,                 // next instruction that is not yet in the queue
  // training, from registers: the control transfer that left execute
  input  logic        t_en,
  input  logic [31:1] t_pc,
  input  logic        t_comp,               // it is a 16-bit instruction
  input  logic [1:0]  t_type,               // BT_NONE removes the entry
  input  logic        t_call,
  input  logic        t_cond,               // conditional branch: counter and history
  input  logic        t_taken,
  input  logic [31:1] t_tgt,
  input  logic [BHTW-1:0] t_bidx,
  input  logic [1:0]  t_ctr,
  // return stack as execute sees it: one cycle after a call or return left X
  input  logic        x_push, x_pop,
  input  logic [31:1] x_link
);
  // An address comes with the index of the even word to read for it (te, the word itself or
  // the one after it), so that no adder lies between a prediction and the memories.
  function automatic logic [31:3] evn(input logic [31:1] a); evn = a[31:3] + {28'd0, a[2]}; endfunction
  localparam int unsigned EW = 2 + 1 + 1 + BTB_TAG + 31 + 29;   // 72 bits
  typedef struct packed {
    logic [1:0]         typ;
    logic               call;
    logic               hw;                 // the instruction ends in the upper half of the word
    logic [BTB_TAG-1:0] tag;
    logic [31:1]        tgt;
    logic [31:3]        te;
  } bent_t;

  // ==========================================================================
  // F1 : block on the memory outputs, next block
  // ==========================================================================
  logic [31:1] pc_q;                        // first halfword of the block
  logic        blk_v, nopred;               // the outputs hold a block; do not predict in it
  logic        irdr;                        // fetch again from pc_a (see bad0)
  logic [31:1] pc_a;                        // next instruction to cut out of the buffer
  wire [29:0] wa = pc_q[31:2];
  wire        p0 = pc_q[1];
  wire        b0 = wa[0];
  wire [28:0] h  = wa[29:1];
  wire [28:0] h1 = h + 29'd1;
  wire [28:0] h2 = h + 29'd2;
  wire [29:0] wa1 = b0 ? {h1, 1'b0} : {h, 1'b1};      // word after wa
  wire [29:0] wa2 = {h1, b0};
  wire [28:0] hb = b0 ? h1 : h, hb1 = b0 ? h2 : h1;   // even index of the words wa and wa2; h1 is that of wa1

  bent_t bt_e, bt_o;                         // entries of the even and the odd word
  logic [1:0] bh_e, bh_o;
  logic [BHTW-1:0] bix_e_q, bix_o_q;         // counter addresses that were read
  bent_t ent0, ent1;
  assign ent0 = b0 ? bt_o : bt_e;
  assign ent1 = b0 ? bt_e : bt_o;
  wire [1:0] ctr0 = b0 ? bh_o : bh_e, ctr1 = b0 ? bh_e : bh_o;
  wire [BHTW-1:0] bix0 = b0 ? bix_o_q : bix_e_q, bix1 = b0 ? bix_e_q : bix_o_q;
  logic [BTB_TAG-1:0] tag_e_q, tag_o_q;       // tags of the addresses that were read

  logic [59:0] ras [0:7];                    // {address, even index}
  logic [31:1] ras_top;
  logic [31:3] ras_te;
  logic [2:0]  fptr, xptr;
  logic [3:0]  fcnt, xcnt;
  wire         ras_ok = (fcnt != 4'd0);
  function automatic logic tk(input logic [1:0] typ, input logic [1:0] ctr, input logic rok);
    tk = (typ == BT_JUMP) || (typ == BT_RET && rok) || (typ == BT_BRANCH && ctr[1]);
  endfunction
  // Does an entry predict a transfer? The block RAM outputs are late, so each bank decides in
  // two levels of logic: tag in two halves and kind (first), all of it with go (second).
  // Of the first word only the part from the start of the block counts.
  wire go;                                   // the block is taken and may be predicted in
  localparam int unsigned TH = BTB_TAG / 2;
  wire ps_e = b0 || !p0, ps_o = !b0 || !p0;
  (* keep = "true" *) wire ha_e = (bt_e.tag[TH-1:0] == tag_e_q[TH-1:0]);
  (* keep = "true" *) wire ha_o = (bt_o.tag[TH-1:0] == tag_o_q[TH-1:0]);
  (* keep = "true" *) wire hb_e = (bt_e.tag[BTB_TAG-1:TH] == tag_e_q[BTB_TAG-1:TH]);
  (* keep = "true" *) wire hb_o = (bt_o.tag[BTB_TAG-1:TH] == tag_o_q[BTB_TAG-1:TH]);
  (* keep = "true" *) wire hc_e = tk(bt_e.typ, bh_e, ras_ok) && (bt_e.hw || ps_e);
  (* keep = "true" *) wire hc_o = tk(bt_o.typ, bh_o, ras_ok) && (bt_o.hw || ps_o);
  (* keep = "true" *) wire ret_e = (bt_e.typ == BT_RET);
  (* keep = "true" *) wire ret_o = (bt_o.typ == BT_RET);
  (* keep = "true" *) wire tke = ha_e && hb_e && hc_e && go;
  (* keep = "true" *) wire tko = ha_o && hb_o && hc_o && go;
  wire tw0 = b0 ? tko : tke;
  wire tw1 = !tw0 && (b0 ? tke : tko);
  wire tkn = tke || tko;
  wire [1:0] klast = tw0 ? {1'b0, ent0.hw} : tw1 ? {1'b1, ent1.hw} : 2'd3;   // last halfword to use

  logic [3:0] hcnt;                          // halfwords in the buffer
  logic [2:0] tcnt;                          // targets in the list
  logic       ovr;                           // the tables overrule the prediction for the block before
  wire accept = blk_v && !rdr && !irdr && !ovr && (hcnt <= 4'd4) && (tcnt <= 3'd3);
  assign go = accept && !nopred;

  // Next block. Without a prediction (correction, own correction, the same block again, next
  // 8 bytes) it follows from registers. A 2-bit select then chooses between that, the entry
  // of the even or odd word (the earlier word wins) and the return stack. Every address has
  // its own copy of the select.
  wire [31:1] cor   = rdr ? rdr_tgt : pc_a;
  wire        fx    = rdr || irdr;            // the buffer is emptied too
  wire        fix   = fx || ovr;
  logic [31:1] alt_a;                         // ovr: the other side of the branch, with its even index
  logic [31:3] alt_te;
  wire [31:1] cor_a = fx ? cor : alt_a;
  wire [31:3] cor_e = fx ? evn(cor) : alt_te;
  wire [28:0] n_ei  = fix ? cor_e       : accept ? hb1 : hb;
  wire [28:0] n_oi  = fix ? cor_a[31:3] : accept ? h1  : h;
  wire [31:1] n_pc  = fix ? cor_a : accept ? {wa2, 1'b0} : pc_q;
  function automatic logic [1:0] nsel(input logic te, input logic to, input logic odd, input logic re, input logic ro);
    nsel = (te && !(odd && to)) ? (re ? 2'd3 : 2'd1) : to ? (ro ? 2'd3 : 2'd2) : 2'd0;
  endfunction
  function automatic logic [28:0] pick(input logic [1:0] sel, input logic [28:0] cn, ce, co, cr);
    unique case (sel)
      2'd0:    pick = cn;
      2'd1:    pick = ce;
      2'd2:    pick = co;
      default: pick = cr;
    endcase
  endfunction
  (* keep = "true" *) wire [1:0] sel_ei = nsel(tke, tko, b0, ret_e, ret_o);
  (* keep = "true" *) wire [1:0] sel_oi = nsel(tke, tko, b0, ret_e, ret_o);
  (* keep = "true" *) wire [1:0] sel_be = nsel(tke, tko, b0, ret_e, ret_o);
  (* keep = "true" *) wire [1:0] sel_bo = nsel(tke, tko, b0, ret_e, ret_o);
  (* keep = "true" *) wire [1:0] sel_pc = nsel(tke, tko, b0, ret_e, ret_o);
  wire [28:0] ei = pick(sel_ei, n_ei, bt_e.te,        bt_o.te,        ras_te);
  wire [28:0] oi = pick(sel_oi, n_oi, bt_e.tgt[31:3], bt_o.tgt[31:3], ras_top[31:3]);
  wire [31:1] pc_n;                                    // the target, if one is predicted
  assign pc_n = {pick(sel_pc, n_pc[31:3], bt_e.tgt[31:3], bt_o.tgt[31:3], ras_top[31:3]),
                 (sel_pc == 2'd0) ? n_pc[2:1] : (sel_pc == 2'd1) ? bt_e.tgt[2:1] : (sel_pc == 2'd2) ? bt_o.tgt[2:1] : ras_top[2:1]};
  assign imem_addr_e = {ei, 3'b000};
  assign imem_addr_o = {oi, 3'b100};
  always_ff @(posedge clk) begin
    if (rst) begin
      pc_q <= RESET_PC[31:1]; blk_v <= 1'b0; nopred <= 1'b0;
    end else if (ce) begin
      blk_v <= 1'b1;
      if (fix || accept) nopred <= irdr && !rdr;
      pc_q  <= pc_n;
    end
  end

  // ---- predictor memories -------------------------------------------------------------
  logic [BHTW-1:0] ghist;
  // the history is mixed in before the selection, not behind it
  localparam bit BIM = (TAGE_N != 0) && TAGE_BIM;
  wire [28:0] gh = BIM ? 29'd0 : 29'(ghist);
  wire [28:0] bix_ew = pick(sel_be, n_ei ^ gh, bt_e.te ^ gh,        bt_o.te ^ gh,        ras_te ^ gh);
  wire [28:0] bix_ow = pick(sel_bo, n_oi ^ gh, bt_e.tgt[31:3] ^ gh, bt_o.tgt[31:3] ^ gh, ras_top[31:3] ^ gh);
  wire [BHTW-1:0] bix_e = bix_ew[BHTW-1:0], bix_o = bix_ow[BHTW-1:0];
  (* ram_style = "block" *) logic [EW-1:0] btb_e [0:(1<<BTB_BITS)-1];
  (* ram_style = "block" *) logic [EW-1:0] btb_o [0:(1<<BTB_BITS)-1];
  (* ram_style = "block" *) logic [1:0]    bht_e [0:(1<<BHTW)-1];
  (* ram_style = "block" *) logic [1:0]    bht_o [0:(1<<BHTW)-1];
  integer ii;
  initial begin
    for (ii = 0; ii < (1<<BTB_BITS); ii = ii + 1) begin btb_e[ii] = '0; btb_o[ii] = '0; end
    for (ii = 0; ii < (1<<BHTW); ii = ii + 1) begin bht_e[ii] = 2'b01; bht_o[ii] = 2'b01; end
  end
  wire [31:1] t_end = t_pc + {30'd0, !t_comp};         // last halfword of the instruction
  wire        t_odd = t_end[2];
  wire [BTB_BITS-1:0] t_bix = t_end[3 +: BTB_BITS];
  bent_t t_ent;
  assign t_ent = '{typ: t_type, call: t_call, hw: t_end[1], tag: t_end[3 + BTB_BITS +: BTB_TAG], tgt: t_tgt, te: evn(t_tgt)};
  wire [BHTW-1:0] t_bi = BIM ? t_end[3 +: BHTW] : t_bidx;
  wire        btb_we = ce && t_en && (t_taken || t_type == BT_NONE);
  wire        bht_we = ce && t_en && t_cond;
  wire [1:0]  ctr_n  = t_taken ? ((t_ctr == 2'b11) ? 2'b11 : t_ctr + 2'b01)
                               : ((t_ctr == 2'b00) ? 2'b00 : t_ctr - 2'b01);
  always_ff @(posedge clk) begin
    if (btb_we && !t_odd) btb_e[t_bix] <= t_ent;
    if (btb_we &&  t_odd) btb_o[t_bix] <= t_ent;
    if (bht_we && !t_odd) bht_e[t_bi] <= ctr_n;
    if (bht_we &&  t_odd) bht_o[t_bi] <= ctr_n;
    if (ce) begin
      bt_e <= btb_e[ei[BTB_BITS-1:0]];
      bt_o <= btb_o[oi[BTB_BITS-1:0]];
      bh_e <= bht_e[bix_e];
      bh_o <= bht_o[bix_o];
      bix_e_q <= bix_e;
      bix_o_q <= bix_o;
      tag_e_q <= ei[BTB_BITS +: BTB_TAG];
      tag_o_q <= oi[BTB_BITS +: BTB_TAG];
    end
    if (rst) ghist <= '0;
    else if (bht_we) ghist <= {ghist[BHTW-2:0], t_taken};
  end

  // ---- tagged tables --------------------------------------------------------------------
  // A lookup starts from registers in the cycle in which the block is on the memory outputs
  // and ends in registers (ovr, ovo). The other side of a branch needs no table: it is the
  // target if the counter says not taken, otherwise the halfword after the branch.
  logic [2:0] ov_pos;                         // ovr: place of the branch (last halfword) in the buffer
  logic       ov_tk;                          // ovr: it is predicted taken now
  logic       tkn_q, push_q, pop_q;           // what the prediction did in the cycle before
  wire        f_push, f_pop;                  // return stack, see below
  generate if (TAGE_N != 0) begin : g_tage
    localparam int unsigned HW = (TAGE_N == 1) ? TAGE_H1 : (TAGE_N == 2) ? TAGE_H2 : TAGE_H3;
    localparam int unsigned AW = BTB_BITS + BTB_TAG, WW = (AW < 15) ? 15 : AW;
    logic [HW-1:0] hist, histp, xh;
    // addresses (without bit 2) of the two words, out of the registers for tag and counter
    logic [BHTW-1:0] gh_q;
    always_ff @(posedge clk) if (ce) gh_q <= gh[BHTW-1:0];
    wire [BHTW-1:0] we_l = bix_e_q ^ gh_q, wo_l = bix_o_q ^ gh_q;
    wire [WW-1:0] we = WW'({tag_e_q, we_l[BTB_BITS-1:0]}), wo = WW'({tag_o_q, wo_l[BTB_BITS-1:0]});
    logic use_e, dir_e, use_o, dir_o;
    robx_tage #(.N(TAGE_N), .B(TAGE_BITS), .T(TAGE_TAG), .HW(HW), .WW(WW), .H1(TAGE_H1), .H2(TAGE_H2), .H3(TAGE_H3)) u_tage (
      .clk, .rst, .w_e(we), .w_o(wo), .hist, .use_e, .dir_e, .use_o, .dir_o,
      .t_en(ce && t_en && t_cond), .t_w(WW'(t_end[3 +: AW])), .t_odd, .t_hist(xh), .t_taken, .t_base(t_ctr[1]));

    // history
    wire hx_e = ret_e ? ^ras_top[2:1] : ^bt_e.tgt[2:1];
    wire hx_o = ret_o ? ^ras_top[2:1] : ^bt_o.tgt[2:1];
    wire hbit = (tke && !(b0 && tko)) ? hx_e : hx_o;
    wire xpush = t_en && t_taken && (t_type != BT_NONE);
    wire [HW-1:0] xh_n = xpush ? {xh[HW-2:0], ^t_tgt[2:1]} : xh;

    // does a table disagree about a branch in the part of the block that counts?
    (* keep = "true" *) wire br_e = (bt_e.typ == BT_BRANCH) && (bt_e.hw || ps_e);
    (* keep = "true" *) wire br_o = (bt_o.typ == BT_BRANCH) && (bt_o.hw || ps_o);
    wire ov_e = ha_e && hb_e && br_e && use_e && (dir_e != bh_e[1]);
    wire ov_o = ha_o && hb_o && br_o && use_o && (dir_o != bh_o[1]);
    wire ov_1 = b0 ? ov_o : ov_e;                          // first word
    wire ov_2 = (b0 ? ov_e : ov_o) && !tw0;                // second word, if the first is not left

    logic ovr_q, ovo, tk_e, tk_o, hba_e, hba_o;
    logic [2:0]  pos_e, pos_o;
    logic [31:1] aa_e, aa_o;
    logic [31:3] ae_e, ae_o;
    always_ff @(posedge clk) begin
      if (rst) ovr_q <= 1'b0; else if (ce) ovr_q <= go && (ov_1 || ov_2);
      if (ce) begin
        ovo   <= ov_1 ? b0 : !b0;
        tk_e  <= !bh_e[1]; tk_o <= !bh_o[1];
        aa_e  <= !bh_e[1] ? bt_e.tgt : bt_e.hw ? {hb, 2'b10}   : {hb, 2'b01};
        ae_e  <= !bh_e[1] ? bt_e.te  : bt_e.hw ? hb1 : hb;
        aa_o  <= !bh_o[1] ? bt_o.tgt : bt_o.hw ? {h1, 2'b00}   : {h, 2'b11};
        ae_o  <= !bh_o[1] ? bt_o.te  : h1;
        pos_e <= hw_p + {1'b0,  b0, bt_e.hw} - {2'b00, p0};
        pos_o <= hw_p + {1'b0, !b0, bt_o.hw} - {2'b00, p0};
        hba_e <= ^bt_e.tgt[2:1]; hba_o <= ^bt_o.tgt[2:1];
        tkn_q <= tkn; push_q <= f_push; pop_q <= f_pop;
      end
    end
    assign ovr    = ovr_q;
    assign ov_tk  = ovo ? tk_o  : tk_e;
    assign ov_pos = ovo ? pos_o : pos_e;
    assign alt_a  = ovo ? aa_o  : aa_e;
    assign alt_te = ovo ? ae_o  : ae_e;
    always_ff @(posedge clk) begin
      if (rst) begin hist <= '0; histp <= '0; xh <= '0; end
      else if (ce) begin
        xh <= xh_n;
        if (rdr) hist <= xh_n;
        else if (irdr) hist <= hist;
        else if (ovr)  hist <= ov_tk ? {histp[HW-2:0], ovo ? hba_o : hba_e} : histp;
        else if (accept && tkn) hist <= {hist[HW-2:0], hbit};
        if (accept) histp <= hist;
      end
    end
  end else begin : g_notage
    assign {ovr, ov_tk, ov_pos, tkn_q, push_q, pop_q} = '0;
    assign alt_a = '0;
    assign alt_te = '0;
  end endgenerate

  // ==========================================================================
  // HB : halfwords, with the prediction that belongs to them; list of targets
  // ==========================================================================
  typedef struct packed {
    logic [15:0]     d;
    logic            tk;                    // a taken transfer ends here
    logic [BHTW-1:0] bidx;
    logic [1:0]      ctr;
  } hent_t;
  hent_t       hb_m [0:7];
  logic [2:0]  hw_p, hr_p;                  // write and read position
  wire [31:0]  w0 = b0 ? imem_rdata_o : imem_rdata_e;
  wire [31:0]  w1 = b0 ? imem_rdata_e : imem_rdata_o;
  hent_t       bin [0:3];
  always_comb begin
    bin[0] = '{d: w0[15:0],  tk: tkn && klast == 2'd0, bidx: bix0, ctr: ctr0};
    bin[1] = '{d: w0[31:16], tk: tkn && klast == 2'd1, bidx: bix0, ctr: ctr0};
    bin[2] = '{d: w1[15:0],  tk: tkn && klast == 2'd2, bidx: bix1, ctr: ctr1};
    bin[3] = '{d: w1[31:16], tk: tkn && klast == 2'd3, bidx: bix1, ctr: ctr1};
  end
  wire [2:0] nb = accept ? {1'b0, klast} + 3'd1 - {2'b00, p0} : 3'd0;     // halfwords that go in
  logic [31:1] tl [0:3];
  logic [1:0]  tl_w, tl_r;
  wire  [31:1] tl0 = tl[tl_r], tl1 = tl[tl_r + 2'd1];

  // ==========================================================================
  // F2 : cut out up to two instructions
  // ==========================================================================
  // 16-bit codes of Zcb are not part of this core: they trap like every other code that
  // does not exist. An illegal 16-bit code goes on unexpanded, so that mtval shows it.
  function automatic logic zcb(input logic [15:0] r);
    zcb = (r[1:0] == 2'b00 && r[15:13] == 3'b100) || (r[1:0] == 2'b01 && r[15:10] == 6'b100111);
  endfunction
  hent_t r [0:3];
  always_comb for (int k = 0; k < 4; k++) r[k] = hb_m[hr_p + 3'(k)];

  wire        c0 = (r[0].d[1:0] != 2'b11);
  logic [31:0] e0; logic e0c, e0i;
  three_sipp_esr_rvc u_rvc0 (.instr16(r[0].d), .instr32(e0), .is_compressed(e0c), .decomp_illegal(e0i));
  wire [31:0] i0 = c0 ? ((e0i || zcb(r[0].d)) ? {16'd0, r[0].d} : e0) : {r[1].d, r[0].d};
  hent_t      l0; assign l0 = c0 ? r[0] : r[1];       // its last halfword
  wire        have0 = c0 ? (hcnt != 4'd0) : (hcnt >= 4'd2);
  wire        bad0  = !c0 && r[0].tk && (hcnt != 4'd0);

  // the second one starts one or two halfwords later; both cases are prepared
  wire        c1a = (r[1].d[1:0] != 2'b11), c1b = (r[2].d[1:0] != 2'b11);
  wire        c1  = c0 ? c1a : c1b;
  logic [31:0] i1; logic ok1;
  hent_t      l1; assign l1 = c0 ? (c1a ? r[1] : r[2]) : (c1b ? r[2] : r[3]);
  generate if (RVC_PAIR) begin : g_pair
    logic [31:0] e1a, e1b; logic e1ac, e1ai, e1bc, e1bi;
    three_sipp_esr_rvc u_rvc1a (.instr16(r[1].d), .instr32(e1a), .is_compressed(e1ac), .decomp_illegal(e1ai));
    three_sipp_esr_rvc u_rvc1b (.instr16(r[2].d), .instr32(e1b), .is_compressed(e1bc), .decomp_illegal(e1bi));
    assign i1  = c0 ? (c1a ? ((e1ai || zcb(r[1].d)) ? {16'd0, r[1].d} : e1a) : {r[2].d, r[1].d})
                    : (c1b ? ((e1bi || zcb(r[2].d)) ? {16'd0, r[2].d} : e1b) : {r[3].d, r[2].d});
    assign ok1 = 1'b1;
  end else begin : g_nopair
    assign i1  = {r[3].d, r[2].d};
    assign ok1 = !c0 && !c1b;
  end endgenerate
  wire [2:0] len01 = 3'd2 + {2'b00, !c0} + {2'b00, !c1};
  wire       have1 = (hcnt >= {1'b0, len01}) && ok1;
  wire       bad1  = !c1 && (c0 ? r[1].tk : r[2].tk);

  // ---- queue: the two oldest instructions are always in ent[0] and ent[1] -------------
  qent_t      ent [0:3];
  logic [2:0] cnt;
  wire push0 = !rdr && !irdr && !ovr && have0 && !bad0 && (cnt <= 3'd3);
  wire push1 = push0 && have1 && !bad1 && (cnt <= 3'd2);
  assign q0 = ent[0];
  assign q1 = ent[1];
  assign q0_valid = (cnt != 3'd0);
  assign q1_valid = (cnt >= 3'd2);
  // addresses: the second instruction follows the first, or is the target of it
  wire [31:1] pa1 = pc_a + 31'd1, pa2 = pc_a + 31'd2, pa3 = pc_a + 31'd3, pa4 = pc_a + 31'd4;
  wire [31:1] ta1 = tl0 + 31'd1, ta2 = tl0 + 31'd2;
  wire [31:1] pc1 = l0.tk ? tl0 : c0 ? pa1 : pa2;
  wire [31:1] pt1 = l0.tk ? tl1 : tl0;                 // predicted target of the second
  wire [31:1] pe1 = l0.tk ? (c1 ? ta1 : ta2) : (len01 == 3'd2) ? pa2 : (len01 == 3'd3) ? pa3 : pa4;
  assign f_pc = pc_a;
  qent_t n_i0, n_i1;
  always_comb begin
    n_i0 = '{instr: i0, pc: pc_a, comp: c0, ptaken: l0.tk, ptgt: tl0, bidx: l0.bidx, ctr: l0.ctr};
    n_i1 = '{instr: i1, pc: pc1,  comp: c1, ptaken: l1.tk, ptgt: pt1, bidx: l1.bidx, ctr: l1.ctr};
  end
  // place i after 0, 1 or 2 instructions have left; the late signal pop selects last
  function automatic qent_t place(input int i, input logic [2:0] c, input qent_t held, a, b);
    place = (3'(i) < c) ? held : (3'(i) == c) ? a : b;
  endfunction
  always_ff @(posedge clk) begin
    if (rst || rdr) cnt <= 3'd0;
    else if (ce)    cnt <= cnt + {2'b0, push0} + {2'b0, push1} - {1'b0, pop};
    if (ce) for (int i = 0; i < 4; i++)
      ent[i] <= pop[1] ? place(i + 2, cnt, (i < 2) ? ent[(i + 2) & 3] : n_i0, n_i0, n_i1)
              : pop[0] ? place(i + 1, cnt, (i < 3) ? ent[(i + 1) & 3] : n_i0, n_i0, n_i1)
              :          place(i,     cnt, ent[i], n_i0, n_i1);
  end

  // ---- buffer and list pointers ----------------------------------------------------------
  wire [2:0] hpop = push1 ? len01 : push0 ? (c0 ? 3'd1 : 3'd2) : 3'd0;
  wire [1:0] tpop = {1'b0, push0 && l0.tk} + {1'b0, push1 && l1.tk};
  always_ff @(posedge clk) begin
    if (rst) begin
      hw_p <= '0; hr_p <= '0; hcnt <= '0; tl_w <= '0; tl_r <= '0; tcnt <= '0; irdr <= 1'b0; pc_a <= RESET_PC[31:1];
    end else if (ce) begin
      irdr <= bad0 && !fix && (cnt <= 3'd3);
      if (fx) begin
        hw_p <= '0; hr_p <= '0; hcnt <= '0; tl_w <= '0; tl_r <= '0; tcnt <= '0; pc_a <= cor;
      end else if (ovr) begin
        // Nothing goes in or out in this cycle. The buffer now ends behind the branch, and the
        // list of targets loses, keeps or gains one.
        hw_p <= ov_pos + 3'd1; hcnt <= hcnt - {1'b0, hw_p - ov_pos - 3'd1};
        if (!ov_tk)      begin tl_w <= tl_w - 2'd1; tcnt <= tcnt - 3'd1; end
        else if (!tkn_q) begin tl_w <= tl_w + 2'd1; tcnt <= tcnt + 3'd1; end
      end else begin
        hw_p <= hw_p + nb; hr_p <= hr_p + hpop; hcnt <= hcnt + {1'b0, nb} - {1'b0, hpop};
        if (accept && tkn) tl_w <= tl_w + 2'd1;
        tl_r <= tl_r + tpop; tcnt <= tcnt + {2'b00, accept && tkn} - {1'b0, tpop};
        if (push1)      pc_a <= l1.tk ? pt1 : pe1;
        else if (push0) pc_a <= pc1;
      end
    end
    // Position j takes halfword j - hw_p + p0 of the block. There is room for a whole block, so
    // what lies behind a predicted transfer is written too and overwritten by the next block.
    if (ce && accept) begin
      for (int j = 0; j < 8; j++) begin
        automatic logic [2:0] o = 3'(j) - hw_p;
        automatic logic [3:0] s = {1'b0, o} + {3'b000, p0};
        if (s <= 4'd3) hb_m[j] <= bin[s[1:0]];
      end
    end
    if (ce && ovr) hb_m[ov_pos].tk <= ov_tk;
    if (ce && (accept || (ovr && ov_tk))) tl[(ovr && tkn_q) ? tl_w - 2'd1 : tl_w] <= pc_n;
  end

  // ---- return stack ----------------------------------------------------------------------
  // F1 pushes and pops as it predicts; execute keeps the pointer of the instructions that
  // really ran and writes their return addresses too. A correction restores the pointer.
  assign f_push = accept && ((tw0 && ent0.call) || (tw1 && ent1.call));
  assign f_pop  = accept && ((tw0 && ent0.typ == BT_RET) || (tw1 && ent1.typ == BT_RET)) && !f_push;
  // the halfword after the call
  wire [31:1] f_link = (klast == 2'd0) ? {wa, 1'b1} : (klast == 2'd1) ? {wa1, 1'b0} : (klast == 2'd2) ? {wa1, 1'b1} : {wa2, 1'b0};
  wire [31:3] f_le   = (klast == 2'd0) ? hb : (klast == 2'd3) ? hb1 : h1;
  logic      xnz;                            // xcnt is not 0
  // ovr: the transfer that the overruled prediction followed may have been a call or a return
  wire       un_push = ovr && push_q, un_pop = ovr && pop_q;
  wire [2:0] fbelow = un_pop ? fptr : fptr - 3'd2;
  wire       xpop_ok = x_pop && !x_push && xnz;
  wire [2:0] xptr_n  = x_push ? xptr + 3'd1 : xpop_ok ? xptr - 3'd1 : xptr;
  wire [3:0] xcnt_n  = x_push ? ((xcnt != 4'd8) ? xcnt + 4'd1 : xcnt) : xpop_ok ? xcnt - 4'd1 : xcnt;
  wire [2:0] xtop    = (x_pop && xnz) ? xptr - 3'd2 : xptr - 3'd1;       // read when x_push = 0
  always_ff @(posedge clk) begin
    // With tables the entry is written one cycle later, from ras_top, which holds it then.
    if (TAGE_N == 0) begin if (ce && f_push) ras[fptr] <= {f_link, f_le}; end
    else if (ce && push_q) ras[fptr - 3'd1] <= {ras_top, ras_te};
    if (ce && x_push) ras[xptr] <= {x_link, evn(x_link)};
    if (rst) begin
      fptr <= '0; fcnt <= '0; xptr <= '0; xcnt <= '0; xnz <= 1'b0; ras_top <= '0; ras_te <= '0;
    end else if (ce) begin
      xptr <= xptr_n; xcnt <= xcnt_n; xnz <= (xcnt_n != 4'd0);
      if (rdr) begin
        // the correction and the report of the instruction that caused it arrive together
        fptr <= xptr_n; fcnt <= xcnt_n; {ras_top, ras_te} <= x_push ? {x_link, evn(x_link)} : ras[xtop];
      end else if (f_push) begin
        ras_top <= f_link; ras_te <= f_le; fptr <= fptr + 3'd1; if (fcnt != 4'd8) fcnt <= fcnt + 4'd1;
      end else if (f_pop || un_push) begin
        {ras_top, ras_te} <= ras[fbelow]; fptr <= fptr - 3'd1; fcnt <= fcnt - 4'd1;
      end else if (un_pop) begin
        {ras_top, ras_te} <= ras[fbelow]; fptr <= fptr + 3'd1; fcnt <= fcnt + 4'd1;
      end
    end
  end
endmodule

// ============================================================================
// robx_tage - tagged tables with histories of increasing length, one bank for even and one for
// odd words. An entry has a tag, a 3-bit counter and a 2-bit value of usefulness.
//   Lookup: no register inside. Index and tag are the word address mixed with the folded
//   history. The table with the longest history that hits decides; an entry that is new
//   (counter in the middle, not yet useful) is passed over.
//   Training: a branch takes two cycles, read and write, at the same address of the same port.
//   One more can wait; a third in a row is not learned.
// Memory: LUT RAM with one write/read and one read port (128 x 13 bits for each bank).
// ============================================================================
module robx_tage #(
  parameter int unsigned N = 3, B = 7, T = 8,
  parameter int unsigned HW = 35, WW = 15,
  parameter int unsigned H1 = 6, H2 = 14, H3 = 35,
  parameter int unsigned TSH = 5            // first bit of the word address in the tag
)(
  input  logic          clk, rst,
  input  logic [WW-1:0] w_e, w_o,           // address of the even and of the odd word, without bit 2
  input  logic [HW-1:0] hist,
  output logic          use_e, dir_e, use_o, dir_o,
  input  logic          t_en,
  input  logic [WW-1:0] t_w,
  input  logic          t_odd,
  input  logic [HW-1:0] t_hist,             // history before the branch
  input  logic          t_taken,
  input  logic          t_base              // what the 2-bit counter said
);
  typedef logic [T-1:0] tagv_t;
  typedef logic [B-1:0] idx_t;
  function automatic int hl(input int k); hl = (k == 0) ? H1 : (k == 1) ? H2 : H3; endfunction
  // Folded history: every bit of index and tag is the parity of the history under a constant mask.
  typedef logic [N-1:0][B-1:0][HW-1:0] im_t;
  typedef logic [N-1:0][T-1:0][HW-1:0] tm_t;
  function automatic im_t mk_im();
    mk_im = '0;
    for (int k = 0; k < N; k++) for (int i = 0; i < HW; i++) if (i < hl(k)) mk_im[k][i % B][i] = 1'b1;
  endfunction
  function automatic tm_t mk_tm();
    mk_tm = '0;
    for (int k = 0; k < N; k++) for (int i = 0; i < HW; i++) if (i < hl(k)) begin
      mk_tm[k][i % T][i] = !mk_tm[k][i % T][i];
      mk_tm[k][(i % (T - 1)) + 1][i] = !mk_tm[k][(i % (T - 1)) + 1][i];
    end
  endfunction
  localparam im_t IM = mk_im();
  localparam tm_t TM = mk_tm();
  function automatic idx_t fidx(input logic [HW-1:0] h, input im_t m, input int k);
    for (int b = 0; b < B; b++) fidx[b] = ^(h & m[k][b]);
  endfunction
  function automatic tagv_t ftag(input logic [HW-1:0] h, input tm_t m, input int k);
    for (int b = 0; b < T; b++) ftag[b] = ^(h & m[k][b]);
  endfunction
  function automatic tagv_t wtag(input logic [WW-1:0] w); wtag = tagv_t'(w >> TSH); endfunction

  // ---- training: request, then two cycles at u_*  -------------------------------------
  typedef struct packed { logic odd, taken, base; logic [N-1:0][B-1:0] ix; logic [N-1:0][T-1:0] tg; } req_t;
  req_t a, s, u;                            // arriving, waiting, in work
  logic s_v, u_v, u_wr;
  always_comb begin
    a.odd = t_odd; a.taken = t_taken; a.base = t_base;
    for (int k = 0; k < N; k++) begin
      a.ix[k] = t_w[B-1:0] ^ fidx(t_hist, IM, k);
      a.tg[k] = wtag(t_w) ^ ftag(t_hist, TM, k);
    end
  end
  wire u_free = !u_v || u_wr;
  always_ff @(posedge clk) begin
    if (rst) begin s_v <= 1'b0; u_v <= 1'b0; u_wr <= 1'b0; end
    else begin
      u_wr <= u_v && !u_wr;
      if (u_free) begin u_v <= s_v || t_en; s_v <= s_v && t_en; end
      else if (t_en) s_v <= 1'b1;
    end
    if (u_free) u <= s_v ? s : a;
    if (u_free || !s_v) s <= a;
  end

  // ---- tables --------------------------------------------------------------------------
  logic [N-1:0] h_e, h_o, d_e, d_o;         // lookup: hits with something to say; direction
  logic [N-1:0] r_hit, w_tc, w_u;           // training
  logic [N-1:0][2:0] r_c, n_c;
  logic [N-1:0][1:0] r_u, n_u;
  generate for (genvar k = 0; k < N; k++) begin : g_t
    wire [B-1:0] li_e = w_e[B-1:0] ^ fidx(hist, IM, k), li_o = w_o[B-1:0] ^ fidx(hist, IM, k);
    wire [T-1:0] lt_e = wtag(w_e) ^ ftag(hist, TM, k),  lt_o = wtag(w_o) ^ ftag(hist, TM, k);
    (* ram_style = "distributed" *) logic [T+2:0] tc_e [0:(1<<B)-1];     // {tag, counter}
    (* ram_style = "distributed" *) logic [T+2:0] tc_o [0:(1<<B)-1];
    (* ram_style = "distributed" *) logic [1:0]   us_e [0:(1<<B)-1];
    (* ram_style = "distributed" *) logic [1:0]   us_o [0:(1<<B)-1];
    initial for (int i = 0; i < (1<<B); i++) begin tc_e[i] = (T+3)'(3); tc_o[i] = (T+3)'(3); us_e[i] = '0; us_o[i] = '0; end
    wire [T+2:0] le = tc_e[li_e], lo = tc_o[li_o];
    wire [1:0]   lue = us_e[li_e], luo = us_o[li_o];
    assign h_e[k] = (le[T+2:3] == lt_e) && !((le[2:0] == 3'd3 || le[2:0] == 3'd4) && lue == 2'd0);
    assign h_o[k] = (lo[T+2:3] == lt_o) && !((lo[2:0] == 3'd3 || lo[2:0] == 3'd4) && luo == 2'd0);
    assign d_e[k] = le[2];
    assign d_o[k] = lo[2];
    wire [T+2:0] te = tc_e[u.ix[k]], to = tc_o[u.ix[k]], tr = u.odd ? to : te;
    wire [1:0]   ue = us_e[u.ix[k]], uo = us_o[u.ix[k]];
    always_ff @(posedge clk) begin
      r_hit[k] <= (tr[T+2:3] == u.tg[k]); r_c[k] <= tr[2:0]; r_u[k] <= u.odd ? uo : ue;
      if (w_tc[k] && !u.odd) tc_e[u.ix[k]] <= {u.tg[k], n_c[k]};
      if (w_tc[k] &&  u.odd) tc_o[u.ix[k]] <= {u.tg[k], n_c[k]};
      if (w_u[k]  && !u.odd) us_e[u.ix[k]] <= n_u[k];
      if (w_u[k]  &&  u.odd) us_o[u.ix[k]] <= n_u[k];
    end
  end endgenerate
  function automatic logic top(input logic [N-1:0] h, d);
    top = 1'b0;
    for (int k = 0; k < N; k++) if (h[k]) top = d[k];
  endfunction
  assign use_e = |h_e;
  assign use_o = |h_o;
  assign dir_e = top(h_e, d_e);
  assign dir_o = top(h_o, d_o);

  // ---- new contents, from registers -------------------------------------------------------
  always_comb begin
    logic pd, ad, fd, wk, done;             // longest hit, the next one, final direction
    int   p;
    p = -1; pd = u.base; ad = u.base; wk = 1'b0;
    for (int k = 0; k < N; k++) if (r_hit[k]) begin
      ad = pd; pd = r_c[k][2]; p = k; wk = (r_c[k] == 3'd3 || r_c[k] == 3'd4) && r_u[k] == 2'd0;
    end
    fd = wk ? ad : pd;
    w_tc = '0; w_u = '0; n_c = r_c; n_u = r_u; done = 1'b0;
    if (u_wr) begin
      for (int k = 0; k < N; k++) if (k == p) begin
        w_tc[k] = 1'b1;
        n_c[k]  = u.taken ? ((r_c[k] == 3'd7) ? 3'd7 : r_c[k] + 3'd1) : ((r_c[k] == 3'd0) ? 3'd0 : r_c[k] - 3'd1);
        if (pd != ad) begin
          w_u[k] = 1'b1;
          n_u[k] = (pd == u.taken) ? ((r_u[k] == 2'd3) ? 2'd3 : r_u[k] + 2'd1) : ((r_u[k] == 2'd0) ? 2'd0 : r_u[k] - 2'd1);
        end
      end
      if (fd != u.taken) begin              // wrong: a new entry in a table with a longer history
        for (int k = 0; k < N; k++) if (k > p && !done && r_u[k] == 2'd0) begin
          done = 1'b1; w_tc[k] = 1'b1; w_u[k] = 1'b1; n_c[k] = u.taken ? 3'd4 : 3'd3; n_u[k] = 2'd0;
        end
        if (!done) for (int k = 0; k < N; k++) if (k > p) begin w_u[k] = 1'b1; n_u[k] = r_u[k] - 2'd1; end
      end
    end
  end
endmodule
