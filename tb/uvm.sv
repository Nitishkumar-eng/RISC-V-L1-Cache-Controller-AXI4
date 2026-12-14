`timescale 1ns/1ps
interface cpu_if(input bit clk);
    bit reset=1,req;
    logic [31:0] addr,wdata,rdata;
    logic [3:0] mask;
    logic ready,error,hit,eviction,miss,refill;
endinterface

package cache_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    class observation extends uvm_sequence_item;
        `uvm_object_utils(observation)
        bit [31:0] addr,data,expected,actual;
        bit [3:0] mask;
        bit expect_hit,expect_evict,hit,evict,miss,fill,failed;
        function new(string name="observation"); super.new(name); endfunction
    endclass

    class cache_scoreboard extends uvm_subscriber #(observation);
        `uvm_component_utils(cache_scoreboard)
        int total,hits,evictions;
        function new(string name,uvm_component parent); super.new(name,parent); endfunction
        function void write(observation t);
            total++;
            if(t.hit) hits++;
            if(t.evict) evictions++;
            if(t.failed || t.expect_hit!=t.hit || t.expect_evict!=t.evict ||
               t.miss==t.hit || t.fill!=t.miss || (t.mask==0 && t.expected!=t.actual))
                `uvm_error("CACHE_MISMATCH",$sformatf("access %0d addr=%h",total,t.addr))
        endfunction
    endclass

    class cache_test extends uvm_test;
        `uvm_component_utils(cache_test)
        virtual cpu_if vif;
        cache_scoreboard sb;
        uvm_analysis_port #(observation) responses;
        function new(string name,uvm_component parent); super.new(name,parent); endfunction
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db#(virtual cpu_if)::get(this,"","vif",vif))
                `uvm_fatal("CONFIG","CPU interface missing")
            sb=cache_scoreboard::type_id::create("sb",this);
            responses=new("responses",this);
        endfunction
        function void connect_phase(uvm_phase phase);
            responses.connect(sb.analysis_export);
        endfunction
        task run_phase(uvm_phase phase);
            int fd,n;
            bit [31:0] a,d,exp,dest;
            bit [3:0] lanes;
            bit eh,ee;
            observation tr;
            phase.raise_objection(this);
            fd=$fopen("build/cache/trace.txt","r");
            if(!fd) `uvm_fatal("TRACE","missing trace")
            repeat(4) @(negedge vif.clk);
            vif.reset=0;
            while(!$feof(fd)) begin
                n=$fscanf(fd,"%h %h %h %h %h %h %h\n",a,lanes,d,exp,eh,ee,dest);
                if(n!=7) `uvm_fatal("TRACE","malformed transaction")
                tr=new();
                tr.addr=a; tr.mask=lanes; tr.data=d; tr.expected=exp;
                tr.expect_hit=eh; tr.expect_evict=ee;
                vif.addr=a; vif.mask=lanes; vif.wdata=d; vif.req=1;
                do begin
                    @(negedge vif.clk);
                    tr.hit|=vif.hit; tr.miss|=vif.miss;
                    tr.evict|=vif.eviction; tr.fill|=vif.refill;
                end while(!vif.ready);
                tr.actual=vif.rdata; tr.failed=vif.error;
                if($test$plusargs("corrupt") && sb.total==2 && !tr.mask) tr.actual^=1;
                responses.write(tr);
                @(negedge vif.clk);
                vif.req=0;
            end
            if(sb.total!=1335 || sb.hits!=542 || sb.evictions!=423)
                `uvm_fatal("COVERAGE","incomplete regression")
            `uvm_info("TOTALS",$sformatf("requests=%0d hits=%0d evictions=%0d",sb.total,sb.hits,sb.evictions),UVM_LOW)
            phase.drop_objection(this);
        endtask
    endclass
endpackage

module top;
    import uvm_pkg::*;
    import cache_pkg::*;
    bit clk;
    always #5 clk=~clk;
    cpu_if cpu(clk);
    wire reset=cpu.reset,fail_read=0,fail_write=0;
    `include "bus.svh"
    l1_cache dut(.req(cpu.req),.wr(|cpu.mask),.mask(cpu.mask),.addr(cpu.addr),
        .wdata(cpu.wdata),.ready(cpu.ready),.rdata(cpu.rdata),.error(cpu.error),
        .hit(cpu.hit),.miss(cpu.miss),.eviction(cpu.eviction),.refill(cpu.refill),.*);
    ram mem(.*);
    initial begin
        uvm_config_db#(virtual cpu_if)::set(null,"uvm_test_top","vif",cpu);
        run_test("cache_test");
    end
    initial begin #2000000; $fatal(1,"timeout"); end
endmodule
