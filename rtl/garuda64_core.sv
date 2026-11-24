// ============================================================================
// garuda64_core.sv — RV64 variant of the "Garuda" scoreboarded, OoO-retirement
// core. XLEN=64. Self-contained: does NOT depend on the family's 32-bit three_sipp_esr
// leaf cells (those are RV32-locked), so it cannot perturb the RV32 compliance
// path. The 64-bit ALU, immediate generator, and multi-cycle mul/div unit are
// inlined here.
//
// This is a widened, parameterizable sibling of garuda_core.sv. It keeps the
// same Thornton-style scoreboard: a per-architectural-register busy vector gates
// issue, and long-latency mul/div retire OUT OF PROGRAM ORDER relative to the
// younger independent ops that overtake them.
//
// ------------------------------------------------------------ RV64 ISA --------
// Full RV64IM base + M, machine-mode, no compressed. Adds over RV32:
//   * 64-bit registers / ALU / PC / immediates (sign-extension per spec).
//   * *W word ops (result computed on low 32 bits, then sign-extended to 64):
//       OP-32    (0x3B): ADDW SUBW SLLW SRLW SRAW  and  MULW DIVW DIVUW REMW REMUW
//       OP-IMM-32(0x1B): ADDIW SLLIW SRLIW SRAIW
//   * 64-bit / word memory ops: LD (0x03/011), LWU (0x03/110), SD (0x23/011),
//     LW now sign-extends the loaded 32-bit word into 64 bits.
//   * 64-bit shifts use shamt=b[5:0]; the *W word shifts use shamt=b[4:0].
//
// The specialty custom-0 scoreboard instructions (SBSNAP/SBOOO/SBBUSY/SBLATE)
// carry over unchanged (results are XLEN-wide).
//
// The data bus in this RV64 config is 64 bits wide with an 8-bit byte-enable,
// and the SoC/DRAM are 64-bit-word addressed, so naturally-aligned LD/SD are a
// single beat. Misaligned accesses that straddle an 8-byte boundary are handled
// with a 2-beat sequence identical in spirit to the RV32 core's 4-byte version.
// ============================================================================

