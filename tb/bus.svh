    wire [31:0] awaddr,araddr,m_wdata,m_rdata;
    wire [7:0] awlen,arlen;
    wire [2:0] awsize,arsize;
    wire [1:0] awburst,arburst,bresp,rresp;
    wire [3:0] wstrb;
    wire awvalid,awready,arvalid,arready,wvalid,wready,wlast,bvalid,bready,rvalid,rready,rlast;
