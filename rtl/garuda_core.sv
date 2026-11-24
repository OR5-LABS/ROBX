// ============================================================================
// garuda_core.sv — "Garuda" (Vishnu's celestial mount): a scoreboarded RV32IM
// core with OUT-OF-ORDER execution and a REORDER BUFFER (ROB) giving
// IN-ORDER COMMIT / PRECISE ARCHITECTURAL STATE.
//
// This is a DISTINCT, from-scratch pipeline — it does NOT instantiate
// three_sipp_esr_core. It reuses only the family's stateless combinational math leaf
// cells (three_sipp_esr_alu, three_sipp_esr_muldiv, three_sipp_esr_immgen, three_sipp_esr_regfile).
//
// -------------------------------------------------------------------- IDEAS --
// Drawn (ideas only, original RTL) from Rocket/BOOM/Tomasulo: a scoreboard
// decouples ISSUE from COMPLETION, and a REORDER BUFFER decouples COMPLETION
// from COMMIT. Instructions:
//   * ISSUE strictly IN PROGRAM ORDER (single-issue, scoreboard-gated), each
//     allocating one ROB entry at the tail.
//   * EXECUTE / write their result back into their ROB entry OUT OF ORDER:
//     single-cycle ops fill their entry the same cycle they issue; a mul/div
//     dispatched to the MDU fills its entry many cycles LATER, so a younger
//     ALU op's entry becomes `done` BEFORE an older div's entry — genuine
//     out-of-order completion.
//   * COMMIT strictly IN PROGRAM ORDER from the ROB HEAD: an entry retires
//     (writes the architectural regfile, performs its store, or takes its
//     trap) only when it is the OLDEST in-flight instruction AND it is done.
//     A younger op that finished early WAITS in the ROB until every older
//     entry has committed. => precise architectural register/CSR state and
//     PRECISE EXCEPTIONS: a trap taken by an older instruction FLUSHES all
//     younger ROB entries, so ops that already executed do NOT commit.
//
// The scoreboard busy[] vector is now keyed on the ROB: a register is busy
// from the cycle its producer ISSUES until the cycle that producer COMMITS
// (retires from the ROB head). A dependent consumer stalls in decode until the
// producer commits its value to the architectural RF — so every RAW/WAW/WAR
// hazard is resolved against precise, committed state.
//
// ------------------------------------------------------------ MICROARCH -----
//   IF  : combinational fetch of aligned 32-bit words (RV32, no RVC here).
//   IS  : decode + scoreboard-gated in-order issue; allocate a ROB tail entry.
//         Single-cycle ops compute now and mark their entry done immediately.
//         mul/div dispatch to the MDU; their entry stays not-done until the MDU
//         signals completion, at which point the result is written into the
//         (older) entry out of order relative to younger done entries.
//   CM  : in-order commit from the ROB head — one retire per cycle. Register
//         write, store, and trap all happen HERE, in program order.
//
// -------------------------------------------------------- SPECIALTY ISA -----
// custom-0 opcode (0x0B) surfaces the ROB / scoreboard as real in-pipeline
// instructions (decoded and executed IN THE DATAPATH, not as MMIO):
//   SBSNAP  rd          (funct3=000) : rd <- 32-bit register busy bitmask
//   SBOOO   rd          (funct3=001) : rd <- count of out-of-order COMPLETIONS
//                                       (entries that finished ahead of an older
//                                        still-in-flight entry)
//   SBBUSY  rd, rs1     (funct3=010) : rd <- 1 if reg rs1[4:0] is busy else 0
//   SBLATE  rd          (funct3=011) : rd <- LIVE count of ROB entries that have
//                                       COMPLETED (done) but not yet committed
//                                       while an OLDER entry is still not done
//                                       (i.e. how many younger ops finished and
//                                        are WAITING behind an in-flight div).
//                                       Non-zero here is direct, program-visible
//                                       proof of OoO completion + in-order commit.
//   ROBOCC  rd          (funct3=100) : rd <- current ROB occupancy (entries in
//                                       flight, head..tail)
//   ROBHID  rd          (funct3=101) : rd <- monotonically increasing count of
//                                       COMMITTED instructions == in-order retire
//                                       sequence number (program-order commit id)
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module garuda_core
  import three_sipp_esr_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000,
  parameter int unsigned     ROB_N    = 16,        // reorder buffer depth
  // ---- Branch predictor -------------------------------------------------------
  // BPRED=1 (default): a BTB + gshare BHT (+ RAS) lets a CONDITIONAL BRANCH whose
  // compare operands are still BUSY (produced by an in-flight mul/div) ISSUE
  // SPECULATIVELY down the predicted path instead of freezing the front-end.
  // The branch is RESOLVED IN PROGRAM ORDER at the ROB head (all its producers
  // have committed there, so its operands are architecturally final); a
  // misprediction FLUSHES the younger ROB entries and redirects PC, so the
  // architectural result is IDENTICAL to the non-speculative core — the
  // predictor is a pure PERFORMANCE optimization. BPRED=0 => original behavior.
`ifdef GARUDA_BPRED_OFF
  parameter bit              BPRED    = 1'b0,
`else
  parameter bit              BPRED    = 1'b1,
`endif
  parameter int unsigned     BHT_BITS = 8,          // 2^8 gshare 2-bit counters
  parameter int unsigned     BTB_BITS = 6,          // 2^6 direct-mapped BTB
  parameter int unsigned     GHR_BITS = 8           // global history register
)(
  input  logic              clk,
  input  logic              rst,

  // Instruction memory (combinational read)
  output logic [XLEN-1:0]   imem_addr,
  input  logic [XLEN-1:0]   imem_rdata,

  // Data memory (combinational read, synchronous write in SoC)
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,

  // Retire trace (for co-simulation / debug). Reflects the SINGLE instruction
  // that COMMITS this cycle from the ROB head — strictly program order.
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,

  // Scoreboard / ROB observability (mirrors the specialty ISA for the SoC/tb)
  output logic [31:0]       sb_busy_mask,
  output logic [31:0]       sb_ooo_count,
  output logic [31:0]       rob_occupancy,
  output logic [31:0]       rob_commit_id,

  // ==========================================================================
  // RVFI — RISC-V Formal Interface retirement port (single channel).
  //   Driven from the ROB HEAD at in-order COMMIT. Garuda executes OUT OF ORDER
  //   but COMMITS strictly in program order, one instruction per cycle, so a
  //   single monotonic RVFI channel exactly describes the architecturally
  //   committed instruction stream (rvfi_order == program-order retire seq).
  //   All per-instruction data an RVFI checker needs (rs1/rs2 addr+value, the
  //   memory access, pc_wdata) is CAPTURED INTO THE ROB ENTRY AT ISSUE and
  //   replayed here at commit, so the values match the instruction that retires.
  // ==========================================================================
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata
`ifdef RISCV_DEBUG
  ,
  // ==========================================================================
  // RISC-V Debug Module interface (minimal-but-real; RISCV_DEBUG-gated so the
  // compliance/SoC build — which does NOT define RISCV_DEBUG — is byte-for-byte
  // unaffected). This exposes the hart-side of an (external) Debug Module:
  //   * haltreq   : request the hart enter Debug Mode at the next instruction
  //                 boundary (after the ROB drains — precise, in-order halt).
  //   * resumereq : leave Debug Mode; the hart continues from dpc.
  //   * abstract command port: while halted, READ or WRITE any GPR x1..x31.
  //       abs_start pulses a command; abs_write selects write(1)/read(0);
  //       abs_regno is the GPR index; abs_wdata is the write value; abs_rdata
  //       returns the read value; abs_done pulses when the command completed.
  // Status outputs mirror the debug CSRs the DM would read back:
  //   dbg_halted (running/halted), dpc_o (saved PC), dcsr_o[8:6]=cause.
  // ==========================================================================
  input  logic              haltreq,
  input  logic              resumereq,
  input  logic              abs_start,     // pulse: execute one abstract command
  input  logic              abs_write,     // 1=write GPR, 0=read GPR
  input  logic [4:0]        abs_regno,     // GPR index (x1..x31; x0 ignored)
  input  logic [XLEN-1:0]   abs_wdata,     // write data for an abstract write
  output logic [XLEN-1:0]   abs_rdata,     // read data from an abstract read
  output logic              abs_done,      // pulse: abstract command completed
  output logic              dbg_halted,    // hart is in Debug Mode (halted)
  output logic [XLEN-1:0]   dpc_o,         // Debug PC (saved on halt)
  output logic [XLEN-1:0]   dcsr_o         // Debug CSR (cause in bits [8:6])
