// ============================================================================
// robx_rs.sv - instruction queue (reservation stations) of ROBX: four waiting instructions
// with their operand values.
//
// Up to two instructions enter per cycle, one leaves: the oldest whose operands are ready.
// An instruction with `ord` set also waits until no older one with `ord` is in the queue
// (branches and memory accesses leave in program order).
//
// Values: an operand waits for a tag. When the producer announces its result, the operand is
// ready; the value is in the result register one cycle after the next one. An instruction
// that leaves before that takes the value from the result register in the execute stage
// (f1 of the operand tells it so).
// ============================================================================
`include "robx_pkg.sv"

module robx_rs
  import robx_pkg::*;
#(
  parameter int unsigned PW = 8             // width of the payload
)(
  input  logic            clk,
  input  logic            clr,              // reset or flush
  input  bus_t            bus,
  // entering instructions, 0 is older
  input  logic [1:0]      in_v,
  input  logic [1:0]      in_q,             // known earlier: it would go to this queue
  input  tag_t            in_tag [0:1],
  input  logic            in_we  [0:1],
  input  logic            in_ord [0:1],
  input  logic [1:0]      in_kind[0:1],
  input  opnd_t           in_a   [0:1],
  input  opnd_t           in_b   [0:1],
  input  logic [PW-1:0]   in_pay [0:1],
  output logic            room1, room2,     // space for one, for two
  output logic [2:0]      cnt,
  // leaving instruction
  input  logic [3:0]      kind_ok,          // kinds that may leave in this cycle
  output logic [3:0]      an_v,             // places that are selected and write a register (kind 0 only)
  output tag_t [3:0]      an_tag,
  output logic            sel_v,
  output tag_t            sel_tag,
  output logic            sel_we,
  output logic [1:0]      sel_kind,
  output opnd_t           sel_a, sel_b,     // val is the value unless f1 is set
  output logic [PW-1:0]   sel_pay
);
  logic [3:0]      v, we, ord;
  logic [1:0]      kind [0:3];
  tag_t            tag  [0:3];
  opnd_t           a    [0:3];
  opnd_t           b    [0:3];
  logic [PW-1:0]   pay  [0:3];
  logic [3:0]      old  [0:3];              // old[i][j]: j is older than i

  // ---- selection -------------------------------------------------------------
  logic [3:0] cand, gnt;
  logic [1:0] si;
  always_comb begin
    for (int i = 0; i < 4; i++)
      cand[i] = v[i] && a[i].rdy && b[i].rdy && kind_ok[kind[i]] && !(ord[i] && |(old[i] & v & ord));
    for (int i = 0; i < 4; i++) gnt[i] = cand[i] && !(|(old[i] & cand));
    si = {gnt[3] | gnt[2], gnt[3] | gnt[1]};
  end
  always_comb for (int i = 0; i < 4; i++) begin an_v[i] = gnt[i] && we[i] && (kind[i] == 2'd0); an_tag[i] = tag[i]; end
  assign sel_v    = |cand;
  assign sel_tag  = tag[si];
  assign sel_we   = we[si];
  assign sel_kind = kind[si];
  assign sel_pay  = pay[si];

  // ---- value of an operand as it is in this cycle --------------------------------
  function automatic logic [31:0] now(input opnd_t o, input bus_t bs);
    now = !o.f2 ? o.val : (o.bus == 2'd0) ? bs.w_val[0] : (o.bus == 2'd1) ? bs.w_val[1] : bs.w_val[2];
  endfunction
  function automatic opnd_t nxt(input opnd_t o, input bus_t bs);
    logic [2:0] m;
    m = an_match(o.tag, bs);
    nxt = o;
    nxt.val = now(o, bs);
    nxt.f2  = o.f1;
    nxt.f1  = !o.rdy && (|m);
    nxt.rdy = o.rdy || (|m);
    if (!o.rdy) nxt.bus = {m[2], m[1]};
  endfunction
  always_comb begin
    sel_a = a[si]; sel_a.val = now(a[si], bus);
    sel_b = b[si]; sel_b.val = now(b[si], bus);
  end

  // ---- free places: the first two --------------------------------------------------
  logic [1:0] f0, f1;
  always_comb begin
    f0 = !v[0] ? 2'd0 : !v[1] ? 2'd1 : !v[2] ? 2'd2 : 2'd3;
    f1 = (!v[0] && !v[1]) ? 2'd1 : (!v[2] && !(v[0] && v[1])) ? 2'd2 : 2'd3;
  end
  assign cnt   = {2'b0, v[0]} + {2'b0, v[1]} + {2'b0, v[2]} + {2'b0, v[3]};
  assign room1 = !(&v);
  assign room2 = (cnt <= 3'd2);
  // A free place loads what would come into it in any case; only its valid bit waits for the
  // decision whether the instruction is taken (in_v). Instruction 1 takes the first place if
  // instruction 0 goes to another queue.
  wire [1:0] p1 = in_q[0] ? f1 : f0;

  always_ff @(posedge clk) begin
    for (int i = 0; i < 4; i++) begin
      automatic logic b1 = in_q[1] && (p1 == 2'(i)) && !(in_q[0] && f0 == 2'(i));   // with one free place f1 is not free
      if (v[i]) begin
        a[i] <= nxt(a[i], bus);
        b[i] <= nxt(b[i], bus);
        // a place that is free now is younger when it is filled
        for (int j = 0; j < 4; j++) if (gnt[j] || !v[j]) old[i][j] <= 1'b0;
      end else begin
        a[i] <= in_a[b1]; b[i] <= in_b[b1];
        tag[i] <= in_tag[b1]; we[i] <= in_we[b1]; ord[i] <= in_ord[b1]; kind[i] <= in_kind[b1]; pay[i] <= in_pay[b1];
        // everything that stays is older than what enters
        for (int j = 0; j < 4; j++) old[i][j] <= (v[j] && !gnt[j]) || (b1 && in_q[0] && f0 == 2'(j));
      end
      if (gnt[i]) v[i] <= 1'b0;
      if ((in_v[0] && f0 == 2'(i)) || (in_v[1] && p1 == 2'(i))) v[i] <= 1'b1;
    end
    if (clr) v <= '0;
  end
endmodule
