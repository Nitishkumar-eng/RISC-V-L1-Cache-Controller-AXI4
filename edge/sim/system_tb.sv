`timescale 1ns/1ps
module system_tb;
    reg clk=0,reset=1;
    always #5 clk=~clk;
    wire [31:0] pc,gpio_out,gpio_oe;
    wire irq,halted,bus_error;
    wire score_strobe;
    reg [31:0] rom[0:1023], expected[0:15], model[0:35];
    wire [31:0] insn=pc<4096 ? rom[pc[11:2]] : 0;
    wire [31:0] gpio_in=0;
`ifdef EDGE_L1
    `include "bus.svh"
    wire fail_read=0,fail_write=0;
    ram mem(.*);
    integer hits=0,misses=0,evictions=0;
    always @(posedge clk) if(!reset) begin
        if(dut.l1.hit) hits<=hits+1;
        if(dut.l1.miss) misses<=misses+1;
        if(dut.l1.eviction) evictions<=evictions+1;
        if(dut.l1.req && (dut.req || dut.addr[31:16]!=16'h8000)) $fatal(1,"alias");
    end
`endif
    edge_soc dut(.*);
    integer words=0, outputs=0, bursts=0, results=0, ticks=0, waits=0, loads=0;
    reg saw_irq=0, complete=0;
    initial begin
`ifdef EDGE_L1
        $readmemh("build/cache/fw.hex",rom);
`else
        $readmemh("build/firmware.hex",rom);
`endif
        $readmemh("build/scores.hex",expected);
        $readmemh("build/model.hex",model);
        $dumpfile("build/edge.vcd");
        $dumpvars(0,dut);
        repeat(3) @(negedge clk);
        reset=0;
    end
    always @(posedge clk) if (!reset) begin
        ticks=ticks+1;
        if (ticks>5000 || bus_error || dut.error) $fatal(1,"system error pc=%h",pc);
        if (irq) saw_irq=1;
        if (dut.cpu_req && !dut.cpu_ready) begin
            waits=waits+1;
            if (dut.cpu.retire) $fatal(1,"premature retirement");
        end
        if (dut.cpu.fault) complete=(dut.cpu.ir===32'h00100073);
        if (dut.mover.awv && !dut.mover.writing && !dut.mover.response) begin
            if (dut.mover.awlen !== (bursts%2==0 ? 15 : 1)) $fatal(1,"burst length");
            bursts=bursts+1;
        end
        if (dut.cfg_valid && dut.cfg_ready) begin
            if (words>=36 || dut.cfg_data!==model[words]) $fatal(1,"model %d",words);
            words=words+1;
        end
        if (dut.done) loads=loads+1;
        if (dut.out_valid) begin
            if (results>=16 || dut.scores!==expected[results]) $fatal(1,"network %d",results);
            results=results+1;
        end
        if (dut.peripherals.gpio_sel && dut.peripherals.commit && dut.peripherals.offset==0) begin
            if (outputs>=16 || dut.peripherals.pwdata!==expected[outputs]) $fatal(1,"GPIO %d",outputs);
            $display("cycle %0d GPIO[%0d]=%08x",ticks,outputs,dut.peripherals.pwdata);
            outputs=outputs+1;
        end
        if (halted) begin
            if (!complete || !saw_irq || irq!==0 || gpio_oe!==32'hffffffff ||
                gpio_out!==expected[15] || loads!=2 || words!=36 || bursts!=4 ||
                results!=16 || outputs!=16 || waits==0) $fatal(1,"incomplete");
`ifdef EDGE_L1
            if(hits!=4 || misses!=4 || evictions!=1 || mem.reads!=4 || mem.writes!=1 ||
               mem.mem[0]!==32'h1234ab78 || mem.mem[1]!==32'h51ab0001) $fatal(1,"cache events");
            $display("PASS L1 hits=%0d misses=%0d writebacks=%0d",hits,misses,evictions);
`endif
            $display("PASS Edge SoC cycles=%0d stalls=%0d models=%0d bursts=%0d scores=%0d",ticks,waits,loads,bursts,outputs);
            $finish;
        end
    end
endmodule
