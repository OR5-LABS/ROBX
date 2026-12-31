// tb_robx_target_list.sv - a correction by the tagged predictor tables fills the list of predicted
// targets (four places). +IMEM=programs/build/robx_target_list_<n>.hex [+SEED=<n>]
//   Two cores run the same program, one of them without tables. Every retired instruction
//   (address, code, register, value) must be the same. In every cycle the halfword buffer must
//   have as many ends of predicted transfers as there are targets, and never more than four.
//   PASS needs at least one correction that fills the list.
`timescale 1ns/1ps
module tb_robx_target_list #(parameter int STALL = 0);
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst = 1'b1; wire hav, hbv, rav, rbv, hth, rth; wire [69:0] har, hbr, rar, rbr; wire [31:0] hva, hvb, rva, rvb, hthv, rthv;
  robx_sim_sys #(.STALL(STALL)) h (.clk, .rst, .hreq(1'b0), .rreq(1'b0), .halted(), .av(hav), .bv(hbv), .ar(har), .br(hbr), .aval(hva), .bval(hvb), .th_we(hth), .th(hthv));
  robx_sim_sys #(.STALL(0), .TAGE_N(0)) r (.clk, .rst, .hreq(1'b0), .rreq(1'b0), .halted(), .av(rav), .bv(rbv), .ar(rar), .br(rbr), .aval(rva), .bval(rvb), .th_we(rth), .th(rthv));
  logic [101:0] rq [$], hq [$]; logic [101:0] x, g; integer n = 0, bad = 0, i, seed = 1, cyc = 0; string f; logic fin = 0; logic [31:0] res;
  // corrections: all; the list becomes full; one is replaced in a full list; one is taken from a full list; full buffer.
  // cycles: list full, more than four targets, list and flags in the buffer do not fit together
  integer ov = 0, t34 = 0, t44 = 0, t43 = 0, h8 = 0, t4 = 0, t5 = 0, le = 0;
  function automatic logic [101:0] pk(input logic [69:0] a, input logic [31:0] v); pk = {a, a[5] ? v : 32'd0}; endfunction
  wire o1 = h.c.fce && h.c.u_fetch.ovr && !h.c.u_fetch.fx; wire [2:0] tc = h.c.u_fetch.tcnt; logic [3:0] nt;
  always_comb begin nt = 0; for (int k = 0; k < 8; k++) if (4'(k) < h.c.u_fetch.hcnt) nt = nt + {3'd0, h.c.u_fetch.hb_m[3'(h.c.u_fetch.hr_p + 3'(k))].tk}; end
  always @(posedge clk) if (!rst) begin
    cyc = cyc + 1;
    if (o1) begin
      ov = ov + 1;
      if (h.c.u_fetch.ov_tk && !h.c.u_fetch.tkn_q && tc == 3) t34 = t34 + 1;
      if (h.c.u_fetch.ov_tk &&  h.c.u_fetch.tkn_q && tc == 4) t44 = t44 + 1;
      if (!h.c.u_fetch.ov_tk && tc == 4) t43 = t43 + 1;
      if (h.c.u_fetch.hcnt == 8) h8 = h8 + 1;
    end
    if (tc == 4) t4 = t4 + 1; if (tc > 4) t5 = t5 + 1; if (nt != {1'b0, tc}) le = le + 1;
    if (rav) rq.push_back(pk(rar, rva)); if (rbv) rq.push_back(pk(rbr, rvb)); if (hav) hq.push_back(pk(har, hva)); if (hbv) hq.push_back(pk(hbr, hvb));
    while (rq.size() != 0 && hq.size() != 0) begin x = rq.pop_front(); g = hq.pop_front(); n = n + 1; if (x !== g) bad = bad + 1; end
    if (hth && !fin) begin fin = 1; res = hthv; end
    if ((fin && hq.size() == 0) || cyc > 4000000) begin
      $display("LIST: tohost=%0d instructions=%0d different=%0d cycles=%0d corrections=%0d list_full_by_correction=%0d replaced_in_full_list=%0d removed_from_full_list=%0d buffer_full=%0d cycles_list_full=%0d list_above_4=%0d list_errors=%0d %s", res, n, bad, cyc, ov, t34, t44, t43, h8, t4, t5, le,
        (fin && res == 1 && bad == 0 && le == 0 && t5 == 0 && t34 > 0) ? "PASS" : "FAIL"); $finish; end
  end
  initial begin
    void'($value$plusargs("IMEM=%s", f)); if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    for (i = 0; i < 8192; i = i + 1) begin h.imem[i] = 32'h13; h.dram[i] = 0; r.imem[i] = 32'h13; r.dram[i] = 0; end
    $readmemh(f, h.imem); $readmemh(f, r.imem); h.lf = 32'h1 + 32'(seed) * 32'h9E37_79B1;
    repeat (4) @(negedge clk); rst = 0;
  end
endmodule
