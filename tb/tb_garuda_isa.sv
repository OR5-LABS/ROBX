// tb_garuda_isa.sv -- runs one official riscv-tests program on garuda_soc.
//   vvp sim/tb_garuda_isa +IMEM=<code.hex> +DRAM=<data.hex>
// The program (built with tests/isa/env) writes 1 to tohost on PASS and
// (TESTNUM<<1)|1 on FAIL. Any ecall/ebreak trap is unexpected in these tests
// (the environment reports through tohost, not ecall) and is a FAIL.
`timescale 1ns/1ps
module tb_garuda_isa;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  garuda_soc dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file, dram_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file) || !$value$plusargs("DRAM=%s", dram_file)) begin
      $display("ISA: FAIL (missing +IMEM or +DRAM)"); $finish;
    end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $readmemh(imem_file, dut.imem);
    $readmemh(dram_file, dut.dram);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0, retired = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (!rst && rv) retired <= retired + 1;
    if (!rst && dut.u_core.flush) begin
      $display("ISA: FAIL (unexpected trap at pc=0x%08x instr=0x%08x, cycle %0d)",
               dut.u_core.head_pc, dut.u_core.head_instr, cycle);
      $finish;
    end
    if (tohost_we) begin
      if (tohost == 32'd1)
        $display("ISA: PASS (cycles=%0d retired=%0d)", cycle, retired);
      else
        $display("ISA: FAIL (tohost=0x%08x test=%0d, cycles=%0d)", tohost, tohost >> 1, cycle);
      $finish;
    end
    if (cycle > 200000) begin $display("ISA: FAIL (timeout, retired=%0d)", retired); $finish; end
  end
endmodule