module garuda64_core #(
  parameter int unsigned XLEN     = 64,
  parameter logic [63:0] RESET_PC = 64'h0000_0000_0000_0000
)(
  input  logic              clk,
  input  logic              rst,

  // Instruction memory (combinational read; 32-bit instruction word)
  output logic [XLEN-1:0]   imem_addr,
  input  logic [31:0]       imem_rdata,

  // Data memory (combinational read, synchronous write in SoC). 64-bit bus.
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [7:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,

  // Retire trace (for co-simulation / debug).
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [31:0]       retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,

  // Scoreboard observability
  output logic [31:0]       sb_busy_mask,
  output logic [31:0]       sb_ooo_count
);

  // ---- local ALU / MDU op enums (private, avoid the 32-bit three_sipp_esr_pkg) ------
  typedef enum logic [3:0] {
    A_ADD, A_SUB, A_SLL, A_SLT, A_SLTU, A_XOR, A_SRL, A_SRA, A_OR, A_AND, A_PASSB
  } aop_e;
  typedef enum logic [2:0] {
    M_MUL, M_MULH, M_MULHSU, M_MULHU, M_DIV, M_DIVU, M_REM, M_REMU
  } mop_e;

  // ---- major opcodes ---------------------------------------------------------
  localparam logic [6:0] OP_LUI     = 7'b0110111;
  localparam logic [6:0] OP_AUIPC   = 7'b0010111;
  localparam logic [6:0] OP_JAL     = 7'b1101111;
  localparam logic [6:0] OP_JALR    = 7'b1100111;
  localparam logic [6:0] OP_BRANCH  = 7'b1100011;
  localparam logic [6:0] OP_LOAD    = 7'b0000011;
  localparam logic [6:0] OP_STORE   = 7'b0100011;
  localparam logic [6:0] OP_OPIMM   = 7'b0010011;
  localparam logic [6:0] OP_OP      = 7'b0110011;
  localparam logic [6:0] OP_OPIMM32 = 7'b0011011;   // RV64 OP-IMM-32 (*IW)
  localparam logic [6:0] OP_OP32    = 7'b0111011;   // RV64 OP-32     (*W)
  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011;

  // ==========================================================================
  // Program counter / fetch
  // ==========================================================================
  logic [XLEN-1:0] pc, pc_next;
  assign imem_addr = pc;
  wire  [31:0]     instr = imem_rdata;

  // ==========================================================================
  // Decode fields
  // ==========================================================================
  wire [6:0] opcode = instr[6:0];
  wire [4:0] rd     = instr[11:7];
  wire [2:0] funct3 = instr[14:12];
  wire [4:0] rs1    = instr[19:15];
  wire [4:0] rs2    = instr[24:20];
  wire [6:0] funct7 = instr[31:25];

  // ---- immediates (64-bit sign extension) ----------------------------------
  wire [XLEN-1:0] imm_i = {{(XLEN-12){instr[31]}}, instr[31:20]};
  wire [XLEN-1:0] imm_s = {{(XLEN-12){instr[31]}}, instr[31:25], instr[11:7]};
  wire [XLEN-1:0] imm_b = {{(XLEN-13){instr[31]}}, instr[31], instr[7],
                           instr[30:25], instr[11:8], 1'b0};
  wire [XLEN-1:0] imm_u = {{(XLEN-32){instr[31]}}, instr[31:12], 12'b0};
  wire [XLEN-1:0] imm_j = {{(XLEN-21){instr[31]}}, instr[31], instr[19:12],
                           instr[20], instr[30:21], 1'b0};

  // ---- register file (inline; x0 hardwired to 0; no WB->read transparency) --
  logic            rf_we;
  logic [4:0]      rf_wa;
  logic [XLEN-1:0] rf_wd;
  logic [XLEN-1:0] regs [1:31];
  integer ri;
  initial for (ri = 1; ri < 32; ri = ri + 1) regs[ri] = '0;
  wire [XLEN-1:0] rs1_val = (rs1 == 5'd0) ? '0 : regs[rs1];
  wire [XLEN-1:0] rs2_val = (rs2 == 5'd0) ? '0 : regs[rs2];

  // ==========================================================================
  // Instruction classification
  // ==========================================================================
  wire is_op      = (opcode == OP_OP);
  wire is_opimm   = (opcode == OP_OPIMM);
  wire is_op32    = (opcode == OP_OP32);
  wire is_opimm32 = (opcode == OP_OPIMM32);
  wire is_load    = (opcode == OP_LOAD);
  wire is_store   = (opcode == OP_STORE);
  wire is_branch  = (opcode == OP_BRANCH);
  wire is_jal     = (opcode == OP_JAL);
  wire is_jalr    = (opcode == OP_JALR);
  wire is_lui     = (opcode == OP_LUI);
  wire is_auipc   = (opcode == OP_AUIPC);
  wire is_custom  = (opcode == OP_CUSTOM0);

  // M-extension: OP or OP-32 with funct7 == 0000001
  wire is_muldiv  = (is_op | is_op32) && (funct7 == 7'b0000001);
  wire is_word    = is_op32 | is_opimm32;   // *W / *IW: 32-bit compute, sext to 64

  wire writes_rd = (is_op | is_opimm | is_op32 | is_opimm32 | is_load | is_jal |
                    is_jalr | is_lui | is_auipc | is_custom) && (rd != 5'd0);

  wire uses_rs1 = is_op | is_opimm | is_op32 | is_opimm32 | is_load | is_store |
                  is_branch | is_jalr | (is_custom && (funct3 == 3'b010));
  wire uses_rs2 = is_op | is_op32 | is_store | is_branch;

  // ==========================================================================
  // SCOREBOARD
  // ==========================================================================
  logic [31:0] busy;
  assign sb_busy_mask = busy;

  logic [4:0]      mdu_rd;
  logic [XLEN-1:0] mdu_pc;
  logic [31:0]     mdu_instr;

  logic            mdu_start;
  logic            mdu_busy;
  logic            mdu_done;
  logic [XLEN-1:0] mdu_result;
  mop_e            mdu_op;
  logic            mdu_word;   // *W multiply/divide: 32-bit op, sext result

  // ==========================================================================
  // Hazard / issue gating
  // ==========================================================================
  wire src1_hazard = uses_rs1 && (rs1 != 5'd0) && busy[rs1];
  wire src2_hazard = uses_rs2 && (rs2 != 5'd0) && busy[rs2];
  wire dst_hazard  = writes_rd && busy[rd];
  wire mdu_structural = is_muldiv && (mdu_busy | mdu_pend_valid);
  wire issue_stall = src1_hazard | src2_hazard | dst_hazard | mdu_structural;

  // ==========================================================================
  // FAST functional unit (single-cycle): ALU, branch, mem addr, custom
  // ==========================================================================
  aop_e alu_op;
  logic [XLEN-1:0] alu_a, alu_b, alu_y;

  always_comb begin
    alu_op = A_ADD;
    if (is_op || is_opimm || is_op32 || is_opimm32) begin
      unique case (funct3)
        3'b000: begin
          // SUB only for OP/OP-32 register form with funct7[5]; ADDI/ADDIW = ADD.
          if ((is_op || is_op32) && funct7[5]) alu_op = A_SUB;
          else                                 alu_op = A_ADD;
        end
        3'b001: alu_op = A_SLL;
        3'b010: alu_op = A_SLT;
        3'b011: alu_op = A_SLTU;
        3'b100: alu_op = A_XOR;
        3'b101: begin
          if (funct7[5]) alu_op = A_SRA;
          else           alu_op = A_SRL;
        end
        3'b110: alu_op = A_OR;
        3'b111: alu_op = A_AND;
      endcase
    end else if (is_lui) begin
      alu_op = A_PASSB;
    end
  end

  always_comb begin
    alu_a = rs1_val;
    alu_b = rs2_val;
    if      (is_opimm)   begin alu_a = rs1_val; alu_b = imm_i; end
    else if (is_opimm32) begin alu_a = rs1_val; alu_b = imm_i; end
    else if (is_op)      begin alu_a = rs1_val; alu_b = rs2_val; end
    else if (is_op32)    begin alu_a = rs1_val; alu_b = rs2_val; end
    else if (is_lui)     begin alu_a = '0;      alu_b = imm_u; end
    else if (is_auipc)   begin alu_a = pc;      alu_b = imm_u; end
    else if (is_load)    begin alu_a = rs1_val; alu_b = imm_i; end
    else if (is_store)   begin alu_a = rs1_val; alu_b = imm_s; end
    else if (is_jalr)    begin alu_a = rs1_val; alu_b = imm_i; end
  end

  // ---- 64-bit ALU with word-mode support -----------------------------------
  // Shift amount: 6 bits for 64-bit shifts, 5 bits for *W word shifts.
  wire [5:0] shamt64 = alu_b[5:0];
  wire [4:0] shamt32 = alu_b[4:0];
  // 32-bit word operands (low halves)
  wire [31:0] a32 = alu_a[31:0];
  wire [31:0] b32 = alu_b[31:0];
  logic [31:0] wres;   // 32-bit word ALU result (before sign-extend)
  logic [XLEN-1:0] fullres;

  always_comb begin
    // full 64-bit computation
    unique case (alu_op)
      A_ADD:   fullres = alu_a + alu_b;
      A_SUB:   fullres = alu_a - alu_b;
      A_SLL:   fullres = alu_a << shamt64;
      A_SLT:   fullres = ($signed(alu_a) < $signed(alu_b)) ? {{(XLEN-1){1'b0}},1'b1} : '0;
      A_SLTU:  fullres = (alu_a < alu_b) ? {{(XLEN-1){1'b0}},1'b1} : '0;
      A_XOR:   fullres = alu_a ^ alu_b;
      A_SRL:   fullres = alu_a >> shamt64;
      A_SRA:   fullres = $unsigned($signed(alu_a) >>> shamt64);
      A_OR:    fullres = alu_a | alu_b;
      A_AND:   fullres = alu_a & alu_b;
      A_PASSB: fullres = alu_b;
      default: fullres = '0;
    endcase

    // 32-bit word computation (for *W / *IW ops)
    unique case (alu_op)
      A_ADD:   wres = a32 + b32;
      A_SUB:   wres = a32 - b32;
      A_SLL:   wres = a32 << shamt32;
      A_SRL:   wres = a32 >> shamt32;
      A_SRA:   wres = $unsigned($signed(a32) >>> shamt32);
      default: wres = a32;   // other funct3 are illegal in *W but decode harmlessly
    endcase

    // final ALU output: word ops sign-extend the 32-bit result into 64 bits
    if (is_word) alu_y = {{(XLEN-32){wres[31]}}, wres};
    else         alu_y = fullres;
  end

  // ---- MDU op decode --------------------------------------------------------
  always_comb begin
    unique case (funct3)
      3'b000: mdu_op = M_MUL;
      3'b001: mdu_op = M_MULH;
      3'b010: mdu_op = M_MULHSU;
      3'b011: mdu_op = M_MULHU;
      3'b100: mdu_op = M_DIV;
      3'b101: mdu_op = M_DIVU;
      3'b110: mdu_op = M_REM;
      default:mdu_op = M_REMU;
    endcase
  end
  // MULW/DIVW/DIVUW/REMW/REMUW map to the low-word div/rem/mul; word flag steers
  // the MDU to operate on 32-bit operands and sign-extend the 32-bit result.
  always_comb mdu_word = is_op32;

  // ==========================================================================
  // Inline 64-bit multiply/divide unit
  // ==========================================================================
  garuda64_muldiv #(.XLEN(XLEN)) u_mdu (
    .clk(clk), .rst(rst),
    .start(mdu_start), .op(mdu_op), .word(mdu_word),
    .a(rs1_val), .b(rs2_val),
    .busy(mdu_busy), .done(mdu_done), .result(mdu_result)
  );

  // ---- branch compare ------------------------------------------------------
  logic branch_taken;
  always_comb begin
    branch_taken = 1'b0;
    if (is_branch) begin
      unique case (funct3)
        3'b000: branch_taken = (rs1_val == rs2_val);
        3'b001: branch_taken = (rs1_val != rs2_val);
        3'b100: branch_taken = ($signed(rs1_val) <  $signed(rs2_val));
        3'b101: branch_taken = ($signed(rs1_val) >= $signed(rs2_val));
        3'b110: branch_taken = (rs1_val <  rs2_val);
        3'b111: branch_taken = (rs1_val >= rs2_val);
        default: branch_taken = 1'b0;
      endcase
    end
  end

  // ==========================================================================
  // Memory address / access sizing (64-bit bus, 8-byte aligned base)
  //   funct3[1:0]: 00=byte 01=half 10=word 11=double
  // ==========================================================================
  wire [XLEN-1:0] mem_addr = alu_y;            // rs1 + imm
  wire [2:0]      mem_off  = mem_addr[2:0];     // byte offset within 8-byte word
  wire [1:0]      sz       = funct3[1:0];       // access size code

  wire is_mem = is_load | is_store;
  // straddles an 8-byte boundary when off + size > 8:
  //   half  (sz=01, 2 bytes)  crosses at off==7
  //   word  (sz=10, 4 bytes)  crosses at off>=5
  //   double(sz=11, 8 bytes)  crosses at off!=0
  wire mem_cross = ((sz == 2'b01) && (mem_off == 3'd7)) ||
                   ((sz == 2'b10) && (mem_off >  3'd4)) ||
                   ((sz == 2'b11) && (mem_off != 3'd0));

  // store data window (16 bytes) placed at the byte offset within the 8-byte word
  wire [63:0] st_raw = (sz==2'b00) ? {56'b0, rs2_val[7:0]}  :
                       (sz==2'b01) ? {48'b0, rs2_val[15:0]} :
                       (sz==2'b10) ? {32'b0, rs2_val[31:0]} :
                                     rs2_val;
  wire [127:0] st_win = {64'b0, st_raw} << {mem_off, 3'b000};
  wire [7:0]  be_bytes = (sz==2'b00) ? 8'h01 :
                         (sz==2'b01) ? 8'h03 :
                         (sz==2'b10) ? 8'h0F : 8'hFF;
  wire [15:0] be_win = {8'b0, be_bytes} << mem_off;

  wire [7:0]       be       = mem_beat2 ? be_win[15:8] : be_win[7:0];
  wire [XLEN-1:0]  st_wdata = mem_beat2 ? st_win[127:64] : st_win[63:0];

  wire drain_cycle = mdu_pend_valid;
  wire issue_fire  = ~rst & ~issue_stall & ~drain_cycle;

  logic            mem_beat2;
  logic [63:0]     ld_w0;
  wire mem_access_fire = issue_fire && is_mem;
  wire mem_beat_stall  = mem_access_fire && mem_cross && ~mem_beat2;

  assign mdu_start = issue_fire && is_muldiv && ~mdu_busy && ~mdu_defer;

  // aligned 8-byte base; beat2 targets base+8
  assign dmem_addr = mem_cross ? ({mem_addr[XLEN-1:3], 3'b000} + (mem_beat2 ? 64'd8 : 64'd0))
                               : mem_addr;
  assign dmem_re    = mem_access_fire && is_load;
  assign dmem_we    = mem_access_fire && is_store;
  assign dmem_be    = (mem_access_fire && is_store) ? be : 8'b0;
  assign dmem_wdata = st_wdata;

  // ---- load result extraction (16-byte window, shift by off*8) -------------
  wire [127:0] ld_comb = mem_beat2 ? {dmem_rdata, ld_w0} : {64'b0, dmem_rdata};
  wire [127:0] ld_sh   = ld_comb >> {mem_off, 3'b000};
  wire [7:0]   lb_byte = ld_sh[7:0];
  wire [15:0]  lh_half = ld_sh[15:0];
  wire [31:0]  lw_word = ld_sh[31:0];
  logic [XLEN-1:0] load_val;
  always_comb begin
    unique case (funct3)
      3'b000: load_val = {{(XLEN-8){lb_byte[7]}},   lb_byte};   // LB
      3'b001: load_val = {{(XLEN-16){lh_half[15]}}, lh_half};   // LH
      3'b010: load_val = {{(XLEN-32){lw_word[31]}}, lw_word};   // LW (sext 32->64)
      3'b011: load_val = ld_sh[63:0];                           // LD
      3'b100: load_val = {{(XLEN-8){1'b0}},  lb_byte};          // LBU
      3'b101: load_val = {{(XLEN-16){1'b0}}, lh_half};          // LHU
      3'b110: load_val = {{(XLEN-32){1'b0}}, lw_word};          // LWU
      default:load_val = ld_sh[63:0];
    endcase
  end

  // ---- custom-0 specialty results ------------------------------------------
  logic [XLEN-1:0] custom_val;
  always_comb begin
    unique case (funct3)
      3'b000:  custom_val = {{(XLEN-32){1'b0}}, busy};
      3'b001:  custom_val = {{(XLEN-32){1'b0}}, sb_ooo_count};
      3'b010:  custom_val = {{(XLEN-1){1'b0}}, busy[rs1_val[4:0]]};
      3'b011:  custom_val = (mdu_busy | mdu_pend_valid)
                            ? {{(XLEN-32){1'b0}}, mdu_inflight_retires} : '0;
      default: custom_val = '0;
    endcase
  end

  // ==========================================================================
  // FAST-path writeback value select
  // ==========================================================================
  logic [XLEN-1:0] fast_wd;
  always_comb begin
    if      (is_load)           fast_wd = load_val;
    else if (is_jal || is_jalr) fast_wd = pc + 64'd4;
    else if (is_custom)         fast_wd = custom_val;
    else                        fast_wd = alu_y;
  end

  wire fast_commit = issue_fire && writes_rd && ~is_muldiv && ~mem_beat_stall;

  // ==========================================================================
  // MDU completion buffer
  // ==========================================================================
  logic            mdu_pend_valid;
  logic [4:0]      mdu_pend_rd;
  logic [XLEN-1:0] mdu_pend_val;
  logic [XLEN-1:0] mdu_pend_pc;
  logic [31:0]     mdu_pend_instr;

  wire mdu_fresh_done = mdu_done && (mdu_rd != 5'd0);

  wire mdu_commit_pend  = mdu_pend_valid;
  wire fast_wants_wb    = fast_commit;
  wire mdu_commit_fresh = mdu_fresh_done && ~mdu_pend_valid && ~fast_wants_wb;
  wire mdu_commit       = mdu_commit_pend | mdu_commit_fresh;

  wire [4:0]      mdu_c_rd  = mdu_pend_valid ? mdu_pend_rd  : mdu_rd;
  wire [XLEN-1:0] mdu_c_val = mdu_pend_valid ? mdu_pend_val : mdu_result;
  wire [XLEN-1:0] mdu_c_pc  = mdu_pend_valid ? mdu_pend_pc  : mdu_pc;
  wire [31:0]     mdu_c_ins = mdu_pend_valid ? mdu_pend_instr : mdu_instr;

  always_comb begin
    if (mdu_commit) begin
      rf_we = 1'b1; rf_wa = mdu_c_rd; rf_wd = mdu_c_val;
    end else if (fast_commit) begin
      rf_we = 1'b1; rf_wa = rd;       rf_wd = fast_wd;
    end else begin
      rf_we = 1'b0; rf_wa = 5'd0;     rf_wd = '0;
    end
  end

  wire mdu_defer = mdu_fresh_done && ~mdu_pend_valid && fast_wants_wb;

  // ==========================================================================
  // Next-PC / control transfer
  // ==========================================================================
  wire hold_front = issue_stall | drain_cycle | mem_beat_stall;

  wire [XLEN-1:0] pc_plus4    = pc + 64'd4;
  wire [XLEN-1:0] br_target   = pc + imm_b;
  wire [XLEN-1:0] jal_target  = pc + imm_j;
  wire [XLEN-1:0] jalr_target = (rs1_val + imm_i) & ~64'd1;

  always_comb begin
    pc_next = pc_plus4;
    if (hold_front)                     pc_next = pc;
    else if (is_branch && branch_taken) pc_next = br_target;
    else if (is_jal)                    pc_next = jal_target;
    else if (is_jalr)                   pc_next = jalr_target;
  end

  // ==========================================================================
  // Sequential state
  // ==========================================================================
  logic [31:0] ooo_count_r;
  assign sb_ooo_count = ooo_count_r;

  logic [31:0] mdu_inflight_retires;
  logic        mdu_overtaken;
  logic        mdu_pend_overtaken;

  always_ff @(posedge clk) begin
    if (rst) begin
      pc                   <= RESET_PC;
      busy                 <= 32'd0;
      mdu_rd               <= 5'd0;
      mdu_pc               <= '0;
      mdu_instr            <= 32'd0;
      ooo_count_r          <= 32'd0;
      mdu_inflight_retires <= 32'd0;
      mdu_overtaken        <= 1'b0;
      mdu_pend_valid       <= 1'b0;
      mdu_pend_rd          <= 5'd0;
      mdu_pend_val         <= '0;
      mdu_pend_pc          <= '0;
      mdu_pend_instr       <= 32'd0;
      mdu_pend_overtaken   <= 1'b0;
      mem_beat2            <= 1'b0;
      ld_w0                <= 64'd0;
    end else begin
      pc <= pc_next;

      if (mem_beat_stall) ld_w0 <= dmem_rdata;
      mem_beat2 <= mem_beat_stall;

      if (mdu_start) begin
        mdu_rd        <= rd;
        mdu_pc        <= pc;
        mdu_instr     <= instr;
        mdu_overtaken <= 1'b0;
        mdu_inflight_retires <= 32'd0;
        if (rd != 5'd0) busy[rd] <= 1'b1;
      end

      if (fast_commit && mdu_busy) begin
        mdu_overtaken        <= 1'b1;
        mdu_inflight_retires <= mdu_inflight_retires + 32'd1;
      end

      if (mdu_defer) begin
        mdu_pend_valid     <= 1'b1;
        mdu_pend_rd        <= mdu_rd;
        mdu_pend_val       <= mdu_result;
        mdu_pend_pc        <= mdu_pc;
        mdu_pend_instr     <= mdu_instr;
        mdu_pend_overtaken <= mdu_overtaken;
      end

      if (mdu_commit) begin
        busy[mdu_c_rd] <= 1'b0;
        if (mdu_commit_pend ? mdu_pend_overtaken : mdu_overtaken)
          ooo_count_r <= ooo_count_r + 32'd1;
        if (mdu_commit_pend) mdu_pend_valid <= 1'b0;
      end
    end

    // architectural register write (single port)
    if (!rst && rf_we && (rf_wa != 5'd0))
      regs[rf_wa] <= rf_wd;
  end

  // ==========================================================================
  // Retire trace
  // ==========================================================================
  assign retire_valid   = mdu_commit | fast_commit |
                          (issue_fire & ~writes_rd & ~is_muldiv & ~mem_beat_stall);
  assign retire_rd_we   = rf_we;
  assign retire_rd      = rf_wa;
  assign retire_rd_val  = rf_wd;
  assign retire_pc      = mdu_commit ? mdu_c_pc  : pc;
  assign retire_instr   = mdu_commit ? mdu_c_ins : instr;

endmodule

// ============================================================================
// garuda64_muldiv — parameterized (XLEN) multi-cycle multiply/divide unit with
// RV64 word (*W) support. MUL family latches a full 2*XLEN product in one cycle;
// DIV family uses iterative shift-subtract over magnitudes.
//
//   word=1 selects the 32-bit variants (MULW/DIVW/DIVUW/REMW/REMUW): operands
//   are taken from the low 32 bits (sign- or zero-extended per op), the result
//   is computed in 32 bits, then sign-extended to XLEN.
// ============================================================================
module garuda64_muldiv #(
  parameter int unsigned XLEN = 64
)(
  input  logic              clk,
  input  logic              rst,
  input  logic              start,
  input  logic [2:0]        op,     // mop_e encoding
  input  logic              word,
  input  logic [XLEN-1:0]   a,
  input  logic [XLEN-1:0]   b,
  output logic              busy,
  output logic              done,
  output logic [XLEN-1:0]   result
);
  // op encodings (must match garuda64_core::mop_e)
  localparam logic [2:0] M_MUL=3'd0, M_MULH=3'd1, M_MULHSU=3'd2, M_MULHU=3'd3,
                         M_DIV=3'd4, M_DIVU=3'd5, M_REM=3'd6, M_REMU=3'd7;

  typedef enum logic [1:0] { S_IDLE, S_MUL, S_DIV, S_FIN } state_e;
  state_e state;

  logic [2:0]       op_q;
  logic             word_q;
  logic [XLEN-1:0]  a_q, b_q;

  // Effective operand width for division / magnitudes.
  localparam int unsigned W = XLEN;      // full width
  localparam int unsigned WW = 32;       // word width

  // ---- multiply ------------------------------------------------------------
  // Correct hi/lo for all signedness combos: extend EACH operand to the full
  // 2*XLEN product width with the right extension (sign for a signed operand,
  // zero for an unsigned one), then do a single UNSIGNED multiply. The low
  // 2*XLEN bits are the true two's-complement product; hi = bits [2*XLEN-1:XLEN].
  // (Extending to full width before the multiply is required so the tool
  //  computes at product width rather than truncating at operand width.)
  wire a_signed = (op_q == M_MUL) || (op_q == M_MULH) || (op_q == M_MULHSU);
  wire b_signed = (op_q == M_MUL) || (op_q == M_MULH);   // MULHSU: b unsigned
  wire [2*XLEN-1:0] ext_a = {{XLEN{a_signed & a_q[XLEN-1]}}, a_q};
  wire [2*XLEN-1:0] ext_b = {{XLEN{b_signed & b_q[XLEN-1]}}, b_q};
  wire [2*XLEN-1:0] prod_full = ext_a * ext_b;
  wire [XLEN-1:0] prod_lo = prod_full[XLEN-1:0];
  wire [XLEN-1:0] prod_hi = prod_full[2*XLEN-1:XLEN];

  // 32-bit word multiply (MULW): low 32b x low 32b, take low 32, sext to XLEN.
  // MULW's low 32 bits are identical for signed/unsigned, so a plain 64-bit
  // product of the low words suffices; we only keep bits [31:0].
  wire [63:0] wa64 = {32'b0, a_q[31:0]};
  wire [63:0] wb64 = {32'b0, b_q[31:0]};
  wire [63:0] wprod = wa64 * wb64;
  wire [XLEN-1:0] wmul_sext = {{(XLEN-32){wprod[31]}}, wprod[31:0]};

  // ---- division working state ----------------------------------------------
  logic [6:0]       bit_idx;     // up to 63
  logic [XLEN-1:0]  dividend_mag;
  logic [XLEN-1:0]  divisor_mag;
  logic [XLEN-1:0]  quotient_q;
  logic [XLEN:0]    rem_q;
  logic             neg_quot, neg_rem;
  logic             div_by_zero, div_overflow;
  logic [XLEN-1:0]  dividend_raw;
  logic [6:0]       start_bit;

  // sign bit / min-value / all-ones depend on word vs full
  wire dsign_a = word ? a[31] : a[XLEN-1];
  wire dsign_b = word ? b[31] : b[XLEN-1];
  wire b_is_zero = word ? (b[31:0] == 32'd0) : (b == '0);

  // magnitudes: for signed div/rem negate if sign set; word ops use only low 32b
  wire signed_dr = (op == M_DIV) || (op == M_REM);
  wire [XLEN-1:0] a_eff = word ? {{(XLEN-32){1'b0}}, a[31:0]} : a;
  wire [XLEN-1:0] b_eff = word ? {{(XLEN-32){1'b0}}, b[31:0]} : b;
  wire [XLEN-1:0] a_mag = (signed_dr && dsign_a)
                        ? (word ? {{(XLEN-32){1'b0}}, (~a[31:0] + 1'b1)} : (~a + 1'b1))
                        : a_eff;
  wire [XLEN-1:0] b_mag = (signed_dr && dsign_b)
                        ? (word ? {{(XLEN-32){1'b0}}, (~b[31:0] + 1'b1)} : (~b + 1'b1))
                        : b_eff;
  // overflow: most-negative / -1
  wire ovf_full = signed_dr && (a == {1'b1,{(XLEN-1){1'b0}}}) && (b == {XLEN{1'b1}});
  wire ovf_word = signed_dr && (a[31:0] == 32'h8000_0000) && (b[31:0] == 32'hFFFF_FFFF);
  wire div_ovf  = word ? ovf_word : ovf_full;

  wire [XLEN-1:0] rem_lo = rem_q[XLEN-1:0];
  wire [XLEN:0]   rem_shifted = {rem_lo, dividend_mag[bit_idx]};

  assign busy = (state != S_IDLE);

  // sign-extend a 32-bit word result to XLEN
  function automatic [XLEN-1:0] sext32(input [31:0] v);
    sext32 = {{(XLEN-32){v[31]}}, v};
  endfunction

  always_ff @(posedge clk) begin
    if (rst) begin
      state  <= S_IDLE;
      done   <= 1'b0;
      result <= '0;
    end else begin
      done <= 1'b0;
      case (state)
        S_IDLE: if (start) begin
          op_q   <= op;
          word_q <= word;
          a_q    <= a;
          b_q    <= b;
          if (op == M_MUL || op == M_MULH || op == M_MULHSU || op == M_MULHU) begin
            state <= S_MUL;
          end else begin
            div_by_zero  <= b_is_zero;
            div_overflow <= div_ovf;
            dividend_raw <= word ? {{(XLEN-32){1'b0}}, a[31:0]} : a;
            dividend_mag <= a_mag;
            divisor_mag  <= b_mag;
            quotient_q   <= '0;
            rem_q        <= '0;
            neg_quot     <= (op == M_DIV) && (dsign_a ^ dsign_b);
            neg_rem      <= (op == M_REM) && dsign_a;
            bit_idx      <= word ? 7'd31 : 7'(XLEN-1);
            start_bit    <= word ? 7'd31 : 7'(XLEN-1);
            state        <= S_DIV;
          end
        end

        S_MUL: begin
          if (word_q) begin
            result <= wmul_sext;          // MULW
          end else begin
            result <= (op_q == M_MUL) ? prod_lo : prod_hi;
          end
          done  <= 1'b1;
          state <= S_IDLE;
        end

        S_DIV: begin
          if (div_by_zero) begin
            // div-by-zero: DIV/DIVU -> all ones; REM/REMU -> dividend
            if (op_q == M_DIV || op_q == M_DIVU)
              result <= word_q ? sext32(32'hFFFF_FFFF) : {XLEN{1'b1}};
            else
              result <= word_q ? sext32(dividend_raw[31:0]) : dividend_raw;
            done  <= 1'b1;
            state <= S_IDLE;
          end else if (div_overflow) begin
            if (op_q == M_DIV)
              result <= word_q ? sext32(32'h8000_0000) : {1'b1,{(XLEN-1){1'b0}}};
            else
              result <= '0;
            done  <= 1'b1;
            state <= S_IDLE;
          end else begin
            if (rem_shifted >= {1'b0, divisor_mag}) begin
              rem_q      <= rem_shifted - {1'b0, divisor_mag};
              quotient_q <= (quotient_q << 1) | {{(XLEN-1){1'b0}},1'b1};
            end else begin
              rem_q      <= rem_shifted;
              quotient_q <= (quotient_q << 1);
            end
            if (bit_idx == 7'd0) state   <= S_FIN;
            else                 bit_idx <= bit_idx - 1'b1;
          end
        end

        S_FIN: begin
          logic [XLEN-1:0] q_signed, r_signed;
          q_signed = neg_quot ? (~quotient_q + 1'b1) : quotient_q;
          r_signed = neg_rem  ? (~rem_lo    + 1'b1) : rem_lo;
          unique case (op_q)
            M_DIV  : result <= word_q ? sext32(q_signed[31:0]) : q_signed;
            M_DIVU : result <= word_q ? sext32(quotient_q[31:0]) : quotient_q;
            M_REM  : result <= word_q ? sext32(r_signed[31:0]) : r_signed;
            default: result <= word_q ? sext32(rem_lo[31:0]) : rem_lo;  // REMU
          endcase
          done  <= 1'b1;
          state <= S_IDLE;
        end
        default: state <= S_IDLE;
      endcase
    end
  end
endmodule