`endif
);

  localparam int unsigned RW = $clog2(ROB_N);   // ROB index width

  // ==========================================================================
  // Program counter / fetch  (RV32 + RV32C: 2-byte aligned, straddle-aware)
  // ==========================================================================
  //   PC may sit on any 2-byte boundary. imem is a single combinational,
  //   word-granular read port (the SoC drops imem_addr[1:0]). We fetch the
  //   ALIGNED word containing PC and extract the 16-bit halfword at PC:
  //     pc[1]==0 -> word[15:0], pc[1]==1 -> word[31:16].
  //   * compressed (hw[1:0]!=11): decompress via the shared three_sipp_esr_rvc cell,
  //     advance PC+2.
  //   * full 32-bit, pc[1]==0: instr = word, advance PC+4.
  //   * full 32-bit, pc[1]==1 (STRADDLE): the low half is word[31:16] and the
  //     high half lives in the NEXT word. We do a 2-cycle fetch: beat1 captures
  //     the low half (strad_lo) and re-reads at PC's aligned base+4 on beat2,
  //     assembling {next_word[15:0], strad_lo}. Advance PC+4.
  logic [XLEN-1:0] pc, pc_next;
  logic            strad_beat2;   // registered: on the 2nd fetch beat of a straddle
  logic [15:0]     strad_lo;      // captured low half of a straddling 32-bit instr
  // Straddle fetch BUFFER: once a straddling full instruction is assembled it is
  // latched here and held STABLE until the instruction actually retires from the
  // front-end (PC advances). This decouples the 2-cycle straddle FETCH from any
  // multi-beat EXECUTION (e.g. an AMO's read-modify-write) that holds PC — the
  // execution beats see a stable instruction instead of the front-end re-entering
  // straddle-fetch and deadlocking.
  logic            ir_valid;      // a buffered straddling instruction is presented
  logic [31:0]     ir;            // the buffered assembled 32-bit instruction

  wire [XLEN-1:0]  pc_word = {pc[XLEN-1:2], 2'b00};        // aligned word address
  assign imem_addr = strad_beat2 ? (pc_word + 32'd4) : pc_word;

  // 16-bit halfword sitting at PC (from the aligned word just read). On a
  // straddle's 2nd beat imem_rdata is the NEXT word, so hw_at_pc there would be
  // the FOLLOWING instruction's halfword — meaningless for the straddling insn.
  wire [15:0] hw_at_pc = pc[1] ? imem_rdata[31:16] : imem_rdata[15:0];
  // straddle only matters while we are still FETCHING it (not buffered, not on
  // the 2nd beat). A full (uncompressed) insn whose low half is at pc[1]==1 needs
  // the next word -> it STRADDLES.
  wire        hw_is_c   = (hw_at_pc[1:0] != 2'b11);
  wire        fetch_straddle = ~ir_valid & ~strad_beat2 & ~hw_is_c & pc[1];

  // decompress the 16-bit halfword (pass-through if already 32-bit)
  wire [31:0] rvc_expanded;
  wire        rvc_is_c;
  wire        rvc_illegal;
  three_sipp_esr_rvc u_rvc (
    .instr16(hw_at_pc), .instr32(rvc_expanded),
    .is_compressed(rvc_is_c), .decomp_illegal(rvc_illegal)
  );

  // assembled straddling instruction on beat2: {next_word[15:0], captured low}.
  wire [31:0] strad_asm = {imem_rdata[15:0], strad_lo};

  // effective 32-bit instruction + its length, presented to the datapath:
  //   * ir_valid  -> the buffered straddling full insn (length 4); THIS is the
  //                  only cycle a straddling insn actually issues.
  //   * compressed-> decompressed halfword (length 2)
  //   * else      -> the aligned word directly (full insn, length 4)
  // The two straddle FETCH beats (fetch_straddle beat1, strad_beat2 beat2) do NOT
  // issue — they only assemble the instruction into ir; issue occurs when ir_valid.
  wire        insn_is_c = ~ir_valid & ~strad_beat2 & ~fetch_straddle & hw_is_c;
  wire [31:0] instr     = ir_valid  ? ir
                        : insn_is_c ? rvc_expanded
                        :             imem_rdata;   // aligned full insn (pc[1]==0)
  // is the CURRENT instruction 2 bytes long? (drives PC+2 vs PC+4 & link value)
  wire        cur_is_c  = insn_is_c;
  // The front-end is not ready to issue during either straddle fetch beat.
  wire        fetch_hold = fetch_straddle | strad_beat2;

  // ==========================================================================
  // Decode fields
  // ==========================================================================
  wire [6:0] opcode = instr[6:0];
  wire [4:0] rd     = instr[11:7];
  wire [2:0] funct3 = instr[14:12];
  wire [4:0] rs1    = instr[19:15];
  wire [4:0] rs2    = instr[24:20];
  wire [6:0] funct7 = instr[31:25];

  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011;   // custom-0 = 0x0B

  // ---- immediates (shared leaf cell) ---------------------------------------
  logic [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j;
  three_sipp_esr_immgen u_imm (
    .instr(instr), .imm_i(imm_i), .imm_s(imm_s),
    .imm_b(imm_b), .imm_u(imm_u), .imm_j(imm_j)
  );

  // ---- register file (shared leaf cell) ------------------------------------
  // With a ROB, the architectural RF is written ONLY at in-order commit, so a
  // consumer never reads a not-yet-committed value: busy[rs] gates its issue
  // until the producer retires. WRITE_FIRST is irrelevant to correctness here
  // (issue and commit are on different instructions / cycles) but we keep 0 to
  // match the family's multi-cycle convention.
  logic            rf_we;
  logic [4:0]      rf_wa;
  logic [XLEN-1:0] rf_wd;
  // Raw COMMITTED architectural register reads (rf_rs1/rf_rs2). With ROB-based
  // register renaming these are only the operand VALUE when the source's most
  // recent rename has already committed; otherwise the value is FORWARDED from
  // the producing (still-in-flight) ROB entry — see the rename/forward block.
  logic [XLEN-1:0] rf_rs1, rf_rs2;
  three_sipp_esr_regfile #(.WRITE_FIRST(0)) u_rf (
    .clk(clk),
    .ra1(rs1), .ra2(rs2), .rd1(rf_rs1), .rd2(rf_rs2),
    .we(rf_we), .wa(rf_wa), .wd(rf_wd)
  );
  // Forwarded operands presented to the WHOLE datapath (ALU/branch/store/AMO/
  // jalr/MDU/RVFI capture). Defined combinationally in the RENAME block below;
  // declared here so the datapath (which references rs1_val/rs2_val) sees them.
  logic [XLEN-1:0] rs1_val, rs2_val;

  // ---- SHADOW register file (branch resolution read ports) -----------------
  // A SECOND copy of the architectural RF, written by the exact same commit
  // write (rf_we/rf_wa/rf_wd), giving two INDEPENDENT async read ports used to
  // resolve a SPECULATIVE conditional branch when it reaches the ROB head. At
  // the head every older producer has already committed into this shadow copy,
  // so a read here returns the branch's architecturally-final compare operands.
  // It never affects the primary datapath — purely a resolution read port.
  logic [4:0]      brs_ra1, brs_ra2;
  logic [XLEN-1:0] brs_rd1, brs_rd2;
  three_sipp_esr_regfile #(.WRITE_FIRST(0)) u_rf_shadow (
    .clk(clk),
    .ra1(brs_ra1), .ra2(brs_ra2), .rd1(brs_rd1), .rd2(brs_rd2),
    .we(rf_we), .wa(rf_wa), .wd(rf_wd)
  );

  // ==========================================================================
  // Instruction classification
  // ==========================================================================
  wire is_op     = (opcode == OP_OP);
  wire is_opimm  = (opcode == OP_OPIMM);
  wire is_load   = (opcode == OP_LOAD);
  wire is_store  = (opcode == OP_STORE);
  wire is_branch = (opcode == OP_BRANCH);
  wire is_jal    = (opcode == OP_JAL);
  wire is_jalr   = (opcode == OP_JALR);
  wire is_lui    = (opcode == OP_LUI);
  wire is_auipc  = (opcode == OP_AUIPC);
  wire is_custom = (opcode == OP_CUSTOM0);

  // M-extension: OP with funct7 == 0000001
  wire is_muldiv = is_op && (funct7 == 7'b0000001);

  // ---- RV32 'A' (atomics) inline decode ------------------------------------
  // AMO opcode 0101111, funct3=010 (word). funct5 = instr[31:27] selects the op.
  // LR.W arms a reservation; SC.W stores rs2 iff the reservation still matches;
  // AMO<op>.W is a read-modify-write. All three write rd. Atomics are executed
  // as FULLY SERIALIZING instructions (issued only when the ROB is empty so the
  // single dmem port is free of any committing store and memory is quiescent).
  localparam logic [6:0] OP_AMO = 7'b0101111;
  wire        is_amo     = (opcode == OP_AMO) && (funct3 == 3'b010);
  wire [4:0]  amo_f5     = instr[31:27];
  wire        is_lr      = is_amo && (amo_f5 == 5'b00010);   // LR.W
  wire        is_sc      = is_amo && (amo_f5 == 5'b00011);   // SC.W
  wire        is_amo_rmw = is_amo && !is_lr && !is_sc;       // AMO<op>.W

  // does this instruction write a register?
  wire writes_rd = (is_op | is_opimm | is_load | is_jal | is_jalr |
                    is_lui | is_auipc | is_custom | is_amo) && (rd != 5'd0);

  // does it read rs1 / rs2 as an architectural source?
  wire uses_rs1 = is_op | is_opimm | is_load | is_store | is_branch |
                  is_jalr | is_amo |                            // AMO/LR/SC read rs1 (addr)
                  (is_custom && (funct3 == 3'b010)); // SBBUSY reads rs1
  wire uses_rs2 = is_op | is_store | is_branch | (is_amo && !is_lr); // AMO/SC read rs2

  // ==========================================================================
  // SCOREBOARD (observability shadow) — per-architectural-register busy vector.
  //   busy[r] mirrors "arch reg r has an in-flight (uncommitted) producer": set
  //   when a writer of r ISSUES, cleared when that producer COMMITS. With the
  //   RENAME MAP below, busy[] no longer GATES issue for correctness (renaming
  //   removes the WAW/WAR false hazards that busy[] used to serialize on, and a
  //   RAW consumer now FORWARDS from the producing ROB entry the moment it is
  //   done rather than waiting for commit). busy[] survives only so the specialty
  //   ISA (SBSNAP/SBBUSY) and the sb_busy_mask observability port keep working.
  // ==========================================================================
  // busy[r] is now a pure DERIVED view of the rename map (declared below): r has
  // an in-flight (uncommitted) producer exactly when its map points into the ROB.
  // Deriving it combinationally from rat_inrob keeps it correct under WAW (two
  // producers of the same name in flight) with no separate flip-flop to desync.
  // x0 is forced 0. (busy[] no longer gates issue — it is observability only.)
  logic [31:0] busy;
  assign sb_busy_mask = busy;

  // ==========================================================================
  // REGISTER RENAMING — ROB-based (P6/Tomasulo-style) rename map (RAT).
  //   Removes FALSE dependencies: independent instructions that happen to reuse
  //   the same architectural destination name (WAW) or write a name an older op
  //   still reads (WAR) NO LONGER serialize — each writer is renamed to point at
  //   its OWN ROB entry as the value's home, so a later writer of the same name
  //   simply re-points the map without stalling behind the earlier one.
  //
  //   rat_inrob[a] : 1 => the newest value of arch reg a lives in an in-flight
  //                  ROB entry (rat_tag[a]); 0 => it is COMMITTED (in the arch RF).
  //   rat_tag[a]   : ROB index of that in-flight producer (valid when rat_inrob).
  //   x0 is never renamed (always reads 0 from the RF).
  //
  //   OPERAND READ / FORWARDING: a source that maps into the ROB reads the
  //   producer's result the cycle it is DONE (forwarded from rob_val), and stalls
  //   ONLY while that producer is not-yet-done (a TRUE RAW dependency). A source
  //   mapped to the arch RF reads rf_rs1/rf_rs2 directly.
  //
  //   RAT RESTORE: on a precise trap FLUSH or a branch MISPREDICT the whole ROB
  //   younger window is discarded; committed state is precise in the arch RF and
  //   (for a mispredict) only the resolved branch — which writes no register —
  //   survives. So the correct rename state is "everything committed": every
  //   rat_inrob clears to 0 (see the sequential flush/mispredict handlers).
  // ==========================================================================
  logic            rat_inrob [0:31];
  logic [RW-1:0]   rat_tag   [0:31];

  // Derived busy mask (see comment at busy declaration): busy[r]=rat_inrob[r].
  integer bmi;
  always_comb begin
    busy = 32'd0;
    for (bmi = 1; bmi < 32; bmi = bmi + 1) busy[bmi] = rat_inrob[bmi];
  end

  // Source-1 / source-2 rename lookups (combinational).
  wire         s1_inrob = (rs1 != 5'd0) && rat_inrob[rs1];
  wire         s2_inrob = (rs2 != 5'd0) && rat_inrob[rs2];
  wire [RW-1:0] s1_tag  = rat_tag[rs1];
  wire [RW-1:0] s2_tag  = rat_tag[rs2];
  // producer-done? (its result is available in rob_val to forward)
  wire         s1_prod_done = s1_inrob && rob_done[s1_tag];
  wire         s2_prod_done = s2_inrob && rob_done[s2_tag];

  // Forwarded operands: RF value when committed, else the producing ROB entry's
  // result (only sampled when that producer is done; the stall logic guarantees
  // an issuing instruction never consumes a not-done producer).
  always_comb begin
    rs1_val = s1_inrob ? rob_val[s1_tag] : rf_rs1;
    rs2_val = s2_inrob ? rob_val[s2_tag] : rf_rs2;
  end

  // ==========================================================================
  // BRANCH PREDICTOR — BTB + gshare BHT + RAS (fetch-stage lookup)
  //   Mechanism mirrors three_sipp_esr_core's proven predictor. Lookup is combinational
  //   on the current fetch PC. The prediction only matters when a CONDITIONAL
  //   BRANCH cannot resolve at issue because its compare operands are BUSY — the
  //   predictor then supplies a speculative next-PC so the front-end runs ahead
  //   instead of freezing. Everything is corrected in program order at the ROB
  //   head, so a wrong prediction only costs cycles, never correctness.
  // ==========================================================================
  localparam int unsigned BHT_ENTRIES = (1 << BHT_BITS);
  localparam int unsigned BTB_ENTRIES = (1 << BTB_BITS);
  localparam int unsigned BTB_TAGW    = XLEN - BTB_BITS - 1;   // pc[31:BTB_BITS+1]

  logic [1:0]           bht [0:BHT_ENTRIES-1];   // 2-bit saturating counters
  logic                 btb_valid [0:BTB_ENTRIES-1];
  logic [BTB_TAGW-1:0]  btb_tag   [0:BTB_ENTRIES-1];
  logic [XLEN-1:0]      btb_tgt   [0:BTB_ENTRIES-1];
  logic                 btb_isjal [0:BTB_ENTRIES-1];
  logic [GHR_BITS-1:0]  ghist;                    // global history register

  // ---- fetch-stage prediction lookup ---------------------------------------
  // Halfword-granular index (pc[1] included) — with RVC a 4-byte branch can sit
  // at a 2-byte-aligned PC, so pc[1] must participate or a neighbouring 2-byte
  // op aliases onto the branch's BTB entry.
  wire [BHT_BITS-1:0] bht_rd_idx = pc[BHT_BITS:1] ^ ghist[BHT_BITS-1:0];
  wire [BTB_BITS-1:0] btb_rd_idx = pc[BTB_BITS:1];
  wire [BTB_TAGW-1:0] btb_rd_tag = pc[XLEN-1:BTB_BITS+1];
  wire                btb_hit = BPRED && btb_valid[btb_rd_idx] &&
                                (btb_tag[btb_rd_idx] == btb_rd_tag);
  wire                bht_taken = bht[bht_rd_idx][1];   // MSB of 2-bit counter
  wire                predict_taken  = btb_hit && (btb_isjal[btb_rd_idx] || bht_taken);
  wire [XLEN-1:0]     predict_target = btb_tgt[btb_rd_idx];

  // ==========================================================================
  // MDU (single multi-cycle functional unit)
  // ==========================================================================
  logic            mdu_start;
  logic            mdu_busy;
  logic            mdu_done;
  logic [XLEN-1:0] mdu_result;
  md_op_e          mdu_op;
  logic [RW-1:0]   mdu_tag;     // ROB slot the in-flight mul/div belongs to

  three_sipp_esr_muldiv u_mdu (
    .clk(clk), .rst(rst),
    .start(mdu_start), .op(mdu_op), .a(rs1_val), .b(rs2_val),
    .busy(mdu_busy), .done(mdu_done), .result(mdu_result)
  );

  // ==========================================================================
  // REORDER BUFFER — circular queue, allocate at tail, commit at head.
  //   done[i]     : entry i has computed its result and may commit when it is
  //                 the head.
  //   Each entry records everything needed to COMMIT in order: rd/value (reg
  //   write), the store request (addr/wdata/be/is_store), the trap request,
  //   plus PC/instr for the retire trace.
  // ==========================================================================
  logic            rob_valid   [0:ROB_N-1];
  logic            rob_done    [0:ROB_N-1];
  logic [4:0]      rob_rd      [0:ROB_N-1];
  logic            rob_rd_we   [0:ROB_N-1];   // writes a register at commit
  logic [XLEN-1:0] rob_val     [0:ROB_N-1];   // register write value
  logic [XLEN-1:0] rob_pc      [0:ROB_N-1];
  logic [31:0]     rob_instr   [0:ROB_N-1];
  logic            rob_is_store[0:ROB_N-1];
  logic [XLEN-1:0] rob_st_addr [0:ROB_N-1];
  logic [XLEN-1:0] rob_st_data [0:ROB_N-1];
  logic [3:0]      rob_st_be   [0:ROB_N-1];
  logic            rob_st_hi   [0:ROB_N-1];   // second (base+4) beat pending?
  logic [XLEN-1:0] rob_st_addr2[0:ROB_N-1];   // base+4 addr for crossing store
  logic [XLEN-1:0] rob_st_data2[0:ROB_N-1];
  logic [3:0]      rob_st_be2  [0:ROB_N-1];
  logic            rob_is_trap [0:ROB_N-1];
  logic            rob_is_mdu  [0:ROB_N-1];   // waiting on the MDU

  // ---- SPECULATIVE conditional-branch fields (predictor) -------------------
  // A branch that issued speculatively (its compare operands were BUSY) is
  // recorded here and RESOLVED at the ROB head. It stays !done until resolved.
  //   rob_is_specbr : this entry is a speculatively-issued conditional branch
  //   rob_br_f3     : funct3 (BEQ/BNE/BLT/BGE/BLTU/BGEU) for the compare
  //   rob_br_off    : PC-relative B-immediate (taken target = pc + off)
  //   rob_br_pred   : predicted direction (taken?) recorded at issue
  //   rob_br_ghist  : GHR snapshot at issue (for gshare BHT update)
  logic            rob_is_specbr[0:ROB_N-1];
  logic [2:0]      rob_br_f3    [0:ROB_N-1];
  logic [XLEN-1:0] rob_br_off   [0:ROB_N-1];
  logic            rob_br_pred  [0:ROB_N-1];
  logic            rob_br_c     [0:ROB_N-1];   // compressed branch (length 2)
  logic [GHR_BITS-1:0] rob_br_ghist[0:ROB_N-1];

  // ---- RVFI capture fields (recorded AT ISSUE, replayed AT COMMIT) ----------
  // Everything the RVFI checker needs beyond what commit already tracks. These
  // are the values SEEN BY the instruction when it issued, so they describe the
  // retiring instruction exactly (rs1/rs2 read, memory access, next PC).
  logic [4:0]      rob_rs1a    [0:ROB_N-1];   // rs1 architectural addr (0 if unused)
  logic [4:0]      rob_rs2a    [0:ROB_N-1];   // rs2 architectural addr (0 if unused)
  logic [XLEN-1:0] rob_rs1v    [0:ROB_N-1];   // rs1 value read at issue
  logic [XLEN-1:0] rob_rs2v    [0:ROB_N-1];   // rs2 value read at issue
  logic [XLEN-1:0] rob_pcw     [0:ROB_N-1];   // next PC (pc_wdata) for this insn
  logic [XLEN-1:0] rob_memaddr [0:ROB_N-1];   // aligned mem access addr (load/store)
  logic [3:0]      rob_memrmask[0:ROB_N-1];   // load byte-read mask (word-relative)
  logic [3:0]      rob_memwmask[0:ROB_N-1];   // store byte-write mask (word-relative)
  logic [XLEN-1:0] rob_memrdata[0:ROB_N-1];   // load data word read (word-aligned)
  logic [XLEN-1:0] rob_memwdata[0:ROB_N-1];   // store data word (word-aligned)
  logic            rob_intr    [0:ROB_N-1];   // first insn of a trap handler

  logic [RW-1:0]   rob_head, rob_tail;
  logic [RW:0]     rob_count;                 // 0..ROB_N occupancy
  assign rob_occupancy = {{(32-RW-1){1'b0}}, rob_count};

  wire rob_full  = (rob_count == ROB_N[RW:0]);
  wire rob_empty = (rob_count == 0);

  // ==========================================================================
  // Hazard / issue gating
  //   RAW: stall if a source reg the instruction reads is busy (older
  //        uncommitted producer). WAW/WAR: stall if the dest reg is busy.
  //   Structural: no free ROB entry, or the single MDU is occupied and this is
  //   a new mul/div.
  // ==========================================================================
  // TRUE RAW only: stall a source whose renamed producer is still in the ROB and
  // NOT YET DONE. A source whose producer is done forwards (no stall); a source
  // mapped to the committed arch RF never stalls. (Renaming has already removed
  // the WAW/WAR false hazards the old busy[]-gated scoreboard serialized on.)
  wire src1_hazard_raw = uses_rs1 && s1_inrob && ~rob_done[s1_tag];
  wire src2_hazard_raw = uses_rs2 && s2_inrob && ~rob_done[s2_tag];

  // ---- SPECULATIVE BRANCH gate ---------------------------------------------
  // A CONDITIONAL BRANCH whose compare operand(s) are BUSY normally freezes the
  // front-end until the producer commits. With the predictor we instead issue
  // it SPECULATIVELY: it does not read its operands now (they are captured only
  // as register INDICES and resolved from the architectural RF at the ROB head),
  // so its source hazards are SUPPRESSED here. A branch with ready operands
  // resolves at issue exactly as before (no speculation, zero risk).
  wire br_operands_busy = is_branch && (src1_hazard_raw | src2_hazard_raw);
  wire br_spec = BPRED && br_operands_busy;   // this branch issues speculatively

  // suppress the branch's own source hazards when it will issue speculatively
  wire src1_hazard = src1_hazard_raw & ~br_spec;
  wire src2_hazard = src2_hazard_raw & ~br_spec;
  // WAW/WAR FALSE hazard is GONE: a writer of rd is renamed to its own ROB slot,
  // so it no longer stalls behind an older uncommitted writer of the same name.
  wire dst_hazard  = 1'b0;
  wire mdu_structural = is_muldiv && mdu_busy;
  wire rob_structural = rob_full;

  // MEMORY ORDERING: stores DEFER their memory write to commit, so a younger
  // LOAD must not read memory before an OLDER uncommitted store writes it
  // (store->load RAW through memory). We conservatively stall a load's issue
  // while ANY store is still in flight in the ROB (uncommitted). Stores commit
  // in program order from the head, so this is a short serialization and keeps
  // memory strictly ordered. (inflight_stores declared below.)
  logic [RW:0] inflight_stores;
  wire mem_order_stall = is_load && (inflight_stores != 0);

  // ATOMIC SERIALIZATION: an AMO/LR/SC touches the single dmem port for BOTH a
  // read and a write. Loads read at issue and stores write at commit, so the
  // port is only guaranteed free when the ROB is EMPTY (no older op in flight,
  // nothing committing this or next cycle). We therefore hold an atomic in the
  // front-end until the ROB drains completely, then run it as a self-contained
  // (1- or 2-beat) RMW at issue. (rob_empty is declared above.)
  wire amo_serial_stall = is_amo && !rob_empty;

  wire issue_stall = src1_hazard | src2_hazard | dst_hazard |
                     mdu_structural | rob_structural | mem_order_stall |
                     amo_serial_stall;

  // ==========================================================================
  // FAST functional unit (single-cycle): ALU, branch compare, mem addr, custom
  // ==========================================================================
  // ---- ALU op decode -------------------------------------------------------
  alu_op_e alu_op;
  logic [XLEN-1:0] alu_a, alu_b, alu_y;

  always_comb begin
    alu_op = ALU_ADD;
    if (is_op || is_opimm) begin
      unique case (funct3)
        3'b000: begin
          if (is_op && funct7[5]) alu_op = ALU_SUB;
          else                    alu_op = ALU_ADD;
        end
        3'b001: alu_op = ALU_SLL;
        3'b010: alu_op = ALU_SLT;
        3'b011: alu_op = ALU_SLTU;
        3'b100: alu_op = ALU_XOR;
        3'b101: begin
          if (funct7[5]) alu_op = ALU_SRA;
          else           alu_op = ALU_SRL;
        end
        3'b110: alu_op = ALU_OR;
        3'b111: alu_op = ALU_AND;
      endcase
    end else if (is_lui) begin
      alu_op = ALU_PASS_B;
    end
  end

  // ALU operand selection
  always_comb begin
    alu_a = rs1_val;
    alu_b = rs2_val;
    if (is_opimm)      begin alu_a = rs1_val; alu_b = imm_i; end
    else if (is_op)    begin alu_a = rs1_val; alu_b = rs2_val; end
    else if (is_lui)   begin alu_a = 32'd0;   alu_b = imm_u; end
    else if (is_auipc) begin alu_a = pc;      alu_b = imm_u; end
    else if (is_load)  begin alu_a = rs1_val; alu_b = imm_i; end
    else if (is_store) begin alu_a = rs1_val; alu_b = imm_s; end
    else if (is_jalr)  begin alu_a = rs1_val; alu_b = imm_i; end
  end

  three_sipp_esr_alu u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

  // ---- MDU op decode -------------------------------------------------------
  always_comb begin
    unique case (funct3)
      3'b000: mdu_op = MD_MUL;
      3'b001: mdu_op = MD_MULH;
      3'b010: mdu_op = MD_MULHSU;
      3'b011: mdu_op = MD_MULHU;
      3'b100: mdu_op = MD_DIV;
      3'b101: mdu_op = MD_DIVU;
      3'b110: mdu_op = MD_REM;
      default:mdu_op = MD_REMU;
    endcase
  end

  // ---- branch compare ------------------------------------------------------
  logic branch_taken;
  always_comb begin
    branch_taken = 1'b0;
    if (is_branch) begin
      unique case (funct3)
        3'b000: branch_taken = (rs1_val == rs2_val);                   // BEQ
        3'b001: branch_taken = (rs1_val != rs2_val);                   // BNE
        3'b100: branch_taken = ($signed(rs1_val) <  $signed(rs2_val)); // BLT
        3'b101: branch_taken = ($signed(rs1_val) >= $signed(rs2_val)); // BGE
        3'b110: branch_taken = (rs1_val <  rs2_val);                   // BLTU
        3'b111: branch_taken = (rs1_val >= rs2_val);                   // BGEU
        default: branch_taken = 1'b0;
      endcase
    end
  end

  // ---- memory address / access sizing --------------------------------------
  wire [XLEN-1:0] mem_addr = alu_y;               // rs1 + imm
  wire [1:0]      mem_off  = mem_addr[1:0];        // byte offset within word

  wire is_mem      = is_load | is_store;
  wire mem_cross   = ((funct3[1:0] == 2'b10) && (mem_off != 2'b00)) ||
                     ((funct3[1:0] == 2'b01) && (mem_off == 2'b11));

  // 8-byte (dual-word) store window and byte-enable window, placed at the byte
  // offset. Low word feeds beat0 (aligned base), high word feeds the base+4 beat.
  wire [31:0] st_raw = (funct3[1:0]==2'b00) ? {24'b0, rs2_val[7:0]}  :
                       (funct3[1:0]==2'b01) ? {16'b0, rs2_val[15:0]} :
                                              rs2_val;
  wire [63:0] st_win = {32'b0, st_raw} << {mem_off, 3'b000};
  wire [7:0]  be_win = (((funct3[1:0]==2'b00) ? 8'h01 :
                         (funct3[1:0]==2'b01) ? 8'h03 : 8'h0F)) << mem_off;

  // ==========================================================================
  // ISSUE control
  //   An instruction issues (allocates a ROB entry) when not stalled and not in
  //   the middle of a load's 2nd memory beat. Loads read memory AT ISSUE (their
  //   value is captured into the ROB); stores DEFER their memory write to
  //   COMMIT (precise). Branch/jump redirect PC at issue (front-end steering).
  // ==========================================================================
  logic        mem_beat2;       // registered: driving 2nd LOAD beat this cycle
  logic [31:0] ld_w0;           // captured low word from load beat1 / AMO old word

  // ---- RV32 'A' atomic engine state ----------------------------------------
  // Reservation register (single hart): LR arms it; SC or any plain store clears
  // it. amo_beat2 sequences the AMO<op> read-modify-write: beat1 reads the old
  // word (captured into ld_w0), beat2 writes op(old,rs2). LR.W and SC.W are
  // single-beat. Atomics only run while the ROB is empty, so ld_w0/mem_beat2 are
  // otherwise idle and safe to reuse for the AMO load word.
  logic            resv_valid;
  logic [XLEN-1:0] resv_addr;
  logic            amo_beat2;    // registered: AMO<op> is on its store (2nd) beat
  // The single dmem port cannot serve a committing store's WRITE and an issuing
  // load's READ in the same cycle (different addresses). When a store commits,
  // block a memory-accessing instruction from issuing this cycle (it retries
  // next cycle). Non-memory ops may still issue freely.
  wire  commit_mem_busy;        // a store is using the dmem port this cycle
  // NOTE: mem_beat2 does NOT gate issue — on a crossing load's 2nd beat the SAME
  // load re-issues (PC was held), reads base+4, assembles the value, and only
  // THEN allocates its ROB entry (issue_is_fast excludes the beat1 stall).
  // Debug freeze: while a halt is pending (draining) or we are halted, no new
  // instruction may issue. 1'b0 when RISCV_DEBUG is not defined -> no effect.
`ifdef RISCV_DEBUG
  wire  dbg_issue_block = dbg_freeze_issue;
