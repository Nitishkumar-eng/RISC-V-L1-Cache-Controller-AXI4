`timescale 1ns/1ps
module test #(parameter integer KB=1, WAYS=2, WB=1);
    reg clk=0,reset=1,req=0,wr,fail_read=0,fail_write=0;
    reg [31:0] addr,wdata;
    reg [3:0] mask;
    wire [31:0] rdata;
    wire ready,error,hit,miss,eviction,refill;
    `include "bus.svh"
    l1_cache #(.KB(KB),.WAYS(WAYS),.WB(WB)) dut(.*);
    ram mem(.*);
    always #5 clk=~clk;
    integer n=0,h=0,e=0,ticks=0,fd,rc,j,delay;
    reg [31:0] finalmem[0:16383];
    reg [31:0] expected, dest;
    reg expect_hit,expect_evict;
    reg saw_hit,saw_miss,saw_evict,saw_fill;
    integer rd,wd;
    task access(input bit expect_err);
        begin
            req=1; wr=|mask; saw_hit=0; saw_miss=0; saw_evict=0; saw_fill=0;
            rd=mem.reads; wd=mem.writes; delay=0;
            do begin
                @(negedge clk); delay=delay+1;
                saw_hit|=hit; saw_miss|=miss; saw_evict|=eviction; saw_fill|=refill;
                if(delay>250) $fatal(1,"timeout");
            end while(!ready);
            if(error!==expect_err) $fatal(1,"response");
            if(!expect_err) begin
                if(!wr && rdata!==expected) $fatal(1,"data %h got %h wanted %h",addr,rdata,expected);
                if(saw_hit!==expect_hit || saw_miss!==!expect_hit || saw_fill!==!expect_hit ||
                   saw_evict!==expect_evict || mem.reads-rd!=!expect_hit ||
                   mem.writes-wd!=(dest!=0) || (dest!=0 && mem.wa!==dest))
                    $fatal(1,"traffic mismatch n=%d addr=%h",n,addr);
            end
            @(negedge clk); req=0;
        end
    endtask
    initial begin
        repeat(3) @(negedge clk); reset=0;
        fd=$fopen("build/cache/trace.txt","r");
        if(!fd) $fatal(1,"trace");
        while(!$feof(fd)) begin
            rc=$fscanf(fd,"%h %h %h %h %h %h %h\n",addr,mask,wdata,expected,expect_hit,expect_evict,dest);
            if(rc!=7) $fatal(1,"malformed trace");
            access(0); n=n+1; h=h+saw_hit; e=e+saw_evict; ticks=ticks+delay+1;
        end
        $readmemh("build/cache/final.hex",finalmem);
        for(j=0;j<16384;j=j+1) if(mem.mem[j]!==finalmem[j]) $fatal(1,"RAM %d",j);
        if(n<1200 || !h || (WB && !e) || !mem.before_aw || !mem.aw_first || !mem.stalls)
            $fatal(1,"coverage");
        $display("PASS %0d %0d %0d %0d %0d %0d %0d %0d %0d",KB,WAYS,WB,n,h,e,mem.reads,mem.writes,ticks);
        reset=1; @(negedge clk); reset=0;
        addr=32'h80000000; mask=0; fail_read=1; access(1);
        fail_read=0; expected=finalmem[0]; expect_hit=0; expect_evict=0; dest=0; access(0);
        mask=15; wdata=32'hcafebabe; expect_hit=1;
        if(WB) begin
            access(0);
            for(j=1;j<WAYS;j=j+1) begin
                addr=32'h80000000+j*(KB*1024/WAYS); expect_hit=0; access(0);
            end
            addr=32'h80000000+KB*1024; mask=0; expected=32'hcafebabe;
        end
        fail_write=1; access(1); fail_write=0;
        addr=32'h80000000; mask=0; expect_hit=1; access(0);
        $display("ERROR_PATHS_OK");
        $finish;
    end
endmodule
