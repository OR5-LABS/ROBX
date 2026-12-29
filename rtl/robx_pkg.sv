// robx_pkg.sv - types shared by the fetch unit and the core.
`ifndef ROBX_PKG_SV
`define ROBX_PKG_SV
package robx_pkg;
  localparam int unsigned BHTW = 12;        // index bits of each of the two counter banks

  // one instruction in the queue between fetch and decode
  typedef struct packed {
    logic [31:0]     instr;                 // expanded to 32 bits; an illegal 16-bit code stays as it is
    logic [31:1]     pc;
    logic            comp;                  // it was a 16-bit instruction
    logic            ptaken;                // fetch went on at ptgt after it
    logic [31:1]     ptgt;
    logic [BHTW-1:0] bidx;                  // counter that was read for it
    logic [1:0]      ctr;
  } qent_t;

  // predictor entry types
  localparam logic [1:0] BT_NONE = 2'd0, BT_BRANCH = 2'd1, BT_JUMP = 2'd2, BT_RET = 2'd3;

  // reorder buffer
  localparam int unsigned RBW = 4, ROB_N = 1 << RBW;     // 16 entries
  typedef logic [RBW-1:0] tag_t;

  // Result buses: 0 = queue 0 (ALU, branches), 1 = queue 1 (ALU, multiply, divide), 2 = loads.
  // A producer announces its result two clocks before the result register holds it, so that
  // a reader can leave its queue in the next clock.
  typedef struct packed {
    // Announced in this cycle. The places of queue 0 (bits 3:0) and of queue 1 (7:4) announce
    // for themselves when they are selected, so that a reader compares its tag beside the
    // selection and not behind it. Bit 8: multiply or divide of queue 1; bit 9: load.
    logic [9:0]       an_v;
    tag_t [9:0]       an_tag;
    logic [2:0]       aq_v;                 // announced in the last cycle: in the register in the next cycle
    tag_t [2:0]       aq_tag;
    logic [2:0]       w_v;                  // in the result register now
    tag_t [2:0]       w_tag;
    logic [2:0][31:0] w_val;
  } bus_t;

  // which result bus announces tag t?
  function automatic logic [2:0] an_match(input tag_t t, input bus_t b);
    logic [9:0] h;
    for (int i = 0; i < 10; i++) h[i] = b.an_v[i] && (b.an_tag[i] == t);
    an_match = {h[9], |h[8:4], |h[3:0]};
  endfunction

  // operand of a waiting instruction
  typedef struct packed {
    logic        rdy;                       // the instruction may be selected as far as this operand goes
    logic        f1;                        // the value is in result register `bus` in the next cycle
    logic        f2;                        // ... in this cycle
    logic [1:0]  bus;
    tag_t        tag;
    logic [31:0] val;                       // the value, if rdy and neither f1 nor f2
  } opnd_t;
endpackage
`endif
