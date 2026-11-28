module dma #(
    parameter  int ADDR_WIDTH      = 32,
    parameter  int DATA_WIDTH      = 32,
    parameter  int ID_WIDTH        = 3,
    parameter  int MAX_OUTSTANDING_PER_LANE = 1,
    parameter  int FIFO_DEPTH      = 16,
	
	 localparam int MAX_SIZE = $log2(DATA_WIDTH/8),
    localparam int OUTSTANDING_WIDTH = $clog2(MAX_OUTSTANDING_PER_LANE+1),
    localparam int WSTRB_WIDTH     = DATA_WIDTH / 8,
    localparam int FIFO_RRDATA_EXIST 	   = FIFO_DEPTH > 0,
    localparam int REQUEST_FIFO_WIDTH   = $bits(request_t),
	 
	 localparam logic [1:0] BURST_FIXED = 2'b00,
	 localparam logic [1:0] BURST_INCR  = 2'b01,
	 localparam logic [1:0] BURST_WRAP  = 2'b10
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

typedef Enum logic [2:0]{
	IDLE,

} dma_state_t

dma_state_t dma_state;	 
logic [(OUTSTANDING_WIDTH-1):0] write_outs_counter, read_outs_counter;
wire write_lane_full = (write_outs_counter == MAX_OUTSTANDING_PER_LANE);
wire read_lane_full  = (read_outs_counter == MAX_OUTSTANDING_PER_LANE);

assign cpu_cmd_ready = !read_lane_full;

logic fifo_write_rrdata_enable, fifo_read_rrdata_enable;
logic [DATA_WIDTH-1:0] fifo_rrdata_in, fifo_rrdata_out;
logic fifo_rrdata_full,fifo_rrdata_empty;
generate
	if(FIFO_EXIST) begin: gen_fifo
fifo #(
		.FIFO_DEPTH(FIFO_DEPTH),
		.FIFO_DATA_SIZE(DATA_WIDTH)
) fifo_rrdata_unit(
            	.clock(clock),
            	.reset_n(reset_n),
            	.write_enable(fifo_write_rrdata_enable),
            	.read_enable(fifo_read_rrdata_enable),
            	.write_data(fifo_rrdata_in),
            	.read_data(fifo_rrdata_out),
            	.fifo_full(fifo_rrdata_full),
            	.fifo_empty(fifo_rrdata_empty)
);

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

        if (MAX_OUTSTANDING_PER_LANE <= 0) begin
            $error("Invalid MAX_OUTSTANDING: %0d", MAX_OUTSTANDING_PER_LANE);
            invalid_param = 1'b1;
        end

        if (FIFO_DEPTH < 0) begin
            $error("Invalid FIFO_DEPTH: %0d", FIFO_DEPTH);
            invalid_param = 1'b1;
        end

        if (invalid_param)
            $fatal(1, "Invalid DMA parameters");
end

typedef struct packed {
     logic [ADDR_WIDTH-1:0]  addr,
     logic [7:0]             len,        
     logic [2:0]             size,       
     logic [1:0]             burst,     
     logic [ID_WIDTH-1:0]    id,
     logic [2:0]             prot,
} request_t

wire fifo_write_arrequest_enable = cpu_cmd_valid && cpu_cmd_ready;
wire fifo_read_arrequest_enable;
logic fifo_arrequest_full, fifo_arrequest_empty;
request_t fifo_arrequest_out;
wire request_t fifo_arrequest_in = '{ 
	addr: , len: , size: , burst: , id: , prot: 
};
fifo #(
	.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE),
	.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
)fifo_arrequest_unit(
				.clock(clock),
				.reset_n(reset_n),
				.write_enable(fifo_write_arrequest_enable),
				.read_enable(fifo_read_arrequest_enable),
				.write_data(fifo_arrequest_in),
				.read_data(fifo_arrequest_out),
				.fifo_full(fifo_arrequest_full),
				.fifo_empty(fifo_arrequest_empty)
);

logic fifo_write_awrequest_enable,fifo_read_awrequest_enable;
logic fifo_awrequest_full, fifo_awrequest_empty;	
wire request_t fifo_awrequest_in= '{ 
	addr: , len: , size: , burst: , id: , prot: 
}; 
request_t fifo_awrequest_out;
fifo #(
	.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE),
	.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
)fifo_awrequest_unit(
				.clock(clock),
				.reset_n(reset_n),
				.write_enable(fifo_write_awrequest_enable),
				.read_enable(fifo_read_awrequest_enable),
				.write_data(fifo_awrequest_in),
				.read_data(fifo_awrequest_out),
				.fifo_full(fifo_awrequest_full),
				.fifo_empty(fifo_awrequest_empty)
);
 




always_ff @(posedge clock or negedge reset_n) begin
    if (!reset_n) begin

		// CPU command
		cpu_cmd_ready <= 1'b1;

		// AXI write address (AW)
		m_axi_awvalid <= '0;
		m_axi_awaddr  <= '0;
		m_axi_awlen   <= '0;
		m_axi_awsize  <= '0;
		m_axi_awburst <= '0;
		m_axi_awid    <= '0;
		m_axi_awprot  <= 3'b010;

		// AXI read address (AR)
		m_axi_arvalid <= '0;
		m_axi_araddr  <= '0;
		m_axi_arlen   <= '0;
		m_axi_arsize  <= '0;
		m_axi_arburst <= '0;
		m_axi_arid    <= '0;
		m_axi_arprot  <= 3'b010;

		// AXI write data (W)
		m_axi_wvalid  <= '0;
		m_axi_wdata   <= '0;
		m_axi_wstrb   <= '0;
		m_axi_wlast   <= '0;

		// AXI write response (B) and read data (R)
		m_axi_bready  <= 1'b1;
		m_axi_rready  <= 1'b1;

		dma_state<=IDLE;

    end

//only turn off cpu read when read lane is full
//when fifo data is full, 
	 else begin

		case(dma_state):

		IDLE: begin
			if(cpu_cmd_valid && cpu_cmd_ready) begin //when cpu request comes, request read and write at the same time, if it goes in this block it means read lane is still available
				m_axi_arvalid<=1'b1;
				m_axi_araddr <= cpu_cmd_src_addr;
				m_axi_arlen<= cpu_cmd_beat_count-1'b1; //assume cpu_cmd_beat_count >=1
				m_axi_arsize<=MAX_SIZE;
				
				


			end

		end
		
		REQUEST: begin
		
		
		
		
		
		end






	end




end	 
	 
	 
	 
endmodule. saved