`else
  wire  dbg_issue_block = 1'b0;
`endif
  wire  issue_fire = ~rst & ~issue_stall & ~flush & ~br_mispredict & ~store_beat2
                     & ~fetch_hold                       // straddle beat1: not ready
                     & ~dbg_issue_block                  // debug halt/drain gate
                     & ~(commit_mem_busy & is_mem);

  // a conditional branch is issuing SPECULATIVELY this cycle (operands busy).
  wire  br_spec_fire = issue_fire & br_spec;

  wire mem_load_fire  = issue_fire && is_load;
  wire load_beat_stall = mem_load_fire && mem_cross && ~mem_beat2;

  // dispatch a mul/div to the MDU this cycle (combinational start latches the
  // current operands). Guarded by issue_fire so a stalled cycle never dispatches.
  assign mdu_start = issue_fire && is_muldiv && ~mdu_busy;

  // ---- LOAD memory access (executes at issue; 2 beats if crossing) ----------
  // Loads never modify architectural state, so they read at issue to capture
  // their value into the ROB entry; the rd write still commits in order.
  wire [XLEN-1:0] ld_addr = mem_cross
      ? ({mem_addr[XLEN-1:2], 2'b00} + (mem_beat2 ? 32'd4 : 32'd0))
      : mem_addr;
  // dmem read: a fresh load OR an atomic load beat (LR / AMO beat1). Atomics run
  // only when the ROB is empty, so these never collide with mem_load_fire.
  assign dmem_re   = mem_load_fire | amo_do_load;
  // Stores are driven at COMMIT (see commit block below) — NOT here.
  wire        commit_store_fire;
  wire [XLEN-1:0] commit_store_addr;
  wire [3:0]      commit_store_be;
  wire [XLEN-1:0] commit_store_data;
  // dmem write port is owned by the committing store. The single dmem port's
  // address is muxed (store commit wins, else the load read address) in the
  // commit section below, since a committing store and an issuing load do not
  // share a cycle in this single-issue pipeline (the front-end holds while a
  // crossing store commits, and an aligned store commit is one cycle).
  // store_beat2 (declared below) selects the crossing store's base+4 beat.
  // dmem write: a committing store OR an atomic store (SC-ok / AMO beat2). The
  // atomic path takes priority; atomics run only with an empty ROB so no store
  // is committing in the same cycle.
  assign dmem_we    = commit_store_fire | amo_do_store;
  assign dmem_be    = amo_do_store       ? 4'b1111
                    : ~commit_store_fire ? 4'b0000
                    : store_beat2        ? rob_st_be2[rob_head]
                    :                      commit_store_be;
  assign dmem_wdata = amo_do_store  ? amo_wdata
                    : store_beat2   ? rob_st_data2[rob_head] : commit_store_data;

  // ---- load result extraction (unified 2-beat shift path) ------------------
  wire [63:0] ld_comb = mem_beat2 ? {dmem_rdata, ld_w0} : {32'b0, dmem_rdata};
  wire [63:0] ld_sh   = ld_comb >> {mem_off, 3'b000};
  wire [7:0]  lb_byte = ld_sh[7:0];
  wire [15:0] lh_half = ld_sh[15:0];
  logic [XLEN-1:0] load_val;
  always_comb begin
    unique case (funct3)
      3'b000: load_val = {{24{lb_byte[7]}},  lb_byte};   // LB
      3'b001: load_val = {{16{lh_half[15]}}, lh_half};   // LH
      3'b010: load_val = ld_sh[31:0];                    // LW
      3'b100: load_val = {24'd0, lb_byte};               // LBU
      3'b101: load_val = {16'd0, lh_half};               // LHU
      default:load_val = ld_sh[31:0];
    endcase
  end

  // ==========================================================================
  // RV32 'A' atomic engine (combinational drive; runs only when ROB is empty)
  //   Address = rs1 word-aligned. LR.W: 1-beat load, arm reservation, rd<-word.
  //   SC.W: if reservation matches, write rs2 (rd<-0) else fail (rd<-1); clears
  //   the reservation. AMO<op>.W: beat1 reads old word (into ld_w0), beat2 writes
  //   op(old,rs2); rd<-old word. Because the ROB is empty at issue, no committing
  //   store or in-flight load owns the dmem port — the atomic drives it directly.
  // ==========================================================================
  // AMO/LR/SC address is rs1 EXACTLY (no immediate) — do NOT use alu_y here, as
  // the ALU operand mux does not special-case AMO and would add rs2.
  wire [XLEN-1:0] amo_addr_al = {rs1_val[XLEN-1:2], 2'b00};    // rs1 word-aligned
  wire            amo_fire    = issue_fire && is_amo;
  wire            sc_ok       = resv_valid && (resv_addr == amo_addr_al);

  // AMO<op> RMW: beat1 loads (amo_fire && is_amo_rmw && !amo_beat2), beat2 stores.
  wire amo_rmw_b1 = amo_fire && is_amo_rmw && ~amo_beat2;      // load  beat
  wire amo_rmw_b2 = amo_fire && is_amo_rmw &&  amo_beat2;      // store beat

  // old memory word for the RMW: beat1 reads combinationally (dmem_rdata); beat2
  // uses the captured ld_w0. LR reads dmem_rdata directly.
  wire [XLEN-1:0] amo_old = amo_beat2 ? ld_w0 : dmem_rdata;
  logic [XLEN-1:0] amo_res;   // op(old, rs2) written back on the store beat
  always_comb unique case (amo_f5)
    5'b00001: amo_res = rs2_val;                                              // SWAP
    5'b00000: amo_res = amo_old + rs2_val;                                    // ADD
    5'b00100: amo_res = amo_old ^ rs2_val;                                    // XOR
    5'b01100: amo_res = amo_old & rs2_val;                                    // AND
    5'b01000: amo_res = amo_old | rs2_val;                                    // OR
    5'b10000: amo_res = ($signed(amo_old) < $signed(rs2_val)) ? amo_old : rs2_val; // MIN
    5'b10100: amo_res = ($signed(amo_old) > $signed(rs2_val)) ? amo_old : rs2_val; // MAX
    5'b11000: amo_res = (amo_old < rs2_val) ? amo_old : rs2_val;              // MINU
    5'b11100: amo_res = (amo_old > rs2_val) ? amo_old : rs2_val;              // MAXU
    default:  amo_res = rs2_val;
  endcase

  // dmem port drive for atomics (combinational): LR + AMO-beat1 read; SC(ok) +
  // AMO-beat2 write. Full-word accesses (be=1111).
  wire            amo_do_load  = amo_fire && (is_lr || amo_rmw_b1);
  wire            amo_do_store = amo_fire && ((is_sc && sc_ok) || amo_rmw_b2);
  wire [XLEN-1:0] amo_wdata    = is_sc ? rs2_val : amo_res;    // SC stores rs2

  // AMO<op> beat1 must hold the front-end one cycle so beat2 can write. LR/SC and
  // the AMO store beat complete in a single issuing cycle.
  wire amo_beat_stall = amo_rmw_b1;

  // architectural rd result of the atomic: LR/AMO<op> -> old word; SC -> 0/1.
  wire [XLEN-1:0] amo_rd_val = is_sc ? (sc_ok ? 32'd0 : 32'd1)
                             : is_lr ? dmem_rdata
                             :         ld_w0;   // AMO<op>: old word captured beat1

  // ==========================================================================
  // OoO observability counters (see specialty ISA)
  // ==========================================================================
  logic [31:0] ooo_count_r;      // # of out-of-order COMPLETIONS observed
  assign sb_ooo_count = ooo_count_r;
  logic [31:0] commit_id_r;      // program-order commit sequence number
  assign rob_commit_id = commit_id_r;

  // RVFI monotonic retire-order counter: increments by exactly 1 on every RVFI
  // retirement (== every retire_now, trap retires included). Program order.
  logic [63:0] rvfi_order_r;

  // LIVE "waiting behind an in-flight older op" count: number of ROB entries
  // that are done but NOT yet committed while some OLDER entry is still not
  // done. Computed combinationally over the ROB.
  logic [31:0] late_waiters;
  integer li; logic seen_notdone;
  always_comb begin
    late_waiters = 32'd0;
    seen_notdone = 1'b0;
    for (li = 0; li < ROB_N; li = li + 1) begin
      // walk from head to tail in program order
      logic [RW-1:0] idx; logic in_range;
      idx = rob_head + li[RW-1:0];
      // entry is occupied if within [head, head+count)
      in_range = (li[RW:0] < rob_count);
      if (in_range) begin
        if (!rob_done[idx]) seen_notdone = 1'b1;
        else if (seen_notdone) late_waiters = late_waiters + 32'd1;
      end
    end
  end

  // ---- custom-0 specialty results ------------------------------------------
  logic [XLEN-1:0] custom_val;
  always_comb begin
    unique case (funct3)
      3'b000:  custom_val = busy;                          // SBSNAP
      3'b001:  custom_val = ooo_count_r;                   // SBOOO
      3'b010:  custom_val = {31'd0, busy[rs1_val[4:0]]};   // SBBUSY
      3'b011:  custom_val = late_waiters;                  // SBLATE (live)
      3'b100:  custom_val = rob_occupancy;                 // ROBOCC
      3'b101:  custom_val = commit_id_r;                   // ROBHID
      default: custom_val = 32'd0;
    endcase
  end

  // ==========================================================================
  // Value produced AT ISSUE for a single-cycle (fast) op.
  // ==========================================================================
  logic [XLEN-1:0] issue_val;
  always_comb begin
    if      (is_amo)            issue_val = amo_rd_val; // LR/SC/AMO<op> rd result
    else if (is_load)           issue_val = load_val;
    else if (is_jal || is_jalr) issue_val = pc + pc_incr; // link = next seq PC (2 or 4)
    else if (is_custom)         issue_val = custom_val;
    else                        issue_val = alu_y; // op/opimm/lui/auipc
  end

  // ==========================================================================
  // RVFI capture (computed AT ISSUE for the entry being allocated).
  //   pc_wdata = the ARCHITECTURAL next PC of THIS instruction (branch/jump
  //   target when taken, else sequential pc+incr). It ignores front-end hold /
  //   trap redirect artifacts, so pc_wdata[n] == pc_rdata[n+1] holds across the
  //   committed stream (except across a precise trap, which the checker exempts).
  // ==========================================================================
  logic [XLEN-1:0] issue_pc_wdata;
  always_comb begin
    issue_pc_wdata = pc_plus4;                              // sequential default
    if      (is_branch && branch_taken) issue_pc_wdata = br_target;
    else if (is_jal)                    issue_pc_wdata = jal_target;
    else if (is_jalr)                   issue_pc_wdata = jalr_target;
  end

  // Word-relative load/store byte masks for the issuing instruction (the low,
  // beat0 word — matches the family's single-word RVFI mem convention). Derived
  // from the same be_win used by the store datapath.
  wire [3:0] issue_wmask = is_store ? be_win[3:0] : 4'd0;
  wire [3:0] issue_rmask = is_load  ? (((funct3[1:0]==2'b00) ? 4'h1 :
                                        (funct3[1:0]==2'b01) ? 4'h3 : 4'hF)
                                       << mem_off) : 4'd0;
  // aligned word address of the memory access (load or store).
  wire [XLEN-1:0] issue_memaddr = {mem_addr[XLEN-1:2], 2'b00};
  // load: the beat0 (low, aligned base) word read. For a crossing load the ROB
  // entry is allocated on beat2, where the low word is in ld_w0 and dmem_rdata
  // is the high word — so report ld_w0 there; otherwise the current dmem_rdata.
  // store: the beat0 write word.
  wire [XLEN-1:0] issue_memrdata = is_load  ? (mem_beat2 ? ld_w0 : dmem_rdata) : 32'd0;
  wire [XLEN-1:0] issue_memwdata = is_store ? st_win[31:0] : 32'd0;

  // is this a single-cycle op that is DONE at issue (fills its ROB entry now)?
  // An AMO<op> beat1 (amo_beat_stall) is NOT done — it completes on beat2. LR,
  // SC and the AMO store beat all complete in their issuing cycle.
  wire issue_is_fast = issue_fire && ~is_muldiv & ~load_beat_stall & ~amo_beat_stall;
  // an issuing load that is NOT crossing (or on its 2nd beat) completes now;
  // a crossing load stalls beat1 (handled by load_beat_stall) and completes on
  // beat2 — issue_is_fast already excludes load_beat_stall.

  // ==========================================================================
  // MDU completion → write the (older) ROB entry out of order
  // ==========================================================================
  wire mdu_fresh_done = mdu_done;

  // ==========================================================================
  // COMMIT — in-order, from the ROB head. One retire per cycle.
  // ==========================================================================
  wire       head_valid = rob_valid[rob_head];
  wire       head_done  = head_valid && rob_done[rob_head];
  wire       do_commit  = head_done & ~rst;

  wire [4:0]      head_rd    = rob_rd     [rob_head];
  wire            head_rd_we = rob_rd_we  [rob_head];
  wire [XLEN-1:0] head_val   = rob_val    [rob_head];
  wire            head_store = rob_is_store[rob_head];
  wire            head_trap  = rob_is_trap [rob_head];
  wire [XLEN-1:0] head_pc    = rob_pc     [rob_head];
  wire [31:0]     head_instr = rob_instr  [rob_head];

  // ==========================================================================
  // SPECULATIVE BRANCH RESOLUTION at the ROB head
  //   A speculatively-issued conditional branch sits at the head with done=0.
  //   Every OLDER instruction has already committed, so its compare operands are
  //   architecturally final in the SHADOW register file. We read them, compute
  //   the ACTUAL direction/target, compare against the prediction, and:
  //     * correct  -> mark the entry DONE this cycle so it retires next cycle;
  //     * wrong    -> raise br_mispredict: FLUSH every YOUNGER entry, redirect PC
  //                   to the correct next-PC, and repair the predictor.
  //   Either way the architectural outcome is identical to the non-speculative
  //   core — the branch's effect on PC is applied precisely, in program order.
  // ==========================================================================
  wire            head_specbr = rob_valid[rob_head] & rob_is_specbr[rob_head]
                                & ~rob_done[rob_head];
  // shadow-RF read ports resolve the head branch's operands (0 when idle).
  // While halted, port 1 is repurposed for abstract GPR READs (no spec branch
  // can be resolving with an empty ROB, so there is no conflict).
`ifdef RISCV_DEBUG
  wire            dbg_gpr_re = debug_mode & abs_start & ~abs_write;
  assign brs_ra1 = head_specbr ? rob_rs1a[rob_head]
                 : dbg_gpr_re  ? abs_regno : 5'd0;
`else
  assign brs_ra1 = head_specbr ? rob_rs1a[rob_head] : 5'd0;
`endif
  assign brs_ra2 = head_specbr ? rob_rs2a[rob_head] : 5'd0;
  wire [2:0]      hb_f3 = rob_br_f3[rob_head];
  logic           hb_taken;
  always_comb begin
    unique case (hb_f3)
      3'b000: hb_taken = (brs_rd1 == brs_rd2);                     // BEQ
      3'b001: hb_taken = (brs_rd1 != brs_rd2);                     // BNE
      3'b100: hb_taken = ($signed(brs_rd1) <  $signed(brs_rd2));   // BLT
      3'b101: hb_taken = ($signed(brs_rd1) >= $signed(brs_rd2));   // BGE
      3'b110: hb_taken = (brs_rd1 <  brs_rd2);                     // BLTU
      3'b111: hb_taken = (brs_rd1 >= brs_rd2);                     // BGEU
      default:hb_taken = 1'b0;
    endcase
  end
  wire [XLEN-1:0] hb_taken_tgt = rob_pc[rob_head] + rob_br_off[rob_head];
  wire [XLEN-1:0] hb_seq_pc    = rob_pc[rob_head] + (rob_br_c[rob_head] ? 32'd2 : 32'd4);
  // the architecturally-correct next PC of the branch
  wire [XLEN-1:0] hb_actual_pc = hb_taken ? hb_taken_tgt : hb_seq_pc;
  // predicted next PC recorded at issue (what the front-end actually fetched)
  wire [XLEN-1:0] hb_pred_pc   = rob_br_pred[rob_head] ? hb_taken_tgt : hb_seq_pc;
  // resolve this cycle (head is an unresolved spec branch, not in reset)
  wire            hb_resolve   = head_specbr & ~rst & ~flush;
  wire            hb_correct   = (hb_taken == rob_br_pred[rob_head]);
  // MISPREDICT: the head spec branch resolved the wrong way -> redirect+flush.
  wire            br_mispredict     = hb_resolve & ~hb_correct;
  wire [XLEN-1:0] br_redirect_target = hb_actual_pc;

  // store commit drives the dmem write port (precise: only when the store is
  // the oldest in-flight instruction and it is done).
  assign commit_store_fire = do_commit & head_store & ~head_trap;
  assign commit_store_addr = rob_st_addr[rob_head];
  assign commit_store_be   = rob_st_be  [rob_head];
  assign commit_store_data = rob_st_data[rob_head];
  // Note: crossing stores commit their 2nd beat via a dedicated commit-hold
  // (rob_st_hi) — see the sequential block; for a crossing store we hold the
  // head one extra cycle to write base+4.

  // register write at commit
  always_comb begin
    rf_we = 1'b0; rf_wa = 5'd0; rf_wd = 32'd0;
    if (do_commit && head_rd_we && (head_rd != 5'd0) && ~head_trap) begin
      rf_we = 1'b1; rf_wa = head_rd; rf_wd = head_val;
    end
`ifdef RISCV_DEBUG
    // Abstract GPR WRITE (halted): commit is idle while halted, so we borrow the
    // architectural write port. Writes BOTH primary and shadow RF (shared port).
    else if (dbg_gpr_we) begin
      rf_we = 1'b1; rf_wa = abs_regno; rf_wd = abs_wdata;
    end
`endif
  end

  // For a crossing store we need the base+4 address on the write port during the
  // 2nd commit beat; multiplex the store address here.
  logic store_beat2;   // registered: committing head store's 2nd beat
  assign commit_mem_busy = commit_store_fire | store_beat2;
  assign dmem_addr = amo_fire    ? amo_addr_al          // atomic read/write beat
                   : store_beat2 ? rob_st_addr2[rob_head]
                   : commit_store_fire ? commit_store_addr
                   : ld_addr;

  // ==========================================================================
  // Trap / precise-exception support (for the directed test).
  //   An instruction can carry a trap request in its ROB entry. When it reaches
  //   the head, we take the trap AT COMMIT (precise), latch mcause/mepc-like
  //   observability regs, FLUSH the whole ROB (younger entries never commit),
  //   and redirect the front-end to a trap vector.
  //   ILLEGAL-instruction detection: a custom-0 funct3 we don't implement, or a
  //   configurable "trap opcode" via SYSTEM ecall/ebreak. To stay 100% within
  //   the RV32IM compliance envelope (which never exercises these), traps are
  //   only ever raised by:
  //     * ECALL / EBREAK (opcode SYSTEM, funct3=000)  -> synchronous trap
  //   Compliance tests DO use ecall as their pass/fail syscall, but this core's
  //   compliance harness terminates via a tohost store BEFORE any ecall retires
  //   in normal flow; to be safe we make ECALL a precise trap that jumps to
  //   TRAP_VEC and is fully flush-precise, matching real behavior. Compliance is
  //   re-verified to remain 50/50 with this in place.
  // ==========================================================================
  localparam logic [6:0] OP_SYSTEM_L = 7'b1110011;
  wire is_system = (opcode == OP_SYSTEM_L);
  wire is_ecall  = is_system && (funct3 == 3'b000) && (instr[31:20] == 12'h000);
  wire is_ebreak = is_system && (funct3 == 3'b000) && (instr[31:20] == 12'h001);
  wire issue_traps = issue_fire && (is_ecall | is_ebreak);

  localparam logic [XLEN-1:0] TRAP_VEC = 32'h0000_0000;  // (observability only)
  logic [XLEN-1:0] trap_epc_r;      // PC of the trapping instruction (precise)
  logic [31:0]     trap_cause_r;    // 11 = ecall-from-M, 3 = ebreak
  logic            trap_taken_r;    // sticky: a precise trap has been taken
  logic [31:0]     flushed_count_r; // # of younger entries flushed by a trap

  // flush pulse: asserted the cycle a trapping head commits.
  wire flush = do_commit & head_trap;

  // ==========================================================================
  // Next-PC / control transfer (front-end steering happens at ISSUE)
  // ==========================================================================
  // sequential advance is +2 for a compressed instruction, +4 for a full one.
  wire [XLEN-1:0] pc_incr     = cur_is_c ? 32'd2 : 32'd4;
  wire [XLEN-1:0] pc_plus4    = pc + pc_incr;
  wire [XLEN-1:0] br_target   = pc + imm_b;   // B-imm is offset from current PC
  wire [XLEN-1:0] jal_target  = pc + imm_j;   // J-imm is offset from current PC
  wire [XLEN-1:0] jalr_target = (rs1_val + imm_i) & ~32'd1;

  // The front-end holds (pc stays) whenever issue stalls, or we are on a load's
  // 1st beat, or a store's 2nd commit beat freezes issue this cycle.
  // Hold PC on: any issue stall, a crossing load's 1st beat (load_beat_stall),
  // or a crossing store's 2nd commit beat (store_beat2). On a crossing load's
  // 2nd beat (mem_beat2) the load COMPLETES and PC must ADVANCE, so mem_beat2 is
  // intentionally NOT a hold condition here.
  // Also hold on an AMO<op> 1st (load) beat so the same atomic re-issues next
  // cycle for its 2nd (store) beat; on beat2 the atomic completes and PC advances.
  // Also hold on a straddling instruction's 1st fetch beat (fetch_hold) so the
  // same PC re-fetches next cycle to read the high half.
  wire hold_front = issue_stall | load_beat_stall | store_beat2 | amo_beat_stall
                  | fetch_hold | (commit_mem_busy & is_mem);

  // Speculative-branch predicted next-PC (used only when br_spec fires): steer to
  // the predicted target if predict_taken, else fall through sequentially. The
  // branch's ACTUAL direction is resolved at the ROB head and corrected there.
  wire [XLEN-1:0] spec_next = predict_taken ? predict_target : pc_plus4;

  always_comb begin
    pc_next = pc_plus4;
    if (flush)                          pc_next = TRAP_VEC;         // precise trap
    else if (br_mispredict)             pc_next = br_redirect_target;// branch correction
    else if (hold_front)                pc_next = pc;               // stall/replay
    else if (br_spec_fire)              pc_next = spec_next;        // speculative branch
    else if (is_branch && branch_taken) pc_next = br_target;
    else if (is_jal)                    pc_next = jal_target;
    else if (is_jalr)                   pc_next = jalr_target;
`ifdef RISCV_DEBUG
    // Debug overrides (highest priority): while halted OR draining-to-halt, hold
    // PC so the front end is frozen at the halt boundary. On resume, redirect to
    // the saved dpc so execution continues exactly where it was halted.
    if (dbg_resume)                     pc_next = dpc_r;            // resume from dpc
    else if (debug_mode | halt_pending) pc_next = pc;              // frozen / draining
`endif
  end
  // NOTE: an ecall/ebreak does NOT stop fetch — younger ops keep issuing into
  // the ROB behind it and may COMPLETE. Only when the trapping entry reaches the
  // ROB head is the trap TAKEN (precise): the flush then discards every younger
  // (already-completed) entry and redirects PC. This is what makes the trap
  // precise w.r.t. out-of-order completion.

  // ==========================================================================
  // ROB allocation-decode: what does the issuing instruction put in its entry?
  // ==========================================================================
  wire alloc_fire   = issue_is_fast | mdu_start;  // an entry is allocated
  wire alloc_rd_we  = writes_rd;
  wire alloc_store  = issue_fire && is_store && ~load_beat_stall;
  wire alloc_trap   = issue_traps;

  // store request captured at issue (address/data/be), including crossing 2nd
  // beat. Computed from the same st_win/be_win used before.
  wire [XLEN-1:0] st_base  = mem_cross ? {mem_addr[XLEN-1:2], 2'b00} : mem_addr;
  wire [3:0]      st_be_lo = be_win[3:0];
  wire [3:0]      st_be_hi = be_win[7:4];

  // ==========================================================================
  // RISC-V Debug Module — hart-side implementation (RISCV_DEBUG-gated)
  // ==========================================================================
  //   Minimal-but-real external-triggered debug. All state and effects here are
  //   inside `ifdef RISCV_DEBUG so the compliance / SoC build (no RISCV_DEBUG)
  //   is byte-for-byte identical to the verified non-debug core.
  //
  //   HALT (precise): haltreq (or an EBREAK retiring while the debugger has armed
  //   halt-on-break) sets halt_pending. While pending, ISSUE is gated so no new
  //   instruction enters the ROB; the in-flight window DRAINS. When the ROB is
  //   empty we enter Debug Mode at a clean instruction boundary — save PC into
  //   dpc, set dcsr.cause, and freeze the front end (PC held, issue gated). No
  //   instruction retires while halted, so the architectural register/CSR/memory
  //   state is precise and stable for the debugger to inspect.
  //
  //   ABSTRACT GPR ACCESS (while halted): a single-cycle abstract command.
  //     * READ  — mux the SHADOW regfile read port (idle while halted, since no
  //               speculative branch can be resolving) onto abs_regno; the value
  //               is returned in abs_rdata.
  //     * WRITE — drive the architectural commit write port (rf_we/rf_wa/rf_wd),
  //               which is otherwise idle while halted (nothing commits). The
  //               same write updates BOTH the primary and shadow regfiles (they
  //               share this write port), keeping them coherent. Takes effect on
  //               the next clock edge, in time to be read back or used on resume.
  //   abs_done pulses one cycle after abs_start; abs_rdata holds the last read.
  //
  //   RESUME: resumereq clears Debug Mode; the front end restarts from dpc (any
  //   debug-written register value is already in the RF, so it is in effect).
  // ==========================================================================
`ifdef RISCV_DEBUG
  logic            debug_mode;    // hart is halted in Debug Mode
  logic            halt_pending;  // haltreq latched; draining ROB before halting
  logic [XLEN-1:0] dpc_r;         // saved PC on halt
  logic [2:0]      dcsr_cause_r;  // dcsr.cause: 1=ebreak, 3=haltreq, 4=step
  logic [XLEN-1:0] abs_rdata_r;   // last abstract-read value
  logic            abs_done_r;    // abstract-command-complete pulse (registered)
  logic            abs_read_reg;  // an abstract READ is registered this cycle
  logic [4:0]      abs_read_no;   // ...for this GPR (read result available next)

  // Enter Debug Mode when a halt is pending and the ROB has fully drained (a
  // precise instruction boundary: nothing older is in flight, nothing younger
  // has issued). A resume request pulls us back out.
  wire dbg_enter  = halt_pending & rob_empty & ~debug_mode;
  wire dbg_resume = debug_mode & resumereq;

  // While a halt is pending OR we are halted, ISSUE is gated (see issue_fire).
  wire dbg_freeze_issue = halt_pending | debug_mode;

  // An abstract WRITE command (halted) drives the shared commit write port.
  wire dbg_gpr_we = debug_mode & abs_start & abs_write & (abs_regno != 5'd0);

  // Debug status outputs.
  assign dbg_halted = debug_mode;
  assign dpc_o      = dpc_r;
  assign dcsr_o     = {23'd0, dcsr_cause_r, 6'd0};   // cause in bits [8:6]
  assign abs_rdata  = abs_rdata_r;
  assign abs_done   = abs_done_r;
`endif

  // ==========================================================================
  // Sequential state
  // ==========================================================================
  integer k;
  always_ff @(posedge clk) begin
    if (rst) begin
      pc            <= RESET_PC;
      for (k = 0; k < 32; k = k + 1) begin
        rat_inrob[k] <= 1'b0;      // all arch regs start COMMITTED (in the RF)
        rat_tag[k]   <= '0;
      end
      ooo_count_r   <= 32'd0;
      commit_id_r   <= 32'd0;
      rvfi_order_r  <= 64'd0;
      mem_beat2     <= 1'b0;
      ld_w0         <= 32'd0;
      store_beat2   <= 1'b0;
      resv_valid    <= 1'b0;
      resv_addr     <= 32'd0;
      amo_beat2     <= 1'b0;
      strad_beat2   <= 1'b0;
      strad_lo      <= 16'd0;
      ir_valid      <= 1'b0;
      ir            <= 32'd0;
      rob_head      <= '0;
      rob_tail      <= '0;
      rob_count     <= '0;
      inflight_stores <= '0;
      mdu_tag       <= '0;
      trap_epc_r    <= 32'd0;
      trap_cause_r  <= 32'd0;
      trap_taken_r  <= 1'b0;
      flushed_count_r <= 32'd0;
`ifdef RISCV_DEBUG
      debug_mode    <= 1'b0;
      halt_pending  <= 1'b0;
      dpc_r         <= 32'd0;
      dcsr_cause_r  <= 3'd0;
      abs_rdata_r   <= 32'd0;
      abs_done_r    <= 1'b0;
      abs_read_reg  <= 1'b0;
      abs_read_no   <= 5'd0;
`endif
      for (k = 0; k < ROB_N; k = k + 1) begin
        rob_valid[k]    <= 1'b0;
        rob_done[k]     <= 1'b0;
        rob_rd[k]       <= 5'd0;
        rob_rd_we[k]    <= 1'b0;
        rob_val[k]      <= 32'd0;
        rob_pc[k]       <= 32'd0;
        rob_instr[k]    <= 32'd0;
        rob_is_store[k] <= 1'b0;
        rob_st_addr[k]  <= 32'd0;
        rob_st_data[k]  <= 32'd0;
        rob_st_be[k]    <= 4'd0;
        rob_st_hi[k]    <= 1'b0;
        rob_st_addr2[k] <= 32'd0;
        rob_st_data2[k] <= 32'd0;
        rob_st_be2[k]   <= 4'd0;
        rob_is_trap[k]  <= 1'b0;
        rob_is_mdu[k]   <= 1'b0;
        rob_is_specbr[k]<= 1'b0;
        rob_br_f3[k]    <= 3'd0;
        rob_br_off[k]   <= 32'd0;
        rob_br_pred[k]  <= 1'b0;
        rob_br_c[k]     <= 1'b0;
        rob_br_ghist[k] <= '0;
        rob_rs1a[k]     <= 5'd0;
        rob_rs2a[k]     <= 5'd0;
        rob_rs1v[k]     <= 32'd0;
        rob_rs2v[k]     <= 32'd0;
        rob_pcw[k]      <= 32'd0;
        rob_memaddr[k]  <= 32'd0;
        rob_memrmask[k] <= 4'd0;
        rob_memwmask[k] <= 4'd0;
        rob_memrdata[k] <= 32'd0;
        rob_memwdata[k] <= 32'd0;
        rob_intr[k]     <= 1'b0;
      end
    end else begin
      pc <= pc_next;

`ifdef RISCV_DEBUG
      // -------------------- DEBUG MODULE sequencing -------------------------
      // Latch a halt request (from the DM or an ebreak) into halt_pending; it
      // stays pending until the ROB drains and we enter Debug Mode.
      if (haltreq & ~debug_mode & ~halt_pending)
        halt_pending <= 1'b1;

      // Enter Debug Mode at a clean boundary (ROB drained). Save PC, set cause.
      if (dbg_enter) begin
        debug_mode   <= 1'b1;
        halt_pending <= 1'b0;
        dpc_r        <= pc;       // pc is held while draining, so this is precise
        dcsr_cause_r <= 3'd3;     // 3 = haltreq
      end

      // Resume: leave Debug Mode; pc_next already steers to dpc_r this cycle.
      if (dbg_resume)
        debug_mode <= 1'b0;

      // Abstract command completion + read capture (single cycle, while halted).
      abs_done_r  <= 1'b0;
      if (debug_mode & abs_start) begin
        // READ: brs_rd1 is the async shadow read of abs_regno this cycle.
        if (~abs_write) abs_rdata_r <= (abs_regno == 5'd0) ? 32'd0 : brs_rd1;
        // WRITE takes effect via rf_we (dbg_gpr_we) at this same edge.
        abs_done_r <= 1'b1;       // command complete (pulse)
      end
`endif

      // ---------------- RVFI retire-order counter ---------------------------
      // Bump on EVERY RVFI retirement (final commit of an entry, whether a
      // normal op or a trapping instruction). retire_now excludes a crossing
      // store's 1st (held) beat, so exactly one bump per architectural retire.
      if (retire_now) rvfi_order_r <= rvfi_order_r + 64'd1;

      // ---------------- LOAD misaligned 2-beat sequencing -------------------
      // A branch-mispredict redirect ABORTS any in-progress front-end fetch
      // sequencing: the speculative younger ops were flushed, so their load /
      // straddle beats are void and PC is being redirected. Force the front-end
      // multi-beat state back to idle so the redirected fetch starts clean.
      if (br_mispredict) begin
        mem_beat2   <= 1'b0;
        strad_beat2 <= 1'b0;
        ir_valid    <= 1'b0;
      end else begin
        if (load_beat_stall) ld_w0 <= dmem_rdata;   // capture word0 (loads)
        mem_beat2 <= load_beat_stall;               // next cycle drives beat2

        // ------------- RVC straddle 2-beat fetch sequencing ---------------
        // beat1 of a straddling full instruction: capture its low half (the high
        // half of the current aligned word) and advance to beat2 next cycle.
        if (fetch_straddle) strad_lo <= imem_rdata[31:16];
        strad_beat2 <= fetch_straddle;

        // beat2 assembles the full instruction — LATCH it into the fetch buffer
        // so it stays stable across any multi-beat EXECUTION (AMO RMW / load
        // beats) that holds PC. Released once the instruction retires from the
        // front-end (PC advances to the next instruction).
        if (strad_beat2) begin
          ir       <= strad_asm;
          ir_valid <= 1'b1;
        end else if (ir_valid && (pc_next != pc)) begin
          ir_valid <= 1'b0;    // buffered straddling insn has issued; PC moved on
        end
      end

      // ---------------- ATOMIC (A) 2-beat sequencing ------------------------
      // AMO<op> beat1: capture the freshly-read old memory word for beat2's
      // op(old,rs2) writeback and for the rd result. amo_beat2 advances to the
      // store beat next cycle; it self-clears after the store beat.
      if (amo_rmw_b1) ld_w0 <= dmem_rdata;
      amo_beat2 <= amo_rmw_b1;

      // ---------------- LR/SC reservation (single hart) ---------------------
      // LR arms the reservation on its (word-aligned) address; SC clears it; a
      // plain store COMMIT to the same word also clears it (memory was written
      // out from under the reservation). Atomics run only with an empty ROB, so
      // an LR/SC and a committing store never coincide.
      if (amo_fire && is_lr) begin
        resv_valid <= 1'b1;
        resv_addr  <= amo_addr_al;
      end else if (amo_fire && is_sc) begin
        resv_valid <= 1'b0;
      end else if (commit_store_fire &&
                   ({rob_st_addr[rob_head][XLEN-1:2],2'b00} == resv_addr)) begin
        resv_valid <= 1'b0;
      end

      // ---------------- FLUSH on precise trap -------------------------------
      // A trapping head committed: clear the whole ROB, clear busy, redirect.
      if (flush) begin
        for (k = 0; k < ROB_N; k = k + 1) begin
          rob_valid[k] <= 1'b0;
          rob_done[k]  <= 1'b0;
          rob_is_mdu[k]<= 1'b0;
        end
        rob_head  <= '0;
        rob_tail  <= '0;
        rob_count <= '0;
        inflight_stores <= '0;
        // RAT restore: the whole in-flight window is discarded; committed state is
        // precise in the arch RF, so every arch reg maps back to the RF (busy=0).
        for (k = 0; k < 32; k = k + 1) rat_inrob[k] <= 1'b0;
        // precise architectural trap state
        trap_taken_r    <= 1'b1;
        trap_epc_r      <= head_pc;
        trap_cause_r    <= (head_instr[20]) ? 32'd3 : 32'd11; // ebreak:3 ecall:11
        // # of YOUNGER (still in ROB) entries that got flushed = occupancy-1
        flushed_count_r <= (rob_count >= 1) ? (rob_count - 1) : 32'd0;

      // ---------------- BRANCH MISPREDICT: partial flush --------------------
      // The head speculative branch resolved the WRONG way. Every YOUNGER entry
      // was fetched down the wrong path -> discard it. The branch itself stays,
      // now RESOLVED: mark it done (retires next cycle) with its corrected next
      // PC (pc_wdata). PC is redirected to hb_actual_pc via pc_next. All busy
      // bits belong to the (now-flushed) younger ops or to already-committed
      // older producers, so busy clears to 0 exactly (the branch writes no reg).
      end else if (br_mispredict) begin
        for (k = 0; k < ROB_N; k = k + 1) begin
          // keep ONLY the head branch entry; flush every other (younger) entry.
          if (k[RW-1:0] != rob_head) begin
            rob_valid[k] <= 1'b0;
            rob_done[k]  <= 1'b0;
            rob_is_mdu[k]<= 1'b0;
          end
        end
        // resolve the head branch in place
        rob_done[rob_head]     <= 1'b1;
        rob_is_specbr[rob_head]<= 1'b0;
        rob_pcw[rob_head]      <= hb_actual_pc;   // corrected RVFI next-PC
        rob_rs1v[rob_head]     <= brs_rd1;        // corrected RVFI operand reads
        rob_rs2v[rob_head]     <= brs_rd2;
        rob_tail  <= rob_head + 1'b1;             // tail just past the branch
        rob_count <= {{RW{1'b0}}, 1'b1};          // only the branch remains
        inflight_stores <= '0;
        // RAT restore: every YOUNGER renamed producer was just flushed; the only
        // surviving entry is the branch (writes no register), so every arch reg
        // maps back to the committed arch RF (busy derives to 0).
        for (k = 0; k < 32; k = k + 1) rat_inrob[k] <= 1'b0;
        // If a flushed younger op owned the MDU, its result is now stale — the
        // completion write is guarded by rob_is_mdu[mdu_tag]/rob_valid so a
        // drained result is harmlessly dropped (the entry is invalid).

      end else begin

        // ------------- resolve a CORRECTLY-predicted spec branch ------------
        // Operands matched the prediction: mark the head branch done so it
        // retires normally next cycle, and fix its RVFI next-PC to the resolved
        // (correct) value. No flush — the speculative path was right.
        if (hb_resolve && hb_correct) begin
          rob_done[rob_head]      <= 1'b1;
          rob_is_specbr[rob_head] <= 1'b0;
          rob_pcw[rob_head]       <= hb_actual_pc;
          rob_rs1v[rob_head]      <= brs_rd1;   // corrected RVFI operand reads
          rob_rs2v[rob_head]      <= brs_rd2;
        end

        // ------------- ALLOCATE a ROB entry at the tail (in-order) ----------
        if (alloc_fire) begin
          rob_valid[rob_tail]    <= 1'b1;
          rob_pc[rob_tail]       <= pc;
          rob_instr[rob_tail]    <= instr;
          rob_rd[rob_tail]       <= rd;
          rob_rd_we[rob_tail]    <= alloc_rd_we;
          rob_is_store[rob_tail] <= alloc_store;
          rob_is_trap[rob_tail]  <= alloc_trap;
          rob_is_mdu[rob_tail]   <= mdu_start;
          // done immediately for fast ops; not-done for MDU ops OR a SPECULATIVE
          // branch (which must resolve from committed operands at the ROB head).
          rob_done[rob_tail]     <= issue_is_fast & ~br_spec_fire;
          rob_val[rob_tail]      <= issue_val;
          // ---- speculative conditional-branch resolution info --------------
          rob_is_specbr[rob_tail]<= br_spec_fire;
          rob_br_f3[rob_tail]    <= funct3;
          rob_br_off[rob_tail]   <= imm_b;
          rob_br_pred[rob_tail]  <= predict_taken;
          rob_br_c[rob_tail]     <= cur_is_c;
          rob_br_ghist[rob_tail] <= ghist;
          // store request
          rob_st_addr[rob_tail]  <= st_base;
          rob_st_data[rob_tail]  <= st_win[31:0];
          rob_st_be[rob_tail]    <= st_be_lo;
          rob_st_hi[rob_tail]    <= alloc_store && mem_cross;
          rob_st_addr2[rob_tail] <= st_base + 32'd4;
          rob_st_data2[rob_tail] <= st_win[63:32];
          rob_st_be2[rob_tail]   <= st_be_hi;
          // ---- RVFI capture (values SEEN BY this instruction at issue) ------
          rob_rs1a[rob_tail]     <= uses_rs1 ? rs1 : 5'd0;
          rob_rs2a[rob_tail]     <= uses_rs2 ? rs2 : 5'd0;
          rob_rs1v[rob_tail]     <= uses_rs1 ? rs1_val : 32'd0;
          rob_rs2v[rob_tail]     <= uses_rs2 ? rs2_val : 32'd0;
          rob_pcw[rob_tail]      <= issue_pc_wdata;
          rob_memaddr[rob_tail]  <= issue_memaddr;
          rob_memrmask[rob_tail] <= issue_rmask;
          rob_memwmask[rob_tail] <= issue_wmask;
          rob_memrdata[rob_tail] <= issue_memrdata;
          rob_memwdata[rob_tail] <= issue_memwdata;
          rob_intr[rob_tail]     <= trap_taken_r; // first insn after a taken trap
          // ---- RENAME the destination -------------------------------------
          // Point arch reg rd's map at THIS ROB entry (its value's new home).
          // A later writer of rd will simply re-point past us — no WAW stall.
          // (busy[] derives from rat_inrob, so this also marks rd busy.)
          if (writes_rd && (rd != 5'd0)) begin
            rat_inrob[rd] <= 1'b1;
            rat_tag[rd]   <= rob_tail;
          end
          if (mdu_start) mdu_tag <= rob_tail;
          rob_tail  <= rob_tail + 1'b1;
          // count update combined with commit below
        end

        // ------------- MDU completion writes its (older) entry OoO ----------
        // The div finishing here fills an entry that was allocated earlier; if
        // younger entries are already done, this is an out-of-order completion.
        if (mdu_fresh_done && rob_valid[mdu_tag] && ~rob_done[mdu_tag]
            && rob_is_mdu[mdu_tag]) begin
          rob_done[mdu_tag] <= 1'b1;
          rob_val[mdu_tag]  <= mdu_result;
          rob_is_mdu[mdu_tag] <= 1'b0;
          // OoO-completion detector: does any YOUNGER entry (allocated after
          // mdu_tag, still in flight) already have done==1? If so, that younger
          // op completed before this older div -> count an OoO completion.
          begin : ooo_detect
            integer j; logic [RW-1:0] idx2; logic younger_done; logic past_tag;
            younger_done = 1'b0; past_tag = 1'b0;
            for (j = 0; j < ROB_N; j = j + 1) begin
              idx2 = rob_head + j[RW-1:0];
              if (j[RW:0] < rob_count) begin
                if (past_tag && rob_done[idx2]) younger_done = 1'b1;
                if (idx2 == mdu_tag) past_tag = 1'b1;
              end
            end
            if (younger_done) ooo_count_r <= ooo_count_r + 32'd1;
          end
        end

        // ------------- COMMIT from the head (in program order) --------------
        // A crossing store needs 2 write beats; on the 1st commit cycle we set
        // store_beat2 and HOLD the head for one more cycle to write base+4.
        if (do_commit && ~head_trap) begin
          if (head_store && rob_st_hi[rob_head] && ~store_beat2) begin
            // 1st store beat done this cycle; arm the 2nd beat, keep the head.
            store_beat2 <= 1'b1;
          end else begin
            // final commit of this entry (fast op, load, aligned store, or the
            // 2nd beat of a crossing store): retire it.
            store_beat2         <= 1'b0;
            rob_valid[rob_head] <= 1'b0;
            rob_done[rob_head]  <= 1'b0;
            rob_head            <= rob_head + 1'b1;
            commit_id_r         <= commit_id_r + 32'd1;
            // RAT retire: the committed value is now in the arch RF. If this arch
            // reg's map STILL points at the committing entry (no younger writer
            // re-renamed it), fall the map back to the RF. If a younger writer
            // already re-pointed rat_tag[head_rd] past us, leave it alone — that
            // in-flight producer still owns the newest value.
            // NOTE on same-cycle hazards vs. the allocate above (both may write
            // rat_*[head_rd] with nonblocking assigns; this commit block is LATER
            // in source order so it would otherwise clobber the allocate). We
            // SUPPRESS the commit's map clear when a same-cycle allocate re-renames
            // the SAME arch reg — the allocate's fresh in-flight mapping must win.
            if (head_rd_we && (head_rd != 5'd0) &&
                ~(alloc_fire && writes_rd && (rd != 5'd0) && (rd == head_rd))) begin
              if (rat_inrob[head_rd] && (rat_tag[head_rd] == rob_head))
                rat_inrob[head_rd] <= 1'b0;
            end
          end
        end

        // ------------- ROB occupancy bookkeeping ----------------------------
        // net change = +alloc - (final commit this cycle). A crossing-store 1st
        // beat is NOT a final commit (head held), so it doesn't decrement.
        begin : occ
          logic did_alloc; logic did_retire; logic did_alloc_st; logic did_retire_st;
          did_alloc  = alloc_fire;
          did_retire = do_commit && ~head_trap &&
                       ~(head_store && rob_st_hi[rob_head] && ~store_beat2);
          unique case ({did_alloc, did_retire})
            2'b10: rob_count <= rob_count + 1'b1;
            2'b01: rob_count <= rob_count - 1'b1;
            default: rob_count <= rob_count;   // 00 or 11 -> no change
          endcase
          // in-flight store bookkeeping (a store both alloc'd and retired in the
          // same cycle is impossible here: a store cannot be head and tail-new
          // simultaneously when it must first pass through the ROB, but guard it)
          did_alloc_st  = alloc_fire && alloc_store;
          did_retire_st = did_retire && head_store;
          unique case ({did_alloc_st, did_retire_st})
            2'b10: inflight_stores <= inflight_stores + 1'b1;
            2'b01: inflight_stores <= inflight_stores - 1'b1;
            default: inflight_stores <= inflight_stores;
          endcase
        end
      end
    end
  end

  // ==========================================================================
  // BRANCH-PREDICTOR UPDATE (gshare BHT + BTB + GHR)
  //   Two training sources, both for CONDITIONAL branches only (the only ops
  //   whose prediction is ever consumed here):
  //     * a SPECULATIVE branch resolving at the ROB head (hb_resolve): use its
  //       recorded PC / ghist snapshot and the resolved actual direction/target.
  //     * a NON-speculative branch resolving at ISSUE (operands were ready):
  //       train from the live PC / ghist and its computed branch_taken.
  //   Purely advisory state — never gates correctness, only future accuracy.
  // ==========================================================================
  // pick the training source for this cycle (spec resolution takes precedence;
  // a spec resolution and a fresh non-spec branch issue never both need the port
  // in a way that matters — we prefer the resolving one).
  wire                 bp_upd_en;
  wire [XLEN-1:0]      bp_upd_pc;
  wire                 bp_upd_taken;
  wire [XLEN-1:0]      bp_upd_tgt;
  wire [GHR_BITS-1:0]  bp_upd_ghist;

  wire nonspec_br_issue = issue_fire & is_branch & ~br_spec;

  assign bp_upd_en    = BPRED & (hb_resolve | nonspec_br_issue);
  assign bp_upd_pc    = hb_resolve ? rob_pc[rob_head] : pc;
  assign bp_upd_taken = hb_resolve ? hb_taken         : branch_taken;
  assign bp_upd_tgt   = hb_resolve ? hb_taken_tgt     : br_target;
  assign bp_upd_ghist = hb_resolve ? rob_br_ghist[rob_head] : ghist;

  wire [BHT_BITS-1:0] bht_wr_idx = bp_upd_pc[BHT_BITS:1] ^ bp_upd_ghist[BHT_BITS-1:0];
  wire [BTB_BITS-1:0] btb_wr_idx = bp_upd_pc[BTB_BITS:1];
  wire [BTB_TAGW-1:0] btb_wr_tag = bp_upd_pc[XLEN-1:BTB_BITS+1];

  integer bi;
  always_ff @(posedge clk) begin
    if (rst) begin
      ghist <= '0;
      for (bi = 0; bi < BHT_ENTRIES; bi = bi + 1) bht[bi]       <= 2'b01; // weakly N-T
      for (bi = 0; bi < BTB_ENTRIES; bi = bi + 1) btb_valid[bi] <= 1'b0;
    end else if (bp_upd_en) begin
      // 2-bit saturating counter toward the actual direction
      if (bp_upd_taken) bht[bht_wr_idx] <= (bht[bht_wr_idx]==2'b11) ? 2'b11 : bht[bht_wr_idx]+2'b01;
      else              bht[bht_wr_idx] <= (bht[bht_wr_idx]==2'b00) ? 2'b00 : bht[bht_wr_idx]-2'b01;
      // GHR: shift in the outcome
      ghist <= {ghist[GHR_BITS-2:0], bp_upd_taken};
      // BTB: install/refresh the taken target on a taken branch
      if (bp_upd_taken) begin
        btb_valid[btb_wr_idx] <= 1'b1;
        btb_tag  [btb_wr_idx] <= btb_wr_tag;
        btb_tgt  [btb_wr_idx] <= bp_upd_tgt;
        btb_isjal[btb_wr_idx] <= 1'b0;   // conditional branch (not unconditional)
      end
    end
  end

  // ==========================================================================
  // Retire trace — the SINGLE head instruction that commits this cycle.
  //   Strictly program order. A crossing-store 1st beat is NOT a retire.
  // ==========================================================================
  wire retire_now = do_commit &&
                    ~(head_store && rob_st_hi[rob_head] && ~store_beat2);
  assign retire_valid  = retire_now;
  assign retire_pc     = head_pc;
  assign retire_instr  = head_instr;
  assign retire_rd_we  = retire_now && head_rd_we && (head_rd != 5'd0) && ~head_trap;
  assign retire_rd     = head_rd;
  assign retire_rd_val = head_val;

  // ==========================================================================
  // RVFI retirement port — driven from the ROB HEAD on the SAME cycle it
  // commits (retire_now). Because commit is in program order, this single
  // channel is a monotonic, gap-free description of the architectural retire
  // stream. All fields are replayed from what the instruction saw at issue.
  // ==========================================================================
  wire head_wr_reg = head_rd_we && (head_rd != 5'd0) && ~head_trap;

  assign rvfi_valid     = retire_now;
  assign rvfi_order     = rvfi_order_r;
  assign rvfi_insn      = head_instr;
  assign rvfi_trap      = head_trap;
  assign rvfi_halt      = 1'b0;
  assign rvfi_intr      = rob_intr[rob_head];
  assign rvfi_mode      = 2'b11;                 // machine mode (only mode here)
  assign rvfi_ixl       = 2'b01;                 // XLEN==32
  assign rvfi_rs1_addr  = rob_rs1a[rob_head];
  assign rvfi_rs2_addr  = rob_rs2a[rob_head];
  assign rvfi_rs1_rdata = rob_rs1v[rob_head];
  assign rvfi_rs2_rdata = rob_rs2v[rob_head];
  // rd write: 0/0 when the instruction writes no register (x0 or non-writer or
  // trapped) — satisfies the x0 invariant (rd_addr==0 => rd_wdata==0).
  assign rvfi_rd_addr   = head_wr_reg ? head_rd  : 5'd0;
  assign rvfi_rd_wdata  = head_wr_reg ? head_val : 32'd0;
  assign rvfi_pc_rdata  = head_pc;
  // pc_wdata: a precise trap redirects to the trap vector; otherwise the
  // architectural next PC captured at issue.
  assign rvfi_pc_wdata  = head_trap ? TRAP_VEC : rob_pcw[rob_head];
  assign rvfi_mem_addr  = rob_memaddr [rob_head];
  assign rvfi_mem_rmask = rob_memrmask[rob_head];
  assign rvfi_mem_wmask = rob_memwmask[rob_head];
  assign rvfi_mem_rdata = rob_memrdata[rob_head];
  assign rvfi_mem_wdata = rob_memwdata[rob_head];

endmodule
