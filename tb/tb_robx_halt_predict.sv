// tb_robx_halt_predict.sv - halt and resume at random moments while the tagged predictor tables
// correct the fetch. +IMEM=<hex> [+SEED=<n>]; parameter STALL = 1: random memory times.
//   Two cores run the same program, each with memories of its own. One is halted again and again,
//   the other never, and it has no tables. Every retired instruction (address, code, register,
//   value) of the first must be the next one of the second: nothing is lost, repeated or wrong.
//   The program checks its own sums as well.
//   A third of the halts comes one to four cycles after the resume, a third after 1 to 60 cycles,
//   and a third waits for a correction and comes 0 to 3 cycles after its start, or one before it.
//   PASS needs corrections, and halts of every kind that is counted.
//   tb_robx_halt.sv with halt_stress.S halts at random moments too, but its program has no branch
//   that the tables correct.
`timescale 1ns/1ps
module tb_robx_halt_predict #(parameter int STALL = 0, parameter int unsigned TAGE_BITS = 7);
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst = 1'b1, hreq = 1'b0, rreq = 1'b0; wire halted;
  wire hav, hbv, rav, rbv; wire [69:0] har, hbr, rar, rbr; wire [31:0] hva, hvb, rva, rvb; wire hth, rth; wire [31:0] hthv, rthv;
  robx_sim_sys #(.STALL(STALL), .TAGE_BITS(TAGE_BITS)) h (.clk, .rst, .hreq, .rreq, .halted, .av(hav), .bv(hbv), .ar(har), .br(hbr), .aval(hva), .bval(hvb), .th_we(hth), .th(hthv));
  robx_sim_sys #(.STALL(0), .TAGE_N(0)) r (.clk, .rst, .hreq(1'b0), .rreq(1'b0), .halted(), .av(rav), .bv(rbv), .ar(rar), .br(rbr), .aval(rva), .bval(rvb), .th_we(rth), .th(rthv));

  // ---- comparison: both lists of retired instructions wait in queues
  logic [101:0] rq [$], hq [$]; logic [101:0] x, g; logic fin = 1'b0; logic [31:0] res; integer n = 0, nfin = 0, bad = 0, i, seed = 1; string f;
  function automatic logic [101:0] pk(input logic [69:0] a, input logic [31:0] v); pk = {a, a[5] ? v : 32'd0}; endfunction

  // ---- what happened
  integer halts = 0, ov = 0, ov_frz = 0, ov_hlt = 0, req_ov = 0, req_pre = 0, in_ov = 0, in_ov_fpc = 0, in_pre = 0, res_ov = 0, ov_core = 0, ov_wait = 0, cyc = 0;
  logic was_h = 1'b0, was_ov = 1'b0, was_q0 = 1'b0, was_req = 1'b0, was_pre = 1'b0;
  wire o   = h.c.u_fetch.ovr;                                           // the correction, may stand still
  wire o1  = o && h.c.fce && !h.c.u_fetch.fx;                           // it takes effect at the end of this cycle
  wire pre = h.c.fce && h.c.u_fetch.go && (h.c.u_fetch.g_tage.ov_1 || h.c.u_fetch.g_tage.ov_2);   // it comes in the next
  always @(posedge clk) if (!rst) begin
    cyc = cyc + 1;
    if (rav) rq.push_back(pk(rar, rva)); if (rbv) rq.push_back(pk(rbr, rvb));
    if (hav) hq.push_back(pk(har, hva)); if (hbv) hq.push_back(pk(hbr, hvb));
    while (rq.size() != 0 && hq.size() != 0) begin
      x = rq.pop_front(); g = hq.pop_front(); n = n + 1;
      if (x !== g) begin bad = bad + 1; if (bad < 5) $display("HALTP: instruction %0d: %h, without halts %h", n, g, x); end
    end
    if (o1) begin ov = ov + 1; if (halted) ov_hlt = ov_hlt + 1; else if (h.c.dbg_freeze) ov_frz = ov_frz + 1; end
    if (o && h.c.fce && h.c.u_fetch.rdr) ov_core = ov_core + 1;
    if (o && !h.c.fce) ov_wait = ov_wait + 1;
    if (halted && !was_h) begin                                        // the cycle before chose the address to go on from
      if (was_ov) begin in_ov = in_ov + 1; if (!was_q0) in_ov_fpc = in_ov_fpc + 1; end
      if (was_pre) in_pre = in_pre + 1;
    end
    if (hreq && !was_req) begin if (o1) req_ov = req_ov + 1; if (pre) req_pre = req_pre + 1; end
    if (rreq && o1) res_ov = res_ov + 1;
    was_h = halted; was_ov = o1; was_q0 = h.c.q0v; was_req = hreq; was_pre = pre;
    if (hth && !fin) begin fin = 1'b1; res = hthv; nfin = n + hq.size(); end
    if (fin && n >= nfin) begin
      $display("HALTP: tohost=%0d instructions=%0d different=%0d cycles=%0d halts=%0d corrections=%0d", res, n, bad, cyc, halts, ov);
      $display("HALTP: corrections with_redirect=%0d wait_cycles=%0d between_request_and_halt=%0d while_halted=%0d resumed_in_one=%0d", ov_core, ov_wait, ov_frz, ov_hlt, res_ov);
      $display("HALTP: halts requested_in_one=%0d requested_before_one=%0d taken_in_one=%0d of_these_with_empty_queue=%0d taken_before_one=%0d", req_ov, req_pre, in_ov, in_ov_fpc, in_pre);
      if (res == 32'd1 && bad == 0 && n > 1000 && ov > 0 && req_ov > 0 && in_ov > 0 && in_ov_fpc > 0 && ov_frz > 0) $display("HALTP: PASS"); else $display("HALTP: FAIL");
      $finish;
    end
    if (cyc > 20000000) begin $display("HALTP: FAIL (timeout, %0d halts, %0d instructions)", halts, n); $finish; end
  end

  integer k, w;
  function automatic integer rnd(input integer m); rnd = integer'($urandom_range(32'(m - 1), 0)); endfunction
  initial begin
    if (!$value$plusargs("IMEM=%s", f)) begin $display("no +IMEM"); $finish; end
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    void'($urandom(seed));
    for (i = 0; i < 8192; i = i + 1) begin h.imem[i] = 32'h13; h.dram[i] = 0; r.imem[i] = 32'h13; r.dram[i] = 0; end
    $readmemh(f, h.imem); $readmemh(f, r.imem);
    h.lf = 32'h1 + 32'(seed) * 32'h9E37_79B1;
    repeat (5) @(negedge clk); rst = 0; repeat (20) @(negedge clk);
    forever begin
      case (rnd(3))
        0: repeat (rnd(4)) @(negedge clk);
        1: repeat (1 + rnd(60)) @(negedge clk);
        default: begin
          repeat (rnd(40)) @(negedge clk);
          w = 0; if (rnd(3) == 0) while (!pre && w < 300) begin @(negedge clk); w = w + 1; end
          else begin while (!o1 && w < 300) begin @(negedge clk); w = w + 1; end repeat (rnd(4)) @(negedge clk); end
        end
      endcase
      hreq = 1; do @(negedge clk); while (!halted); hreq = 0; halts = halts + 1;
      repeat (rnd(8)) @(negedge clk);
      rreq = 1; @(negedge clk); rreq = 0;
    end
  end
endmodule
