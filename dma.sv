module dma #(
    parameter  int ADDR_WIDTH      = 32,
    parameter  int DATA_WIDTH      = 32,
    parameter  int ID_WIDTH        = 3,
    parameter  int MAX_OUTSTANDING = 5,
    parameter  int FIFO_DEPTH      = 16,
    localparam int WSTRB_WIDTH     = DATA_WIDTH / 8
)(
    // Clock and reset
    input  logic                   clock,
    input  logic                   reset_n,

    // CPU command
    input  logic                   cpu_cmd_valid,
    output logic                   cpu_cmd_ready,
    input  logic [ADDR_WIDTH-1:0]  cpu_cmd_src_addr,
    input  logic [ADDR_WIDTH-1:0]  cpu_cmd_dst_addr,
    input  logic [9:0]             cpu_cmd_beat_count, // Up to 1023 beats per command

    // AXI write address (AW)
    output logic                   m_axi_awvalid,
    input  logic                   m_axi_awready,
    output logic [ADDR_WIDTH-1:0]  m_axi_awaddr,
    output logic [7:0]             m_axi_awlen,        // Beats in this burst minus 1
    output logic [2:0]             m_axi_awsize,       // log2(bytes per beat)
    output logic [1:0]             m_axi_awburst,      // FIXED, INCR, or WRAP
    output logic [ID_WIDTH-1:0]    m_axi_awid,
    output logic [2:0]             m_axi_awprot,

    // AXI read address (AR)
    output logic                   m_axi_arvalid,
    input  logic                   m_axi_arready,
    output logic [ADDR_WIDTH-1:0]  m_axi_araddr,
    output logic [7:0]             m_axi_arlen,        // Beats in this burst minus 1
    output logic [2:0]             m_axi_arsize,       // log2(bytes per beat)
    output logic [1:0]             m_axi_arburst,      // FIXED, INCR, or WRAP
    output logic [ID_WIDTH-1:0]    m_axi_arid,
    output logic [2:0]             m_axi_arprot,

    // AXI write data (W)
    output logic                   m_axi_wvalid,
    input  logic                   m_axi_wready,
    output logic [DATA_WIDTH-1:0]  m_axi_wdata,
    output logic [WSTRB_WIDTH-1:0] m_axi_wstrb,        // One enable bit per byte lane
    output logic                   m_axi_wlast,

    // AXI write response (B)
    input  logic                   m_axi_bvalid,
    output logic                   m_axi_bready,
    input  logic [1:0]             m_axi_bresp,
    input  logic [ID_WIDTH-1:0]    m_axi_bid,

    // AXI read data (R)
    input  logic                   m_axi_rvalid,
    output logic                   m_axi_rready,
    input  logic [DATA_WIDTH-1:0]  m_axi_rdata,
    input  logic [1:0]             m_axi_rresp,
    input  logic                   m_axi_rlast,
    input  logic [ID_WIDTH-1:0]    m_axi_rid
);

generate
	if(FIFO_DEPTH > 0) begin: gen_fifo
		logic[DATA_WIDTH-1:0] fifo_mem [0:FIFO_DEPTH-1];
	

	end

endgenerate

initial begin : check_parameters
        bit invalid_param;
        invalid_param = 1'b0;

        if (!(DATA_WIDTH inside {8, 16, 32, 64, 128, 256, 512, 1024})) begin
            $error("Invalid DATA_WIDTH: %0d", DATA_WIDTH);
            invalid_param = 1'b1;
        end

        if (ADDR_WIDTH <= 0 || ADDR_WIDTH > 64) begin
            $error("Invalid ADDR_WIDTH: %0d", ADDR_WIDTH);
            invalid_param = 1'b1;
        end

        if (ADDR_WIDTH < $clog2(DATA_WIDTH / 8)) begin
            $error("ADDR_WIDTH (%0d) too small for DATA_WIDTH (%0d)",
                   ADDR_WIDTH, DATA_WIDTH);
            invalid_param = 1'b1;
        end

        if (ID_WIDTH <= 0) begin
            $error("Invalid ID_WIDTH: %0d", ID_WIDTH);
            invalid_param = 1'b1;
        end

        if (MAX_OUTSTANDING < 0) begin
            $error("Invalid MAX_OUTSTANDING: %0d", MAX_OUTSTANDING);
            invalid_param = 1'b1;
        end

        if (FIFO_DEPTH < 0) begin
            $error("Invalid FIFO_DEPTH: %0d", FIFO_DEPTH);
            invalid_param = 1'b1;
        end

        if (invalid_param)
            $fatal(1, "Invalid DMA parameters");
end

	 
	 
	 
	 
	 
	 
	 
endmodule