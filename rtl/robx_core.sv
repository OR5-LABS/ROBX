// ============================================================================
// robx_core.sv - ROBX: RV32IMAC, out-of-order core with a reorder buffer.
// Two instructions per cycle are fetched, renamed and committed; up to three start per cycle.
//
//   F : robx_fetch. Clocked instruction memory, two words per cycle, prediction, queue.
//   D : takes one or two instructions, renames their registers, reads the operands and puts
//       them into the reorder buffer and into one of three queues.
//   S : each queue (robx_rs) selects its oldest instruction whose operands are ready.
//   X : queue 0: ALU, compare unit, jumps      queue 1: ALU, multiplier, divider
//       queue 2: address of loads and stores, in program order
//   W : result registers. They feed the waiting instructions, the newest-value file (nv_*)
//       and the reorder buffer.
//   C : up to two finished instructions leave the reorder buffer in program order and
//       write the register file.
//
// Renaming: for each register, rat_* tells whether its newest value is still being computed
// (and by which reorder buffer entry) or where it is: in the register file or in the
// newest-value memory of one of the three result buses.
//
// Wrong prediction: fetch is corrected from a register right after the branch executed.
// What was dispatched behind the branch is thrown away when the branch leaves the reorder
// buffer; until then nothing new is dispatched. The first instruction of the right path
// needs four cycles to reach D, so this wait is usually hidden.
//
// Stores wait in a queue and write memory after they have left the reorder buffer. A load
// compares its address with all stores in the queue and takes each byte from the youngest
// store that has it, otherwise from memory. Loads from memory are executed speculatively.
// Loads from a device region (IO_REGION) are not: they wait until they are the oldest
// instruction and the store queue is empty, so devices see accesses once and in program order.
//
// CSR and system instructions, FENCE, FENCE.I, atomics, illegal instructions and interrupts
// go alone: they wait until the reorder buffer and the store queue are empty. Nothing else can
// trap (misaligned loads and stores are split in two), so every trap is precise.
// ============================================================================
`include "three_sipp_esr_pkg.sv"
`include "robx_pkg.sv"

