// tb_garuda64_isa.sv -- runs one official riscv-tests program on garuda64_soc.
//   vvp sim/tb_garuda64_isa +IMEM=<code.hex, 32-bit words> +DRAM=<data.hex, 64-bit words>
// DRAM_BASE is set to 0x4000_0000 here (see tests/isa/env/link64.ld for why).
// The program writes 1 to tohost on PASS and (TESTNUM<<1)|1 on FAIL.
`timescale 1ns/1ps
module tb_garuda64_isa;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [63:0] tohost; logic tohost_we;
  logic rv; logic [63:0] rpc, rval; logic [31:0] rins; logic rwe; logic [4:0] rrd;

  garuda64_soc #(.XLEN(64), .DRAM_BASE(64'h4000_0000)) dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file, dram_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file) || !$value$plusargs("DRAM=%s", dram_file)) begin
      $display("ISA: FAIL (missing +IMEM or +DRAM)"); $finish;
    end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 64'h0; end
    $readmemh(imem_file, dut.imem);
    $readmemh(dram_file, dut.dram);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0, retired = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (!rst && rv) retired <= retired + 1;
    if (tohost_we) begin
      if (tohost[31:0] == 32'd1)
        $display("ISA: PASS (cycles=%0d retired=%0d)", cycle, retired);
      else
        $display("ISA: FAIL (tohost=0x%016x test=%0d, cycles=%0d)", tohost, tohost[31:0] >> 1, cycle);
      $finish;
    end
    if (cycle > 200000) begin $display("ISA: FAIL (timeout, retired=%0d)", retired); $finish; end
  end
endmodule