module robx_core
  import three_sipp_esr_pkg::*;
  import robx_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000,
  parameter bit          RVC_PAIR  = 1'b1,   // 16-bit instructions can be paired
  parameter bit          IRQ_EN    = 1'b1,   // timer, software and external interrupt
  parameter bit          IMEM_WAIT = 1'b0,   // the input imem_stall is used
  // device regions: bit n stands for the addresses n000_0000 to nFFF_FFFF
  parameter logic [15:0] IO_REGION = 16'h7E7E,
  parameter int unsigned SQ_N      = 4,      // store queue
  parameter int unsigned LQW       = 3,      // log2 of the loads that can wait for memory
  parameter int unsigned BTB_BITS  = 9,
  parameter int unsigned BTB_TAG   = 6,
  parameter int unsigned TAGE_N    = 3,      // tagged predictor tables, 0 (off) to 3; see robx_fetch.sv
  parameter int unsigned TAGE_BITS = 7,
  parameter int unsigned TAGE_H1 = 6, TAGE_H2 = 14, TAGE_H3 = 35,
  parameter bit          TAGE_BIM  = 1'b0
)(
  input  logic              clk,
  input  logic              rst,
  // instruction memory, clocked: data one cycle after the address. While imem_stall is high
  // fetch stands still; the data must be there in the first cycle in which it is low again.
  input  logic              imem_stall,
  output logic              imem_en,       // the two addresses are read in this cycle
  output logic [XLEN-1:0]   imem_addr_e,   // an even word (bit 2 = 0)
  output logic [XLEN-1:0]   imem_addr_o,   // an odd word  (bit 2 = 1)
  input  logic [XLEN-1:0]   imem_rdata_e,
  input  logic [XLEN-1:0]   imem_rdata_o,
  // data memory, read port. A read is accepted in a cycle with dmem_re and dmem_rready.
  // Answers come in order; dmem_rsoon is high for one cycle for each answer, dmem_rdata has
  // it in the cycle after. A memory that always answers in the next cycle connects
  // dmem_rsoon = dmem_re && dmem_rready.
  output logic [XLEN-1:0]   dmem_raddr,    // word address
  output logic              dmem_re,
  input  logic              dmem_rready,
  input  logic              dmem_rsoon,
  input  logic [XLEN-1:0]   dmem_rdata,
  // data memory, write port. A write is accepted in a cycle with dmem_we and dmem_wready;
  // every read accepted in a later cycle must see it.
  output logic [XLEN-1:0]   dmem_waddr,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic              dmem_wready,
  input  logic              irq_timer,
  input  logic              irq_soft,
  input  logic              irq_ext,
  // retired instructions, A before B
  output logic              retA_valid, output logic [XLEN-1:0] retA_pc, retA_instr,
  output logic              retA_rd_we, output logic [4:0] retA_rd, output logic [XLEN-1:0] retA_val,
  output logic              retB_valid, output logic [XLEN-1:0] retB_pc, retB_instr,
  output logic              retB_rd_we, output logic [4:0] retB_rd, output logic [XLEN-1:0] retB_val,
  // state of the reorder buffer, as the custom instructions show it
  output logic [31:0]       sb_busy_mask,
  output logic [31:0]       sb_ooo_count,
  output logic [31:0]       rob_late,
  output logic [31:0]       rob_occupancy,
  output logic [31:0]       rob_commit_id
`ifdef RISCV_DEBUG
  ,
  input  logic              haltreq,
  input  logic              resumereq,
  input  logic              abs_start,     // pulse: one register access while halted
  input  logic              abs_write,
  input  logic [4:0]        abs_regno,
  input  logic [XLEN-1:0]   abs_wdata,
  output logic [XLEN-1:0]   abs_rdata,
  output logic              abs_done,
  output logic              dbg_halted,
  output logic [XLEN-1:0]   dpc_o,
  output logic [XLEN-1:0]   dcsr_o         // cause in bits 8:6
`endif
`ifdef RISCV_FORMAL
  ,
  output logic              rvfi_valid    [0:1],
  output logic [63:0]       rvfi_order    [0:1],
  output logic [31:0]       rvfi_insn     [0:1],
  output logic              rvfi_trap     [0:1],
  output logic              rvfi_halt     [0:1],
  output logic              rvfi_intr     [0:1],
  output logic [1:0]        rvfi_mode     [0:1],
  output logic [1:0]        rvfi_ixl      [0:1],
  output logic [4:0]        rvfi_rs1_addr [0:1],
  output logic [4:0]        rvfi_rs2_addr [0:1],
  output logic [XLEN-1:0]   rvfi_rs1_rdata[0:1],
  output logic [XLEN-1:0]   rvfi_rs2_rdata[0:1],
  output logic [4:0]        rvfi_rd_addr  [0:1],
  output logic [XLEN-1:0]   rvfi_rd_wdata [0:1],
  output logic [XLEN-1:0]   rvfi_pc_rdata [0:1],
  output logic [XLEN-1:0]   rvfi_pc_wdata [0:1],
  output logic [XLEN-1:0]   rvfi_mem_addr [0:1],
  output logic [3:0]        rvfi_mem_rmask[0:1],
  output logic [3:0]        rvfi_mem_wmask[0:1],
  output logic [XLEN-1:0]   rvfi_mem_rdata[0:1],
  output logic [XLEN-1:0]   rvfi_mem_wdata[0:1]
`endif
);
  localparam logic [6:0] OP_AMO = 7'b0101111, OP_CUSTOM0 = 7'b0001011;
  localparam int unsigned LQ_N = 1 << LQW;
  wire fce = !(IMEM_WAIT && imem_stall);     // fetch moves
  assign imem_en = fce;

  // ==========================================================================
  // Decode of one instruction
  // ==========================================================================
  typedef struct packed {
    logic alu;                  // OP, OP-IMM
    logic passb;                // LUI, JAL, JALR, custom: the result is operand b
    logic lui, auipc, jal, jalr, br, load, store, mul, div;
    logic cus, busyq;           // reorder buffer instructions; SBBUSY
    logic ser;                  // goes alone: CSR, system, FENCE, atomics, illegal
    logic csr, ecall, ebreak, mret, fencei, amo, ill;
    logic use1, use2, wr, alt;
  } dec_t;

  function automatic logic csr_exists(input logic [11:0] a);
    casez (a)      // first match wins
      12'h300, 12'h301, 12'h304, 12'h305, 12'h310, 12'h320,        // mstatus misa mie mtvec mstatush mcountinhibit
      12'h340, 12'h341, 12'h342, 12'h343, 12'h344,                 // mscratch mepc mcause mtval mip
      12'hB00, 12'hB02, 12'hB80, 12'hB82,                          // mcycle(h) minstret(h)
      12'hC00, 12'hC02, 12'hC80, 12'hC82,                          // cycle(h) instret(h)
      12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15: csr_exists = 1'b1;   // identification
      12'b1011_?00?_????, 12'b0011_001?_????: csr_exists = (a[4:0] >= 5'd3);   // mhpmcounter(h), mhpmevent 3..31
      default: csr_exists = 1'b0;
    endcase
  endfunction


  // What selects data (use*, passb, alt, auipc, wr) looks at the opcode only: an instruction
  // that turns out to be illegal traps, and nothing it selected is used.
  function automatic dec_t dec(input logic [31:0] i);
    logic [6:0] op; logic [2:0] f3; logic [6:0] f7; logic [4:0] f5;
    logic o_cus, o_lui, o_auipc, o_jal, o_jalr, o_br, o_ld, o_st, o_imm, o_op, o_sys, o_fence, o_amo, f7z, f7s, known, sys_ok, amo_ok, sys0;
    op = i[6:0]; f3 = i[14:12]; f7 = i[31:25]; f5 = i[31:27];
    o_lui = (op == OP_LUI);      o_auipc = (op == OP_AUIPC); o_jal = (op == OP_JAL);     o_jalr = (op == OP_JALR);
    o_br  = (op == OP_BRANCH);   o_ld = (op == OP_LOAD);     o_st = (op == OP_STORE);    o_imm = (op == OP_OPIMM);
    o_op  = (op == OP_OP);       o_sys = (op == OP_SYSTEM);  o_fence = (op == OP_FENCE); o_amo = (op == OP_AMO);
    o_cus = (op == OP_CUSTOM0);
    f7z = (f7 == 7'd0); f7s = (f7 == 7'b0100000);
    dec = '0;
    dec.lui   = o_lui;  dec.auipc = o_auipc;  dec.jal = o_jal;
    dec.jalr  = o_jalr && (f3 == 3'b000);
    dec.br    = o_br && (f3[2:1] != 2'b01);
    dec.load  = o_ld && (f3 != 3'b011) && (f3 < 3'b110);
    dec.store = o_st && (f3 < 3'b011);
    dec.mul   = o_op && (f7 == 7'b0000001) && !f3[2];
    dec.div   = o_op && (f7 == 7'b0000001) &&  f3[2];
    dec.alu   = (o_imm && ((f3[1:0] != 2'b01) || f7z || (f7s && f3[2]))) ||
                (o_op  && (f7z || (f7s && (f3 == 3'b000 || f3 == 3'b101))));
    // reorder buffer instructions: funct3 0 to 5, all unused fields zero
    dec.cus   = o_cus && (f3 <= 3'd5) && (i[31:20] == 12'd0) && (i[19:15] == 5'd0 || f3 == 3'd2);
    dec.busyq = dec.cus && (f3 == 3'd2);
    known     = dec.cus || o_lui || o_auipc || o_jal || dec.jalr || dec.br || dec.load || dec.store || dec.mul || dec.div || dec.alu;
    dec.ser   = !known;
    // system and atomic instructions
    dec.csr    = o_sys && (f3 != 3'b000);
    sys0       = o_sys && (i[19:7] == 13'd0);          // rs1, funct3 and rd must be 0
    dec.ecall  = sys0 && (i[31:20] == 12'h000);
    dec.ebreak = sys0 && (i[31:20] == 12'h001);
    dec.mret   = sys0 && (i[31:20] == 12'h302);
    // a CSR this core does not have, or a write to a read-only one, is illegal; WFI (105) completes at once
    sys_ok = o_sys && ((f3 == 3'b000) ? (dec.ecall || dec.ebreak || dec.mret || (sys0 && i[31:20] == 12'h105))
                     : ((f3 != 3'b100) && csr_exists(i[31:20]) && !((f3[1:0] == 2'b01 || i[19:15] != 5'd0) && i[31:30] == 2'b11)));
    amo_ok = o_amo && (f3 == 3'b010) &&
             ((f5 == 5'b00010 && i[24:20] == 5'd0) ||                      // LR.W
              (f5 == 5'b00011) || (f5 == 5'b00001) ||                      // SC, SWAP
              (f5 == 5'b00000) || (f5 == 5'b00100) ||                      // ADD, XOR
              (f5 == 5'b01100) || (f5 == 5'b01000) ||                      // AND, OR
              (f5 == 5'b10000) || (f5 == 5'b10100) ||                      // MIN, MAX
              (f5 == 5'b11000) || (f5 == 5'b11100));                       // MINU, MAXU
    dec.amo    = amo_ok;
    dec.fencei = o_fence && (f3 == 3'b001);
    dec.ill    = !known && !sys_ok && !amo_ok && !(o_fence && (f3 <= 3'b001));
    // data selection
    dec.passb = o_lui || o_jal || o_jalr || (o_cus && f3 != 3'd2);
    dec.use1  = (o_cus && f3 == 3'd2) || o_jalr || o_br || o_ld || o_st || o_imm || o_op || o_amo || (o_sys && !f3[2] && f3 != 3'b000);
    dec.use2  = o_br || o_st || o_op || (o_amo && f5 != 5'b00010);
    dec.wr    = (o_cus || o_lui || o_auipc || o_jal || o_jalr || o_ld || o_imm || o_op || o_amo || dec.csr) && (i[11:7] != 5'd0);
    dec.alt   = f7[5] && (o_op || (o_imm && f3 == 3'b101));
  endfunction

  // operand b of an instruction that does not use rs2, and the ALU function, from opcode bits
  function automatic logic is_link(input logic [31:0] i);  is_link  = i[6] && i[2]; endfunction           // JAL, JALR
  function automatic logic is_upper(input logic [31:0] i); is_upper = i[4] && i[2]; endfunction           // LUI, AUIPC
  function automatic logic is_arith(input logic [31:0] i); is_arith = i[4] && !i[2]; endfunction          // OP, OP-IMM


  // pc-relative values
  function automatic logic [31:0] imm_i(input logic [31:0] i); imm_i = {{20{i[31]}}, i[31:20]}; endfunction
  function automatic logic [31:0] imm_s(input logic [31:0] i); imm_s = {{20{i[31]}}, i[31:25], i[11:7]}; endfunction
  function automatic logic [31:0] imm_b(input logic [31:0] i); imm_b = {{19{i[31]}}, i[31], i[7], i[30:25], i[11:8], 1'b0}; endfunction
  function automatic logic [31:0] imm_u(input logic [31:0] i); imm_u = {i[31:12], 12'b0}; endfunction
  function automatic logic [31:0] imm_j(input logic [31:0] i); imm_j = {{11{i[31]}}, i[31], i[19:12], i[20], i[30:21], 1'b0}; endfunction


  // operand in X: register or one of the three result registers
  function automatic logic [31:0] mux4(input logic [1:0] s, input logic [31:0] op, w0, w1, w2);
    unique case (s)
      2'd0: mux4 = op;
      2'd1: mux4 = w0;
      2'd2: mux4 = w1;
      default: mux4 = w2;
    endcase
  endfunction
  function automatic logic [1:0] bsel(input opnd_t o); bsel = o.f1 ? o.bus + 2'd1 : 2'd0; endfunction

  // ==========================================================================
  // F
  // ==========================================================================
  logic        rdr_q;
  wire  [31:1] rdr_tgt_q;
  logic        q0v, q1v;
  qent_t       q0, q1;
  logic [1:0]  pop;
  logic [31:1] f_pc;
  logic        t_en, t_comp, t_call, t_cond, t_taken;
  logic [31:1] t_pc, t_tgt;
  logic [1:0]  t_type, t_ctr;
  logic [BHTW-1:0] t_bidx;
  logic        x_push, x_pop;
  logic [31:1] x_link;

  robx_fetch #(.RESET_PC(RESET_PC), .RVC_PAIR(RVC_PAIR), .BTB_BITS(BTB_BITS), .BTB_TAG(BTB_TAG),
    .TAGE_N(TAGE_N), .TAGE_BITS(TAGE_BITS), .TAGE_H1(TAGE_H1), .TAGE_H2(TAGE_H2), .TAGE_H3(TAGE_H3), .TAGE_BIM(TAGE_BIM)) u_fetch (
    .clk, .rst, .ce(fce), .imem_addr_e, .imem_addr_o, .imem_rdata_e, .imem_rdata_o,
    .rdr(rdr_q), .rdr_tgt(rdr_tgt_q), .q0_valid(q0v), .q1_valid(q1v), .q0, .q1, .pop, .f_pc,
    .t_en, .t_pc, .t_comp, .t_type, .t_call, .t_cond, .t_taken, .t_tgt, .t_bidx, .t_ctr,
    .x_push, .x_pop, .x_link);

  // ==========================================================================
  // Buses, reorder buffer state
  // ==========================================================================
  bus_t        bus;
  logic [9:0]  an_v;   tag_t [9:0] an_tag;
  logic [2:0]  sl_v;   tag_t [2:0] sl_tag;   // the same, one for each bus
  logic [2:0]  aq_v;   tag_t [2:0] aq_tag;
  logic [2:0]  w_v;                          // writes a register
  logic [2:0]  w_done;                       // finishes a reorder buffer entry
  tag_t [2:0]  w_tag;
  logic [4:0]  w_rd [0:2];
  logic [2:0][31:0] w_val;
  assign bus = '{an_v: an_v, an_tag: an_tag, aq_v: aq_v, aq_tag: aq_tag, w_v: w_v, w_tag: w_tag, w_val: w_val};

  tag_t        head, tail;
  logic [RBW:0] cnt;
  logic [ROB_N-1:0] vld, done, mis, two;     // two: the store needs two places in the store queue
  logic        flush_d, flush_q;             // a wrongly predicted branch leaves the reorder buffer
  logic        mis_pend;                     // ... has executed and waits for that
  logic        s_busy;                       // an instruction that goes alone is under way
  logic        dbg_freeze, dbg_mode, dbg_resume_now;
  logic [31:1] dpc;
  logic        st_fin; tag_t st_fin_tag; logic st_fin_two;
  logic        x0_mis;                       // the branch in X was predicted wrongly
  logic [2:0]  sq_cnt;
  logic [LQW:0] lq_cnt;

  // ==========================================================================
  // D : decode, rename, operands, dispatch
  // ==========================================================================
  logic        irq_req;
  logic [3:0]  irq_cause;
  wire         irq_pend = IRQ_EN && irq_req;
  wire         blk      = rdr_q || mis_pend || flush_q || s_busy || dbg_freeze || !fce;

  dec_t dA, dB;
  assign dA     = dec(q0.instr);
  assign dB     = dec(q1.instr);
  wire [4:0] rdA = q0.instr[11:7], rdB = q1.instr[11:7];

  // ---- register file and newest-value memories ----------------------------------
  logic [31:0]      rat_busy;                // the newest value is still being computed
  tag_t             rat_tag [0:31];          // ... by this entry
  logic [1:0]       rat_loc [0:31];          // 0: register file, k: newest-value memory k-1
  logic [4:0]  rf_ra [0:3];
  logic [31:0] rf_rd [0:3];
  logic        cA_v, cB_v, cA_we, cB_we;     // retired in the last cycle
  logic [4:0]  cA_rd, cB_rd;
  logic [31:0] cA_val, cB_val;
  logic        cA_ser;                       // the result of an instruction that went alone
  logic        rf_wea;
  logic [4:0]  rf_waa;
  logic [31:0] rf_wda;
`ifdef RISCV_DEBUG
  wire dbg_do = dbg_mode && abs_start;
  assign rf_ra[0] = dbg_mode ? abs_regno : q0.instr[19:15];
  assign rf_wea   = (cA_v && cA_we) || (dbg_do && abs_write && abs_regno != 5'd0);
  assign rf_waa   = dbg_mode ? abs_regno : cA_rd;
  assign rf_wda   = dbg_mode ? abs_wdata : cA_val;
`else
  assign rf_ra[0] = q0.instr[19:15];
  assign rf_wea   = cA_v && cA_we;
  assign rf_waa   = cA_rd;
  assign rf_wda   = cA_val;
`endif
  assign rf_ra[1] = q0.instr[24:20];
  assign rf_ra[2] = q1.instr[19:15];
  assign rf_ra[3] = q1.instr[24:20];
  robx_regfile u_rf (.clk, .ra(rf_ra), .rd(rf_rd), .wea(rf_wea), .web(cB_v && cB_we), .waa(rf_waa), .wab(cB_rd),
                     .wda(rf_wda), .wdb(cB_val));

  // which registers get their newest value now
  logic [2:0][31:0] nv_hit;
  always_comb for (int k = 0; k < 3; k++) for (int r = 0; r < 32; r++)
    nv_hit[k][r] = w_v[k] && rat_busy[r] && (rat_tag[r] == w_tag[k]);
  logic [31:0] nv_rd [0:2][0:3];
  generate for (genvar k = 0; k < 3; k++) begin : g_nv
    (* ram_style = "distributed" *) logic [31:0] m [0:31];
    always_ff @(posedge clk) if (|nv_hit[k]) m[w_rd[k]] <= w_val[k];
    for (genvar p = 0; p < 4; p++) begin : g_p
      assign nv_rd[k][p] = m[rf_ra[p]];
    end
  end endgenerate

  // ---- the four register operands ------------------------------------------------------
  wire [3:0] d_use = {dB.use2, dB.use1, dA.use2, dA.use1};
  opnd_t d_op [0:3];                         // as if the register was used
  always_comb for (int k = 0; k < 4; k++) begin
    logic b; tag_t t; logic [1:0] l; logic [2:0] man, maq, mw;
    b = rat_busy[rf_ra[k]]; t = rat_tag[rf_ra[k]]; l = rat_loc[rf_ra[k]];
    man = an_match(t, bus) & {3{b}};
    for (int j = 0; j < 3; j++) begin
      maq[j] = b && bus.aq_v[j] && (bus.aq_tag[j] == t);
      mw[j]  = b && bus.w_v[j]  && (bus.w_tag[j]  == t);
    end
    d_op[k].rdy = !b || (|man) || (|maq) || (|mw);
    d_op[k].f1  = |man;
    d_op[k].f2  = |maq;
    d_op[k].bus = {man[2] | maq[2], man[1] | maq[1]};
    d_op[k].tag = t;
    d_op[k].val = ({32{!b && l == 2'd0}} & rf_rd[k]) | ({32{!b && l == 2'd1}} & nv_rd[0][k]) |
                  ({32{!b && l == 2'd2}} & nv_rd[1][k]) | ({32{!b && l == 2'd3}} & nv_rd[2][k]) |
                  ({32{mw[0]}} & w_val[0]) | ({32{mw[1]}} & w_val[1]) | ({32{mw[2]}} & w_val[2]);
  end
  function automatic opnd_t known(input logic [31:0] v);
    known = '{rdy: 1'b1, f1: 1'b0, f2: 1'b0, bus: 2'd0, tag: '0, val: v};
  endfunction
  function automatic opnd_t waitfor(input tag_t t);
    waitfor = '{rdy: 1'b0, f1: 1'b0, f2: 1'b0, bus: 2'd0, tag: t, val: 32'd0};
  endfunction

  // ---- immediate values, reorder buffer state for the custom instructions ---------------------
  wire [31:0] pcimmA = {q0.pc, 1'b0} + (q0.instr[3] ? imm_j(q0.instr) : imm_b(q0.instr));
  wire [31:0] pcimmB = {q1.pc, 1'b0} + (q1.instr[3] ? imm_j(q1.instr) : imm_b(q1.instr));
  wire [31:0] seqA   = {q0.pc, 1'b0} + (q0.comp ? 32'd2 : 32'd4);
  wire [31:0] seqB   = {q1.pc, 1'b0} + (q1.comp ? 32'd2 : 32'd4);
  logic [31:0] cus_val;
  always_comb unique case (q0.instr[14:12])
    3'd0:    cus_val = rat_busy;
    3'd1:    cus_val = sb_ooo_count;
    3'd3:    cus_val = rob_late;
    3'd4:    cus_val = rob_occupancy;
    default: cus_val = rob_commit_id;
  endcase
  wire is_cusA = (q0.instr[6:2] == 5'b00010);
  wire [31:0] bvalA  = is_cusA ? cus_val : is_link(q0.instr) ? seqA : is_upper(q0.instr) ? imm_u(q0.instr) : imm_i(q0.instr);
  wire [31:0] bvalB  = is_link(q1.instr) ? seqB : is_upper(q1.instr) ? imm_u(q1.instr) : imm_i(q1.instr);

  // ---- which instructions are taken, and into which queue ------------------------------------------
  logic [2:0]  rs_room1, rs_room2;
  logic [2:0]  rs_cnt [0:2];
  wire cfA   = dA.br || dA.jal || dA.jalr;
  wire cfB   = dB.br || dB.jal || dB.jalr;
  wire memA  = dA.load || dA.store;
  wire memB  = dB.load || dB.store;
  wire phA   = q0.ptaken && !cfA;            // predicted as a jump, but it is none: fetch is corrected from here
  wire phB   = q1.ptaken && !cfB;
  // ALU instructions go where fewer wait
  wire less1 = (rs_cnt[1] < rs_cnt[0]);
  wire to0A  = cfA || dA.cus;
  wire to1A  = dA.mul || dA.div;
  wire [1:0] qA = memA ? 2'd2 : (to1A || (!to0A && less1)) ? 2'd1 : 2'd0;
  wire to0B  = cfB;
  wire to1B  = dB.mul || dB.div;
  wire alt1  = (qA == 2'd0) ? 1'b1 : (qA == 2'd1) ? 1'b0 : less1;
  wire [1:0] qB = memB ? 2'd2 : (to1B || (!to0B && alt1)) ? 2'd1 : 2'd0;
  wire rob1  = (cnt != (RBW+1)'(ROB_N));
  wire rob2  = (cnt <= (RBW+1)'(ROB_N - 2));
  wire all_idle = (cnt == '0) && (sq_cnt == '0) && (lq_cnt == '0);     // also no killed load on the way
  wire go    = q0v && !blk && !irq_pend;
  wire dspA  = go && !dA.ser && rob1 && rs_room1[qA];
  wire dspB  = dspA && q1v && !phA && !phB && !dB.ser && !dB.cus && rob2 && ((qB == qA) ? rs_room2[qB] : rs_room1[qB]);
  wire serA  = go && dA.ser && all_idle;
  wire take_irq = irq_pend && q0v && !blk && all_idle;
  assign pop = {dspB, (dspA || serA) && !dspB};

  // ---- operands and payloads ----------------------------------------------------------------------
  opnd_t oA_a, oA_b, oB_a, oB_b;
  wire dep1B = dA.wr && (rf_ra[2] == rdA), dep2B = dA.wr && (rf_ra[3] == rdA);
  assign oA_a = dA.use1 && !dA.busyq ? d_op[0] : known(dA.busyq ? rat_busy : {q0.pc, 1'b0});
  assign oA_b = dA.use2 ? d_op[1] : dA.busyq ? d_op[0] : known(bvalA);
  assign oB_a = dB.use1 ? (dep1B ? waitfor(tail) : d_op[2]) : known({q1.pc, 1'b0});
  assign oB_b = dB.use2 ? (dep2B ? waitfor(tail) : d_op[3]) : known(bvalB);

  // ALU function, decoded: u_add, u_sh, u_lg select the result (none: SLT, SLTU)
  typedef struct packed { logic [2:0] op; logic alt, add, sh, lg, sub, left; } aop_t;
  function automatic aop_t mka(input logic [2:0] op, input logic alt);
    mka = '{op: op, alt: alt, add: op == 3'd0, sh: op[1:0] == 2'b01, lg: op[2] && op[1:0] != 2'b01,
            sub: op[2:1] == 2'b01 || alt, left: !op[2]};
  endfunction
  typedef struct packed {
    aop_t aop; logic passb, bit0;
    logic cf, br, jal, jalr, ptaken, call, ret, comp;
    logic [2:0] f3;
    logic [31:1] pc, ptgt, tgt, seq;
    logic [11:0] imm;
    logic [BHTW-1:0] bidx; logic [1:0] ctr;
    logic [4:0] rd;
  } pay0_t;
  typedef struct packed {
    aop_t aop; logic passb;
    logic [2:0] f3;
    logic [4:0] rd;
  } pay1_t;
  typedef struct packed {
    logic load, uns; logic [1:0] mw;
    logic [11:0] imm;
    logic [4:0] rd;
  } pay2_t;
  function automatic pay0_t mk0(input qent_t q, input dec_t d, input logic [31:0] tgt, seq);
    logic lrs, lrd;
    lrs = (q.instr[19:15] == 5'd1) || (q.instr[19:15] == 5'd5);
    lrd = (q.instr[11:7]  == 5'd1) || (q.instr[11:7]  == 5'd5);
    mk0 = '{aop: mka(d.busyq ? 3'b101 : is_arith(q.instr) ? q.instr[14:12] : 3'b000, d.alt), passb: d.passb, bit0: d.busyq,
            cf: d.br || d.jal || d.jalr, br: d.br, jal: d.jal, jalr: d.jalr, ptaken: q.ptaken,
            call: (d.jal || d.jalr) && lrd, ret: d.jalr && lrs && !lrd, comp: q.comp, f3: q.instr[14:12],
            pc: q.pc, ptgt: q.ptgt, tgt: tgt[31:1], seq: seq[31:1], imm: q.instr[31:20], bidx: q.bidx, ctr: q.ctr, rd: q.instr[11:7]};
  endfunction
  function automatic pay1_t mk1(input qent_t q, input dec_t d);
    mk1 = '{aop: mka(is_arith(q.instr) ? q.instr[14:12] : 3'b000, d.alt), passb: d.passb, f3: q.instr[14:12], rd: q.instr[11:7]};
  endfunction
  function automatic pay2_t mk2(input qent_t q, input dec_t d);
    mk2 = '{load: !d.store, uns: q.instr[14], mw: q.instr[13:12],
            imm: d.store ? {q.instr[31:25], q.instr[11:7]} : d.amo ? 12'd0 : q.instr[31:20], rd: q.instr[11:7]};
  endfunction
  tag_t  in_tag [0:1];
  logic  in_we  [0:1];
  opnd_t in_a   [0:1];
  opnd_t in_b   [0:1];
  pay0_t in_p0  [0:1];
  pay1_t in_p1  [0:1];
  pay2_t in_p2  [0:1];
  opnd_t in_m   [0:1];                       // store data; a load does not wait for it
  logic  ord0   [0:1];
  logic  ord1   [0:1];
  logic  ordm   [0:1];
  logic [1:0] kind0 [0:1];
  logic [1:0] kind1 [0:1];
  logic [2:0][1:0] in_v, in_q;
  // the read of an atomic goes through the load queue like a load, without a destination
  wire amo_ld = serA && dA.amo && (q0.instr[31:27] != 5'b00011);
  always_comb begin
    in_tag[0] = tail;       in_tag[1] = tail + tag_t'(1);
    in_we[0]  = dA.wr && !dA.ser; in_we[1] = dB.wr;
    in_a[0] = oA_a; in_a[1] = oB_a; in_b[0] = oA_b; in_b[1] = oB_b;
    in_m[0] = dA.store ? oA_b : known(32'd0); in_m[1] = dB.store ? oB_b : known(32'd0);
    in_p0[0] = mk0(q0, dA, pcimmA, seqA); in_p0[1] = mk0(q1, dB, pcimmB, seqB);
    in_p1[0] = mk1(q0, dA); in_p1[1] = mk1(q1, dB);
    in_p2[0] = mk2(q0, dA); in_p2[1] = mk2(q1, dB);
    ord0[0] = cfA; ord0[1] = cfB; ord1[0] = 1'b0; ord1[1] = 1'b0; ordm[0] = 1'b1; ordm[1] = 1'b1;
    kind0[0] = 2'd0; kind0[1] = 2'd0;
    kind1[0] = {dA.div, dA.mul}; kind1[1] = {dB.div, dB.mul};      // 0 ALU, 1 multiply, 2 divide
    for (int k = 0; k < 3; k++) in_v[k] = {dspB && qB == 2'(k), dspA && qA == 2'(k)};
    in_v[2][0] = (dspA && qA == 2'd2) || amo_ld;
    for (int k = 0; k < 3; k++) in_q[k] = {qB == 2'(k), qA == 2'(k)};
    if (dA.amo) for (int k = 0; k < 3; k++) in_q[k][0] = (k == 2);
  end

  // ==========================================================================
  // S : queues
  // ==========================================================================
  wire        clr = rst || flush_q;
  logic [2:0] sel_v, sel_we;
  tag_t       sel_tag [0:2];
  opnd_t      sel_a [0:2];
  opnd_t      sel_b [0:2];
  pay0_t      sel_p0; pay1_t sel_p1; pay2_t sel_p2;
  logic [1:0] sel_k1;
  logic       m_hold, div_act, div_inj, x1_mul;
  robx_rs #(.PW($bits(pay0_t))) u_q0 (.clk, .clr, .bus, .in_v(in_v[0]), .in_q(in_q[0]), .in_tag, .in_we, .in_ord(ord0), .in_kind(kind0), .in_a, .in_b, .in_pay(in_p0),
    .room1(rs_room1[0]), .room2(rs_room2[0]), .cnt(rs_cnt[0]), .kind_ok(4'b1111), .an_v(an_v[3:0]), .an_tag(an_tag[3:0]), .sel_v(sel_v[0]), .sel_tag(sel_tag[0]), .sel_we(sel_we[0]),
    .sel_kind(), .sel_a(sel_a[0]), .sel_b(sel_b[0]), .sel_pay(sel_p0));
  // The result register of queue 1 takes an ALU result, a product or a quotient. A product comes
  // one cycle later than an ALU result: behind a multiply no ALU instruction starts.
  robx_rs #(.PW($bits(pay1_t))) u_q1 (.clk, .clr, .bus, .in_v(in_v[1]), .in_q(in_q[1]), .in_tag, .in_we, .in_ord(ord1), .in_kind(kind1), .in_a, .in_b, .in_pay(in_p1),
    .room1(rs_room1[1]), .room2(rs_room2[1]), .cnt(rs_cnt[1]), .kind_ok({1'b0, !div_act, 1'b1, !x1_mul && !div_inj}), .an_v(an_v[7:4]), .an_tag(an_tag[7:4]),
    .sel_v(sel_v[1]), .sel_tag(sel_tag[1]), .sel_we(sel_we[1]),
    .sel_kind(sel_k1), .sel_a(sel_a[1]), .sel_b(sel_b[1]), .sel_pay(sel_p1));
  robx_rs #(.PW($bits(pay2_t))) u_q2 (.clk, .clr, .bus, .in_v(in_v[2]), .in_q(in_q[2]), .in_tag, .in_we, .in_ord(ordm), .in_kind(kind0), .in_a, .in_b(in_m), .in_pay(in_p2),
    .room1(rs_room1[2]), .room2(rs_room2[2]), .cnt(rs_cnt[2]), .kind_ok({4{!m_hold}}), .an_v(), .an_tag(), .sel_v(sel_v[2]), .sel_tag(sel_tag[2]), .sel_we(sel_we[2]),
    .sel_kind(), .sel_a(sel_a[2]), .sel_b(sel_b[2]), .sel_pay(sel_p2));

  // ==========================================================================
  // X, queue 0 : ALU and control transfers
  // ==========================================================================
  logic        x0_v, x0_we;
  tag_t        x0_tag;
  logic [31:0] x0_a, x0_b;
  logic [1:0]  x0_sa, x0_sb;
  pay0_t       x0_p;
  always_ff @(posedge clk) begin
    x0_v <= sel_v[0] && !clr;
    x0_we <= sel_we[0]; x0_tag <= sel_tag[0]; x0_p <= sel_p0;
    x0_a <= sel_a[0].val; x0_b <= sel_b[0].val; x0_sa <= bsel(sel_a[0]); x0_sb <= bsel(sel_b[0]);
  end
  assign sl_v[0] = sel_v[0] && sel_we[0], sl_tag[0] = sel_tag[0];
  wire [31:0] a0 = mux4(x0_sa, x0_a, w_val[0], w_val[1], w_val[2]);
  wire [31:0] b0 = mux4(x0_sb, x0_b, w_val[0], w_val[1], w_val[2]);
  logic [31:0] y0;
  robx_alu u_alu0 (.op(x0_p.aop.op), .alt(x0_p.aop.alt), .bit0(x0_p.bit0), .u_add(x0_p.aop.add), .u_sh(x0_p.aop.sh), .u_lg(x0_p.aop.lg),
    .sub(x0_p.aop.sub), .left(x0_p.aop.left), .a(x0_p.passb ? 32'd0 : a0), .b(b0), .y(y0));

  wire [31:0] jsum = a0 + {{20{x0_p.imm[11]}}, x0_p.imm};
  wire cmp_eq  = (a0 == b0);
  wire cmp_ltu = (a0 < b0);
  wire cmp_lt  = (a0[31] != b0[31]) ? a0[31] : cmp_ltu;
  logic br_tk;
  always_comb unique case (x0_p.f3[2:1])
    2'b00:   br_tk = cmp_eq  ^ x0_p.f3[0];
    2'b10:   br_tk = cmp_lt  ^ x0_p.f3[0];
    default: br_tk = cmp_ltu ^ x0_p.f3[0];
  endcase
  // was the fetch right? Branches execute in program order, so the first wrong one is the oldest.
  wire        cf_taken = x0_p.br ? br_tk : (x0_p.jal || x0_p.jalr);
  wire        tgt_ok   = (x0_p.ptgt == x0_p.tgt);
  wire        cf_mis   = (x0_p.jal  && !(x0_p.ptaken && tgt_ok)) ||
                         (x0_p.br   && (br_tk ? !(x0_p.ptaken && tgt_ok) : x0_p.ptaken)) ||
                         (x0_p.jalr && !(x0_p.ptaken && x0_p.ptgt == jsum[31:1]));
  wire [31:1] cf_next  = x0_p.jalr ? jsum[31:1] : (x0_p.jal || br_tk) ? x0_p.tgt : x0_p.seq;
  wire        x0_cf    = x0_v && x0_p.cf && !mis_pend && !flush_q;       // counts only on the right path
  assign      x0_mis   = x0_cf && cf_mis;

  logic w0_mis, w0_tk;
  always_ff @(posedge clk) begin
    w_done[0] <= x0_v && !clr;
    w_v[0]    <= x0_v && x0_we && !clr;
    w_tag[0]  <= x0_tag; w_rd[0] <= x0_p.rd; w_val[0] <= y0;
    w0_mis    <= x0_mis; w0_tk <= x0_p.br && br_tk;
    if (clr) mis_pend <= 1'b0; else if (x0_mis) mis_pend <= 1'b1; else if (flush_d) mis_pend <= 1'b0;
  end

  // ==========================================================================
  // X, queue 1 : ALU, multiplier, divider
  // ==========================================================================
  logic        x1_v, x1_we, x1_div;
  tag_t        x1_tag;
  logic [31:0] x1_a, x1_b;
  logic [1:0]  x1_sa, x1_sb;
  pay1_t       x1_p;
  always_ff @(posedge clk) begin
    x1_v   <= sel_v[1] && sel_k1 == 2'd0 && !clr;
    x1_mul <= sel_v[1] && sel_k1 == 2'd1 && !clr;
    x1_div <= sel_v[1] && sel_k1 == 2'd2 && !clr;
    x1_we <= sel_we[1]; x1_tag <= sel_tag[1]; x1_p <= sel_p1;
    x1_a <= sel_a[1].val; x1_b <= sel_b[1].val; x1_sa <= bsel(sel_a[1]); x1_sb <= bsel(sel_b[1]);
  end
  wire [31:0] a1 = mux4(x1_sa, x1_a, w_val[0], w_val[1], w_val[2]);
  wire [31:0] b1 = mux4(x1_sb, x1_b, w_val[0], w_val[1], w_val[2]);
  logic [31:0] y1;
  robx_alu u_alu1 (.op(x1_p.aop.op), .alt(x1_p.aop.alt), .bit0(1'b0), .u_add(x1_p.aop.add), .u_sh(x1_p.aop.sh), .u_lg(x1_p.aop.lg),
    .sub(x1_p.aop.sub), .left(x1_p.aop.left), .a(x1_p.passb ? 32'd0 : a1), .b(b1), .y(y1));

  // multiplier: partial products at the end of X, sum in the next cycle
  wire               mul_sa = (x1_p.f3[1:0] == 2'b01) || (x1_p.f3[1:0] == 2'b10);
  wire               mul_sb = (x1_p.f3[1:0] == 2'b01);
  wire signed [16:0] mul_ah = {mul_sa & a1[31], a1[31:16]};
  wire signed [16:0] mul_bh = {mul_sb & b1[31], b1[31:16]};
  wire signed [16:0] mul_al = {1'b0, a1[15:0]};
  wire signed [16:0] mul_bl = {1'b0, b1[15:0]};
  (* use_dsp = "yes" *) logic signed [33:0] mul_ll, mul_lh, mul_hl, mul_hh;
  logic        m2_v, m2_we, m2_hi;
  tag_t        m2_tag;
  logic [4:0]  m2_rd;
  always_ff @(posedge clk) begin
    mul_ll <= mul_al * mul_bl; mul_lh <= mul_al * mul_bh;
    mul_hl <= mul_ah * mul_bl; mul_hh <= mul_ah * mul_bh;
    m2_v   <= x1_mul && !clr;
    m2_we  <= x1_we; m2_tag <= x1_tag; m2_rd <= x1_p.rd; m2_hi <= (x1_p.f3[1:0] != 2'b00);
  end
  wire signed [34:0] mul_mid = mul_lh + mul_hl;
  wire        [63:0] mul_p   = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};
  wire        [31:0] mul_res = m2_hi ? mul_p[63:32] : mul_p[31:0];

  // divider: one at a time. Its result waits until the result register is free.
  logic        div_done, div_pend, div_we, x1_dres;
  tag_t        div_tag;
  logic [4:0]  div_rd;
  logic [31:0] div_result;
  robx_div u_div (.clk, .rst(clr), .ce(1'b1), .start(x1_div), .is_signed(!x1_p.f3[0]), .is_rem(x1_p.f3[1]),
                  .a(a1), .b(b1), .busy(), .done(div_done), .result(div_result));
  assign div_inj = div_pend && !x1_mul;
  always_ff @(posedge clk) begin
    if (clr) begin div_act <= 1'b0; div_pend <= 1'b0; x1_dres <= 1'b0; end
    else begin
      if (sel_v[1] && sel_k1 == 2'd2) div_act <= 1'b1; else if (x1_dres) div_act <= 1'b0;
      if (div_done) div_pend <= 1'b1; else if (div_inj) div_pend <= 1'b0;
      x1_dres <= div_inj;
    end
    if (x1_div) begin div_tag <= x1_tag; div_we <= x1_we; div_rd <= x1_p.rd; end
  end
  assign an_v[8]   = (x1_mul && x1_we) || (div_inj && div_we);
  assign an_tag[8] = x1_mul ? x1_tag : div_tag;
  assign sl_v[1]   = (sel_v[1] && sel_k1 == 2'd0 && sel_we[1]) || an_v[8];
  assign sl_tag[1] = (x1_mul || div_inj) ? an_tag[8] : sel_tag[1];
  always_ff @(posedge clk) begin
    w_done[1] <= (x1_v || m2_v || x1_dres) && !clr;
    w_v[1]    <= ((x1_v && x1_we) || (m2_v && m2_we) || (x1_dres && div_we)) && !clr;
    w_tag[1]  <= m2_v ? m2_tag : x1_dres ? div_tag : x1_tag;
    w_rd[1]   <= m2_v ? m2_rd  : x1_dres ? div_rd  : x1_p.rd;
    w_val[1]  <= m2_v ? mul_res : x1_dres ? div_result : y1;
  end

  // ==========================================================================
  // X, queue 2 : address, store queue, loads
  // ==========================================================================
  logic        m_v, m_we, m_ld, m_uns, m_beat2;
  logic [1:0]  m_mw, m_sa, m_sb;
  tag_t        m_tag;
  logic [4:0]  m_rd;
  logic [31:0] m_base, m_sd, m_imm;
  wire [31:0]  base = mux4(m_sa, m_base, w_val[0], w_val[1], w_val[2]);
  wire [31:0]  sd   = mux4(m_sb, m_sd,   w_val[0], w_val[1], w_val[2]);
  wire [31:0]  agu  = base + m_imm;
  wire [1:0]   off  = agu[1:0];
  wire         lq_full = lq_cnt[LQW], sq_full = (sq_cnt == 3'(SQ_N));
  // an access that crosses a word boundary takes a second cycle here
  // (m_xt: for each value of the low two bits of the base, prepared when the instruction leaves the queue)
  logic [3:0]  m_xt;
  wire         xing  = m_xt[base[1:0]];
  // Can this be a device? Decided from the base register and the sign of the offset, in time for
  // the wake-up of the readers. A base less than 16 MB in front of a device region with a positive
  // offset, or less than 16 MB behind one with a negative offset, counts as a device as well.
  wire [3:0]   rgn   = base[31:28];
  wire         m_dev = IO_REGION[rgn] || (m_imm[31] ? IO_REGION[rgn - 4'd1] && !(|base[27:24])
                                                    : IO_REGION[rgn + 4'd1] &&  (&base[27:24]));
  logic        dev_ok;                       // the load in X is the oldest instruction, no store waits
  wire         ld_ok = !lq_full && (!m_dev || dev_ok);
  wire         m_acc = m_v && (m_ld ? (dmem_rready && ld_ok) : !sq_full);
  assign       m_hold = m_v && (!m_acc || xing);
  assign       dmem_re    = m_v && m_ld && ld_ok;
  assign       dmem_raddr = {agu[31:2], 2'b00};
  always_ff @(posedge clk) begin
    dev_ok <= m_v && m_hold && !clr && (s_busy || (vld[m_tag] && m_tag == head)) && (sq_cnt == 3'd0);
    if (clr) m_v <= 1'b0;
    else if (!m_hold) m_v <= sel_v[2];
    if (m_hold) begin                        // stays: keep the operands
      m_base <= base; m_sd <= sd; m_sa <= 2'd0; m_sb <= 2'd0;
      if (m_acc) begin m_beat2 <= 1'b1; m_xt <= 4'd0; m_imm <= m_imm + 32'd4; end
    end else begin
      m_we <= sel_we[2]; m_ld <= sel_p2.load; m_uns <= sel_p2.uns; m_mw <= sel_p2.mw; m_tag <= sel_tag[2]; m_rd <= sel_p2.rd;
      m_base <= sel_a[2].val; m_sd <= sel_b[2].val; m_sa <= bsel(sel_a[2]); m_sb <= bsel(sel_b[2]);
      m_imm <= {{20{sel_p2.imm[11]}}, sel_p2.imm}; m_beat2 <= 1'b0;
      for (int i = 0; i < 4; i++) begin
        automatic logic [1:0] o = 2'(i) + sel_p2.imm[1:0];
        m_xt[i] <= (sel_p2.mw == 2'd2 && o != 2'b00) || (sel_p2.mw == 2'd1 && o == 2'b11);
      end
    end
  end

  // ---- store queue: place 0 is the oldest. Place `sq_gone` keeps the store that has just left,
  //      for a load that was compared while it was still there. ------------------------------------
  typedef struct packed { logic [31:2] a; logic [3:0] be; logic [31:0] d; } sqe_t;
  sqe_t        sq [0:SQ_N-1];
  sqe_t        sq_gone;
  logic [2:0]  sq_nc;                        // so many have left the reorder buffer
  logic [2:0]  sq_com;                       // so many leave it now
  wire [31:0]  st_raw = (m_mw == 2'd0) ? {24'b0, sd[7:0]} : (m_mw == 2'd1) ? {16'b0, sd[15:0]} : sd;
  wire [63:0]  st_win = {32'b0, st_raw} << {off, 3'b000};
  wire [7:0]   be_win = ((m_mw == 2'd0) ? 8'h01 : (m_mw == 2'd1) ? 8'h03 : 8'h0F) << off;
  sqe_t        sq_in;
  assign sq_in = '{a: agu[31:2], be: m_beat2 ? be_win[7:4] : be_win[3:0], d: m_beat2 ? st_win[63:32] : st_win[31:0]};
  wire         sq_push = m_acc && !m_ld && !flush_q;
  logic        s_wr; logic [31:0] s_a, s_wd;
  wire         sq_pop  = (sq_nc != 3'd0) && dmem_wready;
  assign dmem_we    = (sq_nc != 3'd0) || s_wr;
  assign dmem_waddr = s_wr ? {s_a[31:2], 2'b00} : {sq[0].a, 2'b00};
  assign dmem_be    = s_wr ? 4'b1111 : sq[0].be;
  assign dmem_wdata = s_wr ? s_wd : sq[0].d;
  wire [2:0]   sq_put = sq_cnt - {2'b0, sq_pop};
  always_ff @(posedge clk) begin
    if (rst) begin sq_cnt <= '0; sq_nc <= '0; end
    else begin
      sq_nc  <= sq_nc + sq_com - {2'b0, sq_pop};
      sq_cnt <= flush_q ? sq_nc - {2'b0, sq_pop} : sq_cnt + {2'b0, sq_push} - {2'b0, sq_pop};
    end
    if (sq_pop) begin
      sq_gone <= sq[0];
      for (int i = 0; i < SQ_N - 1; i++) sq[i] <= sq[i+1];
    end
    if (sq_push) sq[sq_put[$clog2(SQ_N)-1:0]] <= sq_in;
    st_fin <= m_acc && !m_ld && !xing && !clr; st_fin_tag <= m_tag; st_fin_two <= m_beat2;
  end

  // ---- loads that wait for memory --------------------------------------------------------------
  typedef struct packed { logic we, uns, two, last, kill; logic [1:0] mw, off; tag_t tag; logic [4:0] rd; } lqe_t;
  lqe_t        lq [0:LQ_N-1];
  logic [3:0]  lq_fm [0:LQ_N-1];             // bytes that come from the store queue
  logic [31:0] lq_fd [0:LQ_N-1];
  logic [LQW-1:0] lq_w, lq_r, lv_i;
  logic        lv_v;                         // a load was accepted in the last cycle
  logic [SQ_N:0] lv_m;                       // its matches: bit 0 sq_gone, bit i+1 place i
  wire         lq_push = dmem_re && dmem_rready;
  lqe_t        lq_in, lq_out;
  assign lq_in = '{we: m_we, uns: m_uns, two: m_beat2, last: !xing, kill: flush_q, mw: m_mw, off: off, tag: m_tag, rd: m_rd};
  wire         lq_byp = (lq_cnt == '0);      // the answer belongs to the load accepted in this cycle
  assign lq_out = lq_byp ? lq_in : lq[lq_r];
  logic [SQ_N-1:0] sq_eq;
  always_comb for (int i = 0; i < SQ_N; i++) sq_eq[i] = (3'(i) < sq_cnt) && (sq[i].a == agu[31:2]);
  // youngest store for each byte
  logic [3:0]  fl_m;
  logic [31:0] fl_d;
  always_comb begin
    fl_m = '0; fl_d = '0;
    for (int b = 0; b < 4; b++) begin
      logic [SQ_N:0] h, g;
      h[0] = lv_m[0] && sq_gone.be[b];
      for (int i = 0; i < SQ_N; i++) h[i+1] = lv_m[i+1] && sq[i].be[b];
      for (int i = 0; i <= SQ_N; i++) begin
        g[i] = h[i];
        for (int j = i + 1; j <= SQ_N; j++) if (h[j]) g[i] = 1'b0;
      end
      fl_m[b] = |h;
      if (g[0]) fl_d[8*b +: 8] = fl_d[8*b +: 8] | sq_gone.d[8*b +: 8];
      for (int i = 0; i < SQ_N; i++) if (g[i+1]) fl_d[8*b +: 8] = fl_d[8*b +: 8] | sq[i].d[8*b +: 8];
    end
  end
  // the answer: r_* describe the load whose data is on dmem_rdata
  logic        r_v, r_live;
  lqe_t        r;
  logic [3:0]  r_fm;
  logic [31:0] r_fd, ld_w0;
  assign an_v[9]   = dmem_rsoon && lq_out.we && lq_out.last && !lq_out.kill && !flush_q;
  assign an_tag[9] = lq_out.tag;
  assign sl_v[2]   = an_v[9], sl_tag[2] = lq_out.tag;
  always_ff @(posedge clk) begin
    if (rst) begin lq_cnt <= '0; lq_w <= '0; lq_r <= '0; lv_v <= 1'b0; r_v <= 1'b0; end
    else begin
      lq_cnt <= lq_cnt + {{LQW{1'b0}}, lq_push} - {{LQW{1'b0}}, dmem_rsoon};
      if (lq_push) lq_w <= lq_w + 1'b1;
      if (dmem_rsoon) lq_r <= lq_r + 1'b1;
      lv_v <= lq_push;
      r_v  <= dmem_rsoon && !lq_out.kill && !flush_q;
    end
    if (lq_push) lq[lq_w] <= lq_in;
    if (flush_q) for (int i = 0; i < LQ_N; i++) lq[i].kill <= 1'b1;
    lv_i <= lq_w;
    lv_m <= sq_pop ? {1'b0, sq_eq} : {sq_eq, 1'b0};
    if (lv_v) begin lq_fm[lv_i] <= fl_m; lq_fd[lv_i] <= fl_d; end
    r      <= lq_out;
    r_live <= lq_byp;
    r_fm   <= (lv_v && lv_i == lq_r) ? fl_m : lq_fm[lq_r];
    r_fd   <= (lv_v && lv_i == lq_r) ? fl_d : lq_fd[lq_r];
  end
  wire [3:0]  fm = r_live ? fl_m : r_fm;
  wire [31:0] fd = r_live ? fl_d : r_fd;
  logic [31:0] ld_w;
  always_comb for (int b = 0; b < 4; b++) ld_w[8*b +: 8] = fm[b] ? fd[8*b +: 8] : dmem_rdata[8*b +: 8];
  wire [63:0] ld_comb = r.two ? {ld_w, ld_w0} : {32'b0, ld_w};
  wire [63:0] ld_sh   = ld_comb >> {r.off, 3'b000};
  always_ff @(posedge clk) begin
    if (r_v && !r.last) ld_w0 <= ld_w;
    w_done[2] <= r_v && r.last && !clr;
    w_v[2]    <= r_v && r.last && r.we && !clr;
    w_tag[2]  <= r.tag; w_rd[2] <= r.rd;
    w_val[2]  <= (r.mw == 2'd0) ? {{24{!r.uns && ld_sh[7]}},  ld_sh[7:0]} :
                 (r.mw == 2'd1) ? {{16{!r.uns && ld_sh[15]}}, ld_sh[15:0]} : ld_sh[31:0];
    aq_v <= clr ? 3'd0 : sl_v; aq_tag <= sl_tag;
  end

  // ==========================================================================
  // Reorder buffer
  // ==========================================================================
  typedef struct packed { logic we, st, ld, br; logic [1:0] q; logic [4:0] rd; } rinfo_t;
  wire tag_t tail1 = tail + tag_t'(1);
  wire tag_t head1 = head + tag_t'(1);
  logic [31:0] vA, vB;
  logic [ROB_N-1:0] tkn;                     // the branch was taken
  // Two neighbouring entries lie in different halves of every memory: one write and one read each.
  rinfo_t      ri_r [0:1];
  logic [31:0] rv_r [0:1];
  logic [62:0] rp_r [0:1];                   // {pc, instr}, only for the trace
  generate for (genvar p = 0; p < 2; p++) begin : g_rob
    (* ram_style = "distributed" *) rinfo_t      ri [0:ROB_N/2-1];
    (* ram_style = "distributed" *) logic [62:0] rp [0:ROB_N/2-1];
    wire isA = (tail[0] == 1'(p));
    wire [RBW-2:0] wi = isA ? tail[RBW-1:1] : tail1[RBW-1:1];
    wire [RBW-2:0] hi = (head[0] == 1'(p)) ? head[RBW-1:1] : head1[RBW-1:1];
    // written whenever the entry is free; it counts only when the instruction is taken
    always_ff @(posedge clk) if (isA ? rob1 : rob2) begin
      ri[wi] <= isA ? '{we: dA.wr, st: dA.store, ld: dA.load, br: dA.br, q: qA, rd: rdA}
                    : '{we: dB.wr, st: dB.store, ld: dB.load, br: dB.br, q: qB, rd: rdB};
      rp[wi] <= isA ? {q0.pc, q0.instr} : {q1.pc, q1.instr};
    end
    assign ri_r[p] = ri[hi];
    assign rp_r[p] = rp[hi];
    logic [31:0] v_b [0:2];
    for (genvar k = 0; k < 3; k++) begin : g_b
      (* ram_style = "distributed" *) logic [31:0] rv [0:ROB_N/2-1];
      always_ff @(posedge clk) if (w_done[k] && w_tag[k][0] == 1'(p)) rv[w_tag[k][RBW-1:1]] <= w_val[k];
      assign v_b[k] = rv[hi];
    end
    assign rv_r[p] = (ri_r[p].q == 2'd0) ? v_b[0] : (ri_r[p].q == 2'd1) ? v_b[1] : v_b[2];
  end endgenerate
  wire rinfo_t hA = ri_r[head[0]], hB = ri_r[!head[0]];
  assign vA = rv_r[head[0]];
  assign vB = rv_r[!head[0]];

  // ---- commit --------------------------------------------------------------------------
  wire cmA = vld[head] && done[head];
  wire cmB = cmA && !mis[head] && vld[head1] && done[head1];
  assign flush_d = (cmA && mis[head]) || (cmB && mis[head1]);
  assign sq_com  = ((cmA && hA.st) ? (two[head]  ? 3'd2 : 3'd1) : 3'd0) +
                   ((cmB && hB.st) ? (two[head1] ? 3'd2 : 3'd1) : 3'd0);
  always_ff @(posedge clk) begin
    flush_q <= flush_d && !rst;
    if (rst || flush_d) begin
      head <= '0; tail <= '0; cnt <= '0; vld <= '0;
    end else begin
      head <= head + tag_t'({cmB, cmA && !cmB});
      tail <= tail + tag_t'({dspB, dspA && !dspB});
      cnt  <= cnt + (RBW+1)'({dspB, dspA && !dspB}) - (RBW+1)'({cmB, cmA && !cmB});
      if (cmA) vld[head]  <= 1'b0;
      if (cmB) vld[head1] <= 1'b0;
      if (dspA) vld[tail]  <= 1'b1;
      if (dspB) vld[tail1] <= 1'b1;
    end
    for (int k = 0; k < 3; k++) if (w_done[k]) done[w_tag[k]] <= 1'b1;
    if (w_done[0]) begin mis[w_tag[0]] <= w0_mis; tkn[w_tag[0]] <= w0_tk; end
    if (st_fin) begin done[st_fin_tag] <= 1'b1; two[st_fin_tag] <= st_fin_two; end
    if (dspA) begin done[tail]  <= 1'b0; mis[tail]  <= 1'b0; end
    if (dspB) begin done[tail1] <= 1'b0; mis[tail1] <= 1'b0; end
  end

  // ---- rename table -----------------------------------------------------------------------
  always_ff @(posedge clk) begin
    for (int r = 0; r < 32; r++)
      for (int k = 0; k < 3; k++) if (nv_hit[k][r]) begin rat_busy[r] <= 1'b0; rat_loc[r] <= 2'(k + 1); end
    if (cA_v && cA_we && cA_ser) rat_loc[cA_rd] <= 2'd0;
`ifdef RISCV_DEBUG
    if (dbg_do && abs_write) rat_loc[abs_regno] <= 2'd0;
`endif
    if (dspA && dA.wr) begin rat_busy[rdA] <= 1'b1; rat_tag[rdA] <= tail; end
    if (dspB && dB.wr) begin rat_busy[rdB] <= 1'b1; rat_tag[rdB] <= tail1; end
    if (clr) begin rat_busy <= '0; for (int r = 0; r < 32; r++) rat_loc[r] <= 2'd0; end
  end

  // ==========================================================================
  // Instructions that go alone, interrupts
  // ==========================================================================
  typedef enum logic [2:0] { S_IDLE, S_READ, S_LOAD, S_ALU, S_WRITE, S_DO, S_END } sst_e;
  sst_e        st;
  dec_t        s_d;
  logic [31:0] s_instr, s_b, s_res;
  logic [31:1] s_pc;
  logic        s_comp, s_ptk, s_int;
  logic [3:0]  s_icause;
  assign s_busy = (st != S_IDLE);
  wire [4:0]   s_f5   = s_instr[31:27];
  wire         s_amo  = s_d.amo && !s_int;
  wire         s_lr   = s_amo && (s_f5 == 5'b00010), s_sc = s_amo && (s_f5 == 5'b00011);
  wire         s_amis = s_amo && (s_a[1:0] != 2'b00);
  logic        resv_v;
  logic [31:2] resv_a;
  wire         sc_ok  = resv_v && (resv_a == s_a[31:2]);
  logic [31:0] csr_rdata, csr_wval, mtvec_w, mepc_w;
  wire [31:0]  csr_src = s_instr[14] ? {27'b0, s_instr[19:15]} : s_a;
  always_comb unique case (s_instr[13:12])
    2'b10:   csr_wval = s_res | csr_src;
    2'b11:   csr_wval = s_res & ~csr_src;
    default: csr_wval = csr_src;
  endcase
  wire         s_do    = (st == S_DO);
  wire         s_trap  = s_int || s_d.ill || s_d.ecall || s_d.ebreak || s_amis;
  wire         csr_wr  = s_d.csr && !s_int && !(s_instr[13:12] != 2'b01 && s_instr[19:15] == 5'd0);
  wire [3:0]   s_cause = s_int ? s_icause : s_d.ill ? CAUSE_ILLEGAL : s_d.ecall ? CAUSE_ECALL_M :
                         s_amis ? (s_lr ? 4'd4 : 4'd6) : CAUSE_BREAKPOINT;
  wire [31:0]  s_tval  = s_int ? 32'd0 : s_d.ill ? s_instr : s_d.ecall ? 32'd0 : s_amis ? s_a : {s_pc, 1'b0};
  wire [31:1]  s_seq   = s_pc + (s_comp ? 31'd1 : 31'd2);
  wire         s_rdr   = s_do && (s_trap || s_d.mret || s_d.fencei || s_ptk);
  assign       s_wr    = (st == S_WRITE);
  always_ff @(posedge clk) begin
    if (rst) begin st <= S_IDLE; resv_v <= 1'b0; end
    else unique case (st)
      S_IDLE:  if (serA || take_irq) st <= S_READ;
      S_READ:  st <= !s_amo ? S_DO : !s_sc ? S_LOAD : (s_amis || !sc_ok) ? S_DO : S_WRITE;
      S_LOAD:  if (w_done[2]) st <= (s_lr || s_amis) ? S_DO : S_ALU;
      S_ALU:   st <= S_WRITE;
      S_WRITE: if (dmem_wready) st <= S_DO;
      S_DO:    st <= S_END;
      default: st <= S_IDLE;
    endcase
    if (!rst) begin
      if (s_do && s_lr && !s_amis) begin resv_v <= 1'b1; resv_a <= s_a[31:2]; end
      else if ((s_do && s_sc && !s_amis) || (sq_com != 3'd0)) resv_v <= 1'b0;
    end
    if (st == S_IDLE) begin
      s_d <= dA; s_instr <= q0.instr; s_pc <= q0.pc; s_comp <= q0.comp; s_ptk <= q0.ptaken;
      s_a <= d_op[0].val; s_b <= d_op[1].val; s_int <= take_irq; s_icause <= irq_cause;
    end
    if (st == S_READ)               s_res <= s_d.csr ? csr_rdata : {31'b0, !sc_ok};
    if (st == S_LOAD && w_done[2])  s_res <= w_val[2];
    if (st == S_READ && s_sc) s_wd <= s_b;
    if (st == S_ALU) unique case (s_f5)
      5'b00000: s_wd <= s_res + s_b;
      5'b00100: s_wd <= s_res ^ s_b;
      5'b01100: s_wd <= s_res & s_b;
      5'b01000: s_wd <= s_res | s_b;
      5'b10000: s_wd <= ($signed(s_res) < $signed(s_b)) ? s_res : s_b;      // MIN
      5'b10100: s_wd <= ($signed(s_res) > $signed(s_b)) ? s_res : s_b;      // MAX
      5'b11000: s_wd <= (s_res < s_b) ? s_res : s_b;                        // MINU
      5'b11100: s_wd <= (s_res > s_b) ? s_res : s_b;                        // MAXU
      default:  s_wd <= s_b;                                                // SWAP
    endcase
  end

  // ---- retired instructions, from registers -------------------------------------------------
  logic        cA_trap;
  logic [31:1] cA_pc, cB_pc;
  logic [31:0] cA_instr, cB_instr;
  logic [1:0]  q_ret;
  always_ff @(posedge clk) begin
    cA_v    <= !rst && (cmA || (s_do && !s_int));
    cB_v    <= !rst && cmB;
    cA_ser  <= s_do;
    cA_trap <= s_do && s_trap;
    cA_we   <= s_do ? (s_d.wr && !s_trap) : hA.we;
    cB_we   <= hB.we;
    cA_rd   <= s_do ? s_instr[11:7] : hA.rd;       cB_rd <= hB.rd;
    cA_val  <= s_do ? s_res : vA;                  cB_val <= vB;
    {cA_pc, cA_instr} <= s_do ? {s_pc, s_instr} : rp_r[head[0]];
    {cB_pc, cB_instr} <= rp_r[!head[0]];
    q_ret <= rst ? 2'd0 : {1'b0, cmA} + {1'b0, cmB};
  end
  assign retA_valid = cA_v; assign retA_pc = {cA_pc, 1'b0}; assign retA_instr = cA_instr;
  assign retA_rd_we = cA_we; assign retA_rd = cA_rd; assign retA_val = cA_val;
  assign retB_valid = cB_v; assign retB_pc = {cB_pc, 1'b0}; assign retB_instr = cB_instr;
  assign retB_rd_we = cB_we; assign retB_rd = cB_rd; assign retB_val = cB_val;

  // The counters see an instruction one cycle after it retired; one that goes alone retires in S_DO.
  wire s_ok = s_do && !s_trap;
  robx_csr #(.MISA_VAL((32'b01 << 30) | (1 << 12) | (1 << 8) | (1 << 2) | (1 << 0)),
             .MIE_MASK(IRQ_EN ? 32'h0000_0888 : 32'd0)) u_csr (
    .clk, .rst, .csr_addr(s_instr[31:20]), .csr_rdata,
    .csr_we(s_do && csr_wr), .csr_wdata(csr_wval),
    .priv_o(), .fetch_m_o(), .data_m_o(), .mmwp_o(), .mml_o(), .pmpcfg_o(), .pmpaddr_o(),
    .trap_set(s_do && s_trap), .trap_cause({1'b0, s_cause}), .trap_interrupt(s_int),
    .trap_epc({s_pc, 1'b0}), .trap_tval(s_tval),
    .mret(s_ok && s_d.mret), .retire(s_ok ? 2'd1 : q_ret),
    // events, one cycle earlier than q_ret
    .ev_retire (s_ok ? 2'd1 : {1'b0, cmA} + {1'b0, cmB}),
    .ev_branch ({1'b0, cmA && hA.br} + {1'b0, cmB && hB.br}),
    .ev_brtaken({1'b0, cmA && hA.br && tkn[head]} + {1'b0, cmB && hB.br && tkn[head1]}),
    .ev_load (s_ok ? {1'b0, s_amo && !s_sc} : {1'b0, cmA && hA.ld} + {1'b0, cmB && hB.ld}),
    .ev_store(s_ok ? {1'b0, s_amo && !s_lr} : {1'b0, cmA && hA.st} + {1'b0, cmB && hB.st}),
    .irq_timer(IRQ_EN && irq_timer), .irq_soft(IRQ_EN && irq_soft), .irq_ext(IRQ_EN && irq_ext),
    .tw_o(), .mtvec_o(mtvec_w), .mepc_o(mepc_w), .irq_req, .irq_cause);

  // ==========================================================================
  // Correction and training of the fetch, from registers
  // ==========================================================================
  // The address of a branch is loaded whether it was predicted rightly or not: rdr_q decides later.
  // The other corrections have a register of their own.
  logic        rdr_x;                        // the correction comes from a branch
  logic [31:1] tgt_x, tgt_o;
  assign rdr_tgt_q = rdr_x ? tgt_x : tgt_o;
  wire ph_go = dspA && phA;                  // D: no control transfer, but predicted as one
  always_ff @(posedge clk) begin
    if (rst) begin
      rdr_q <= 1'b1; rdr_x <= 1'b0; tgt_o <= RESET_PC[31:1]; t_en <= 1'b0; x_push <= 1'b0; x_pop <= 1'b0;
    end else begin
      if (x0_mis || s_rdr || ph_go || dbg_resume_now) begin
        rdr_q <= 1'b1; rdr_x <= x0_mis;
      end else if (fce) rdr_q <= 1'b0;
      if (dbg_resume_now || ph_go || s_rdr)
        tgt_o <= dbg_resume_now ? dpc : ph_go ? seqA[31:1] : s_trap ? mtvec_w[31:1] : s_d.mret ? mepc_w[31:1] : s_seq;
      // one cycle after a branch or jump has executed
      if (x0_cf || ph_go || (s_rdr && s_ptk)) t_en <= 1'b1; else if (fce) t_en <= 1'b0;
      if (x0_cf) begin x_push <= x0_p.call; x_pop <= x0_p.ret; end else if (fce) begin x_push <= 1'b0; x_pop <= 1'b0; end
    end
    if (x0_cf) begin
      tgt_x <= cf_next;
      t_pc <= x0_p.pc; t_comp <= x0_p.comp; t_type <= x0_p.br ? BT_BRANCH : x0_p.ret ? BT_RET : BT_JUMP;
      t_call <= x0_p.call; t_cond <= x0_p.br; t_taken <= cf_taken; t_tgt <= cf_next; t_bidx <= x0_p.bidx; t_ctr <= x0_p.ctr;
      x_link <= x0_p.seq;
    end else if (ph_go || (s_rdr && s_ptk)) begin
      t_pc <= ph_go ? q0.pc : s_pc; t_comp <= ph_go ? q0.comp : s_comp; t_type <= BT_NONE; t_call <= 1'b0; t_cond <= 1'b0; t_taken <= 1'b0;
    end
  end

  // ==========================================================================
  // State of the reorder buffer for the custom instructions
  // ==========================================================================
  // Rotated so that the oldest entry is bit 0. An entry is late-finished ("waiting") if it
  // is done while an older one is not. Both counts are formed behind registers.
  logic [ROB_N-1:0] r_nd, r_dn, wt;
  logic [RBW-1:0]   r_head;
  logic [3:0]       r_fin;                   // finished in the cycle before
  tag_t             r_ftag [0:3];
  logic [3:0]       ooo_h;
  logic [RBW:0]     late_n;
  always_comb begin
    logic older;
    older = 1'b0; late_n = '0;
    for (int i = 0; i < ROB_N; i++) begin
      wt[i] = older;
      late_n = late_n + (RBW+1)'(r_dn[i] && older);
      older = older || r_nd[i];
    end
  end
  always_ff @(posedge clk) begin
    for (int i = 0; i < ROB_N; i++) begin
      r_nd[i] <= !clr && vld[tag_t'(i) + head] && !done[tag_t'(i) + head];
      r_dn[i] <= !clr && vld[tag_t'(i) + head] &&  done[tag_t'(i) + head];
    end
    r_head <= head;
    // seen together with the state after their `done` bits were set
    fin_v <= {st_fin, w_done}; fin_t[0] <= w_tag[0]; fin_t[1] <= w_tag[1]; fin_t[2] <= w_tag[2]; fin_t[3] <= st_fin_tag;
    for (int k = 0; k < 4; k++) begin r_fin[k] <= fin_v[k] && vld[fin_t[k]] && !clr; r_ftag[k] <= fin_t[k]; end
    for (int k = 0; k < 4; k++) ooo_h[k] <= r_fin[k] && !rst && wt[r_ftag[k] - r_head];
    if (rst) begin sb_ooo_count <= '0; rob_commit_id <= '0; end
    else begin
      sb_ooo_count  <= sb_ooo_count + {31'd0, ooo_h[0]} + {31'd0, ooo_h[1]} + {31'd0, ooo_h[2]} + {31'd0, ooo_h[3]};
      rob_commit_id <= rob_commit_id + (s_ok ? 32'd1 : {30'd0, cmB, cmA && !cmB});
    end
    rob_late <= rst ? '0 : 32'(late_n);
  end
  logic [3:0] fin_v;
  tag_t       fin_t [0:3];
  assign sb_busy_mask  = rat_busy;
  assign rob_occupancy = 32'(cnt);

  // ==========================================================================
  // Debug port: halt between two instructions, register access, resume
  // ==========================================================================
`ifdef RISCV_DEBUG
  logic       halt_req;
  assign dbg_halted     = dbg_mode;
  assign dbg_freeze     = dbg_mode || halt_req || haltreq;
  assign dbg_resume_now = dbg_mode && resumereq;
  assign dpc_o          = {dpc, 1'b0};
  assign dcsr_o         = {4'd4, 19'd0, 3'd3, 4'd0, 2'b11};     // version 4, cause: halt request, prv = M
  always_ff @(posedge clk) begin
    if (rst) begin dbg_mode <= 1'b0; halt_req <= 1'b0; dpc <= '0; abs_done <= 1'b0; end
    else begin
      abs_done <= dbg_do;
      if (dbg_do) abs_rdata <= d_op[0].val;
      if (!dbg_mode && haltreq) halt_req <= 1'b1;
      if (!dbg_mode && halt_req && all_idle && !mis_pend && !flush_q && !rdr_q && !s_busy && fce) begin
        dbg_mode <= 1'b1; halt_req <= 1'b0; dpc <= q0v ? q0.pc : f_pc;
      end
      if (dbg_resume_now) dbg_mode <= 1'b0;
    end
  end
`else
  assign dbg_freeze = 1'b0; assign dbg_mode = 1'b0; assign dbg_resume_now = 1'b0; assign dpc = '0;
`endif

  // ==========================================================================
  // RVFI: channel 0 = A (older), channel 1 = B. The values are noted where they are used.
  // ==========================================================================
`ifdef RISCV_FORMAL
  typedef struct packed { logic [31:0] v1, v2; logic [31:1] npc; logic [31:0] ma, md, mr; logic [3:0] rm, wm; } fx_t;
  fx_t  fx [0:ROB_N-1];
  fx_t  fA, fB, fs;
  logic f_intr;
  logic [63:0] f_ord;
  logic f_beat; tag_t f_rt;
  dec_t fdA, fdB;
  assign fdA = dec(cA_instr); assign fdB = dec(cB_instr);
  always_ff @(posedge clk) begin
    // sequential next pc at dispatch, overwritten by a control transfer
    if (dspA) begin fx[tail]  <= '0; fx[tail].npc  <= seqA[31:1]; end
    if (dspB) begin fx[tail1] <= '0; fx[tail1].npc <= seqB[31:1]; end
    if (x0_v) begin fx[x0_tag].v1 <= a0; fx[x0_tag].v2 <= b0; if (x0_p.cf) fx[x0_tag].npc <= cf_next; end
    if (x0_v && x0_p.bit0) fx[x0_tag].v1 <= b0;
    if (x1_v || x1_mul || x1_div) begin fx[x1_tag].v1 <= a1; fx[x1_tag].v2 <= b1; end
    if (m_acc && !s_busy && !flush_q) begin
      if (!m_beat2) begin
        fx[m_tag].v1 <= base; fx[m_tag].v2 <= sd; fx[m_tag].ma <= {agu[31:2], 2'b00}; fx[m_tag].md <= m_ld ? 32'd0 : st_win[31:0];
        if (m_ld) fx[m_tag].rm <= be_win[3:0]; else fx[m_tag].wm <= be_win[3:0];
      end
    end
    if (r_v && !s_busy && !r.two) fx[r.tag].mr <= ld_w;
    fA <= s_do ? fs : fx[head]; fB <= fx[head1];
    if (rst) begin f_ord <= '0; f_intr <= 1'b0; end
    else begin
      f_ord <= f_ord + {63'd0, cA_v} + {63'd0, cB_v};
      if (s_do && s_int) f_intr <= 1'b1; else if (cA_v) f_intr <= 1'b0;
    end
  end
  always_comb begin
    fs = '0; fs.v1 = s_a; fs.v2 = s_b;
    fs.npc = s_trap ? mtvec_w[31:1] : s_d.mret ? mepc_w[31:1] : s_seq;
    fs.ma  = s_amo ? {s_a[31:2], 2'b00} : 32'd0; fs.md = s_wd; fs.mr = s_res;
    fs.rm  = (s_amo && !s_sc && !s_amis) ? 4'hF : 4'h0;
    fs.wm  = (s_amo && !s_lr && !s_amis && !(s_sc && s_res[0])) ? 4'hF : 4'h0;
  end
  wire [4:0] f1A = fdA.use1 ? cA_instr[19:15] : 5'd0, f2A = fdA.use2 ? cA_instr[24:20] : 5'd0;
  wire [4:0] f1B = fdB.use1 ? cB_instr[19:15] : 5'd0, f2B = fdB.use2 ? cB_instr[24:20] : 5'd0;
  assign rvfi_valid[0] = cA_v;                 assign rvfi_valid[1] = cB_v;
  assign rvfi_order[0] = f_ord;                assign rvfi_order[1] = f_ord + 64'd1;
  assign rvfi_insn[0]  = cA_instr;             assign rvfi_insn[1]  = cB_instr;
  assign rvfi_trap[0]  = cA_trap;              assign rvfi_trap[1]  = 1'b0;
  assign rvfi_halt[0]  = 1'b0;                 assign rvfi_halt[1]  = 1'b0;
  assign rvfi_intr[0]  = f_intr;               assign rvfi_intr[1]  = 1'b0;
  assign rvfi_mode[0]  = 2'b11;                assign rvfi_mode[1]  = 2'b11;
  assign rvfi_ixl[0]   = 2'b01;                assign rvfi_ixl[1]   = 2'b01;
  assign rvfi_rs1_addr[0] = f1A;               assign rvfi_rs1_addr[1] = f1B;
  assign rvfi_rs2_addr[0] = f2A;               assign rvfi_rs2_addr[1] = f2B;
  assign rvfi_rs1_rdata[0] = (f1A == 5'd0) ? 32'd0 : fA.v1;   assign rvfi_rs1_rdata[1] = (f1B == 5'd0) ? 32'd0 : fB.v1;
  assign rvfi_rs2_rdata[0] = (f2A == 5'd0) ? 32'd0 : fA.v2;   assign rvfi_rs2_rdata[1] = (f2B == 5'd0) ? 32'd0 : fB.v2;
  assign rvfi_rd_addr[0]  = cA_we ? cA_rd : 5'd0;             assign rvfi_rd_addr[1]  = cB_we ? cB_rd : 5'd0;
  assign rvfi_rd_wdata[0] = cA_we ? cA_val : 32'd0;           assign rvfi_rd_wdata[1] = cB_we ? cB_val : 32'd0;
  assign rvfi_pc_rdata[0] = {cA_pc, 1'b0};     assign rvfi_pc_rdata[1] = {cB_pc, 1'b0};
  assign rvfi_pc_wdata[0] = {fA.npc, 1'b0};    assign rvfi_pc_wdata[1] = {fB.npc, 1'b0};
  assign rvfi_mem_addr[0]  = fA.ma;            assign rvfi_mem_addr[1]  = fB.ma;
  assign rvfi_mem_rmask[0] = fA.rm;            assign rvfi_mem_rmask[1] = fB.rm;
  assign rvfi_mem_wmask[0] = fA.wm;            assign rvfi_mem_wmask[1] = fB.wm;
  assign rvfi_mem_rdata[0] = fA.mr;            assign rvfi_mem_rdata[1] = fB.mr;
  assign rvfi_mem_wdata[0] = fA.md;            assign rvfi_mem_wdata[1] = fB.md;
`endif
endmodule
