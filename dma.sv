module dma #(
    parameter  int ADDR_WIDTH      = 32,
    parameter  int DATA_WIDTH      = 32,
    parameter  int ID_WIDTH        = 3,
    parameter  int MAX_OUTSTANDING_PER_LANE = 1,
    parameter  int FIFO_DEPTH      = 16,
	 parameter  int BASE_ADDRESS    = 0,
	 parameter  int LAST_ADDRESS	  = 255,
	
	
	 localparam int MAX_SIZE = $clog2(DATA_WIDTH/8),
    localparam int OUTSTANDING_WIDTH = $clog2(MAX_OUTSTANDING_PER_LANE+1),
    localparam int WSTRB_WIDTH     = DATA_WIDTH / 8,
	 localparam int MAX_BEATS_PER_BURST = (DATA_WIDTH<=128) ? 256 : (4096/WSTRB_WIDTH),
	 localparam int MAX_BYTES_PER_BURST = MAX_BEATS_PER_BURST * WSTRB_WIDTH,
	 localparam int MAX_BURST_PER_4KB = 4, 
	 localparam int MAX_BURST_PER_4KB_WIDTH = $clog2(MAX_BURST_PER_4KB+1),
	 
	 localparam logic FIFO_REQUEST_EXIST = MAX_OUTSTANDING_PER_LANE>1,
	 localparam logic [1:0] BURST_FIXED = 2'b00,
	 localparam logic [1:0] BURST_INCR  = 2'b01,
	 localparam logic [1:0] BURST_WRAP  = 2'b10,
	 localparam int MAX_BURST_WIDTH = $clog2(LAST_ADDRESS/4096 - BASE_ADDRESS/4096 + 2)

)(
    // Clock and reset
    input  logic                   clock,
    input  logic                   reset_n,

    // CPU command
    input  logic                   cpu_cmd_valid,
    output logic                   cpu_cmd_ready,
    input  logic [ADDR_WIDTH-1:0]  cpu_cmd_src_addr,
    input  logic [ADDR_WIDTH-1:0]  cpu_cmd_dst_addr,
    input  logic [10:0]             cpu_cmd_byte_count, // Up to 1023 beats per command
	 output logic 						  cpu_cmd_result_valid,
	 output logic 						  cpu_cmd_result,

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
//Check user parameter--------------------------------------------------------------------------------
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

        if (MAX_OUTSTANDING_PER_LANE < 1) begin
            $error("Invalid MAX_OUTSTANDING: %0d", MAX_OUTSTANDING_PER_LANE);
            invalid_param = 1'b1;
        end

        if (FIFO_DEPTH < 1) begin
            $error("Invalid FIFO_DEPTH: %0d", FIFO_DEPTH);
            invalid_param = 1'b1;
        end

        if (invalid_param)
            $fatal(1, "Invalid DMA parameters");
end

//Define enum and packed varaiable----------------------------------------
typedef enum logic [2:0] {
    AR_IDLE,
    AR_RESERVE_REQUEST,
    AR_WAIT_FIFO_POP
} ar_state_t;
ar_state_t ar_state, ar_next_state;

typedef enum logic [2:0] {
    AW_IDLE,
    AW_RESERVE_REQUEST,
    AW_WAIT_FIFO_POP
} aw_state_t;
aw_state_t aw_state, aw_next_state;

typedef enum logic [1:0] {
    R_IDLE,
    R_WAIT_FIFO_POP_REQUEST
} r_state_t;
r_state_t r_state;

typedef enum logic [2:0] {
    W_IDLE,
    W_HOLD_W_DATA,
    W_WAIT_FIFO_POP_DATA,
	 W_WAIT_FIFO_POP_WREQUEST
} w_state_t;
w_state_t w_state;

typedef struct packed {
     logic [ADDR_WIDTH-1:0]  addr;
     logic [7:0]             len;        
     logic [2:0]             size;       
     logic [1:0]             burst;     
     logic [ID_WIDTH-1:0]    id;
     logic [2:0]             prot;
} request_t;
localparam int REQUEST_FIFO_WIDTH   = $bits(request_t);

//debug varaibles; 
logic read_len_not_match;

//calculate number of bursts in read and write lanes for each cpu request---------------------------
logic [(MAX_BURST_WIDTH-1):0] num_ar_burst;
logic [(MAX_BURST_WIDTH-1):0] num_aw_burst;
logic [ADDR_WIDTH:0] end_araddr;
logic [ADDR_WIDTH:0] end_araddr_temp;
logic [ADDR_WIDTH:0] end_awaddr;
logic request_out_of_range;
//logic exceed_max_burst;
logic [20:0] src_addr_block_position;//divide by 4096 = shift right 12 bits, while the total can be 33 bits
logic [20:0] end_araddr_block_position;
logic [20:0] src_addr_block_position_temp;//divide by 4096 = shift right 12 bits, while the total can be 33 bits
logic [20:0] end_araddr_block_position_temp;
logic [20:0] dst_addr_block_position;
logic [MAX_BURST_PER_4KB_WIDTH-1:0] num_ar_burst_first_block;
logic [MAX_BURST_PER_4KB_WIDTH-1:0] num_ar_burst_last_block;
logic [MAX_BURST_PER_4KB_WIDTH-1:0] num_ar_burst_first_block_temp;
logic [MAX_BURST_PER_4KB_WIDTH-1:0] num_ar_burst_last_block_temp;
logic [20:0] num_ar_span_over;
logic [20:0] num_ar_span_over_temp;
logic [(ADDR_WIDTH-1):0] cpu_cmd_src_addr_temp;
logic [(MAX_BURST_WIDTH-1):0] ar_bursts_per_cmd;

always_comb begin
	end_araddr = {1'b0,cpu_cmd_src_addr}+cpu_cmd_byte_count - 1'b1;
	end_awaddr = {1'b0,cpu_cmd_dst_addr}+cpu_cmd_byte_count - 1'b1;
	src_addr_block_position= cpu_cmd_src_addr/4096; //block 0 means from byte 0 to byte 4095.
	end_araddr_block_position= ({1'b0, cpu_cmd_src_addr}+cpu_cmd_byte_count-1)/4096; //block 0 means from byte 0 to byte 4095.
	
	num_ar_span_over = end_araddr_block_position - src_addr_block_position;
	num_ar_burst_first_block =(4096*(1+src_addr_block_position) - cpu_cmd_src_addr + MAX_BYTES_PER_BURST-1)/MAX_BYTES_PER_BURST;
	num_ar_burst_last_block=(end_araddr - 4096*end_araddr_block_position + MAX_BYTES_PER_BURST - 1 )/MAX_BYTES_PER_BURST;
	if(num_ar_span_over == 0)//same 4kb block  
		num_ar_burst = (cpu_cmd_byte_count+MAX_BYTES_PER_BURST-1)/MAX_BYTES_PER_BURST; //round up
	else if(num_ar_span_over > 0)	
		num_ar_burst = MAX_BURST_PER_4KB*(num_ar_span_over-1) + num_ar_burst_first_block + num_ar_burst_last_block;
	
	
	dst_addr_block_position = cpu_cmd_dst_addr/4096; //block 0 means from byte 0 to byte 4095.
	num_aw_burst = (cpu_cmd_dst_addr+cpu_cmd_byte_count)/4096 - (cpu_cmd_dst_addr/4096) + 1;
	
	request_out_of_range = cpu_cmd_src_addr<BASE_ADDRESS || cpu_cmd_src_addr>LAST_ADDRESS || cpu_cmd_dst_addr<BASE_ADDRESS || cpu_cmd_dst_addr>LAST_ADDRESS || end_araddr>LAST_ADDRESS || end_awaddr>LAST_ADDRESS;
	//exceed_max_burst = num_ar_burst>MAX_OUTSTANDING_PER_LANE || num_aw_burst>MAX_OUTSTANDING_PER_LANE;
	
end

//Read and write lane management--------------------------------------
logic [(OUTSTANDING_WIDTH-1):0] write_outs_counter, read_outs_counter; //indicate the current number of outstanding request in each lane	
assign cpu_cmd_ready = reset_n && (ar_state==AR_IDLE) && ((read_outs_counter + num_ar_burst) <= MAX_OUTSTANDING_PER_LANE) &&
((write_outs_counter + num_aw_burst) <= MAX_OUTSTANDING_PER_LANE);
assign m_axi_bready = 1'b1;


//FIFO: rrdata, arrequest, arrequest_reserved, awrequest, wrequest, awrequest_reserved
//arrequest FIFO:------------------------------------------------------------
logic [(OUTSTANDING_WIDTH-1):0] num_ar_accepted;
logic [(MAX_BURST_WIDTH-1):0] ar_burst_counter; //index of writing the read requests into fifo
request_t arrequest_current;
logic fifo_read_arrequest_enable, fifo_write_arrequest_enable;
logic fifo_arrequest_full, fifo_arrequest_empty;
request_t fifo_arrequest_in, fifo_arrequest_out;

always_comb begin
fifo_write_arrequest_enable=1'b0;
if((ar_state==AR_RESERVE_REQUEST) && !fifo_arrequest_full) begin
	if(fifo_arrequest_empty) begin
		if(!(m_axi_arvalid && m_axi_arready)) fifo_write_arrequest_enable=1'b1;
	end
	else begin
		fifo_write_arrequest_enable=1'b1;
	end
end
end
always_comb begin
fifo_read_arrequest_enable=1'b0;
if(m_axi_arvalid && m_axi_arready && !fifo_arrequest_empty) fifo_read_arrequest_enable=1'b1;
end

always_comb begin
fifo_arrequest_in = '{ 
	addr:'0,
	len: '0,
	size:'0 , burst:'0 , id:'0 , prot:'0
};
if(FIFO_REQUEST_EXIST) begin
	if(ar_burst_counter == 0) begin
		if(ar_bursts_per_cmd == 1) 	fifo_arrequest_in = '{ 
		addr:cpu_cmd_src_addr_temp,
		len: (cpu_cmd_byte_count/WSTRB_WIDTH)-1'b1,
		size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
		}; 
		else if(ar_bursts_per_cmd > 1)	fifo_arrequest_in = '{ 
		addr:cpu_cmd_src_addr_temp,
		len: ((((cpu_cmd_src_addr/4096)+1)*4096 - cpu_cmd_src_addr) /WSTRB_WIDTH) -1'b1,
		size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
		};
	end
	else if(ar_burst_counter < ar_bursts_per_cmd - 1'b1) 
		fifo_arrequest_in = '{ 
		addr:4096 * (src_addr_block_position_temp + ar_burst_counter),
		len: 4096/WSTRB_WIDTH -1'd1,
		size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
		};
	end
	else if(ar_burst_counter == ar_bursts_per_cmd - 1'b1)
		fifo_arrequest_in = '{ 
		addr:4096 * (src_addr_block_position_temp + ar_burst_counter),
		len: (end_araddr_temp-(4096 * (src_addr_block_position_temp+ar_burst_counter))+WSTRB_WIDTH-1 )/WSTRB_WIDTH -1'd1,
		size:MAX_SIZE , burst:BURST_INCR , id:'0 , prot:3'b010 
		};
end

//arrequest_reserved FIFO:------------------------------------------------------------
logic fifo_write_arrequest_reserved_enable, fifo_read_arrequest_reserved_enable;
logic fifo_arrequest_reserved_full, fifo_arrequest_reserved_empty;
request_t fifo_arrequest_reserved_in= '{ 
	addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
	burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
}; 
request_t fifo_arrequest_reserved_out;

always_comb begin
fifo_write_arrequest_reserved_enable=1'b0;
if(m_axi_arvalid && m_axi_arready && !fifo_arrequest_reserved_full && (num_ar_accepted>0)) 
	if( !((num_ar_accepted==1) && m_axi_rvalid && m_axi_rready && m_axi_rlast))fifo_write_arrequest_reserved_enable=1'b1;
end

always_comb begin
fifo_read_arrequest_reserved_enable=1'b0;
if(m_axi_rvalid && m_axi_rready && m_axi_rlast && !fifo_arrequest_reserved_empty) fifo_read_arrequest_reserved_enable=1'b1;
end

//awrequest FIFO:------------------------------------------------------------
logic [(MAX_BURST_WIDTH-1):0] num_aw_accepted;
logic fifo_write_awrequest_enable,fifo_read_awrequest_enable;
logic fifo_awrequest_full, fifo_awrequest_empty;	
request_t fifo_awrequest_in= '{ 
	addr:'0 , len:'0  , size:'0  , burst:'0  , id:'0  , prot:'0  }; 
request_t fifo_awrequest_out;


//wrequest FIFO:------------------------------------------------------------
logic [(MAX_BURST_WIDTH-1):0] num_w_accepted;
logic [7:0] wdata_beat_counter;
request_t wrequest_current;
logic fifo_read_wrequest_enable, fifo_write_wrequest_enable;
logic fifo_wrequest_full, fifo_wrequest_empty;
request_t fifo_wrequest_in, fifo_wrequest_out;

//awrequest_reserved FIFO:------------------------------------------------------------
//request_t awrequest_current;
logic fifo_read_awrequest_reserved_enable, fifo_write_awrequest_reserved_enable;
logic fifo_awrequest_reserved_full, fifo_awrequest_reserved_empty;
request_t fifo_awrequest_reserved_in, fifo_awrequest_reserved_out;

//rrdata FIFO:-------------------------------------------------
logic [7:0] rdata_beat_counter;
logic fifo_write_rrdata_enable, fifo_read_rrdata_enable;
wire [DATA_WIDTH-1:0] fifo_rrdata_in = m_axi_rdata; 
logic [DATA_WIDTH-1:0] fifo_rrdata_out;
logic fifo_rrdata_full,fifo_rrdata_empty;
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


always_comb begin
fifo_read_rrdata_enable = 1'b0;
if(num_aw_accepted>0) begin
	if(!fifo_rrdata_empty) begin
		if(w_state == W_IDLE && !m_axi_wvalid) fifo_read_rrdata_enable = 1'b1;
		else if(w_state == W_HOLD_W_DATA && m_axi_wvalid && m_axi_wready) fifo_read_rrdata_enable = 1'b1;  
	end 
end
end

always_comb begin
fifo_write_rrdata_enable = 1'b0;
if(m_axi_rvalid && m_axi_rready) begin
	if(num_aw_accepted>0) begin
		if(!fifo_rrdata_empty && !fifo_rrdata_full)fifo_write_rrdata_enable = 1'b1;
		else if(fifo_rrdata_empty) begin
			if(m_axi_wvalid && !m_axi_wready) fifo_write_rrdata_enable = 1'b1;
			else if(!m_axi_wvalid) begin
				if(w_state == W_WAIT_FIFO_POP_DATA) fifo_write_rrdata_enable = 1'b1;
			end
		end
	end
	else begin
		fifo_write_rrdata_enable = 1'b1;
	end
end 
end

//generate FIFO:------------------------------------------------------------
generate
if(FIFO_REQUEST_EXIST)begin: gen_request_fifo
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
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
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
	)fifo_arrequest_reserved_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_arrequest_reserved_enable),
					.read_enable(fifo_read_arrequest_reserved_enable),
					.write_data(fifo_arrequest_reserved_in),
					.read_data(fifo_arrequest_reserved_out),
					.fifo_full(fifo_arrequest_reserved_full),
					.fifo_empty(fifo_arrequest_reserved_empty)
	);
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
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
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
	)fifo_wrequest_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_wrequest_enable),
					.read_enable(fifo_read_wrequest_enable),
					.write_data(fifo_wrequest_in),
					.read_data(fifo_wrequest_out),
					.fifo_full(fifo_wrequest_full),
					.fifo_empty(fifo_wrequest_empty)
	);
	fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(REQUEST_FIFO_WIDTH)
	)fifo_awrequest_reserved_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_awrequest_reserved_enable),
					.read_enable(fifo_read_awrequest_reserved_enable),
					.write_data(fifo_awrequest_reserved_in),
					.read_data(fifo_awrequest_reserved_out),
					.fifo_full(fifo_awrequest_reserved_full),
					.fifo_empty(fifo_awrequest_reserved_empty)
	);
	/*fifo #(
		.FIFO_DEPTH(MAX_OUTSTANDING_PER_LANE-1),
		.FIFO_DATA_SIZE(2)
	)fifo_error_unit(
					.clock(clock),
					.reset_n(reset_n),
					.write_enable(fifo_write_error_enable),
					.read_enable(fifo_read_error_enable),
					.write_data(fifo_error_in),
					.read_data(fifo_error_out),
					.fifo_full(fifo_error_full),
					.fifo_empty(fifo_error_empty)
	);	*/

end
else begin: gen_no_request_fifo
//arrequest:
assign fifo_arrequest_out = '0;
assign fifo_arrequest_full = 1'b1;
assign fifo_arrequest_empty = 1'b1;

//arrequest_reserved:
assign fifo_arrequest_reserved_out = '0;
assign fifo_arrequest_reserved_full = 1'b1;
assign fifo_arrequest_reserved_empty = 1'b1;

//awrequest:
assign fifo_awrequest_out = '0;
assign fifo_awrequest_full = 1'b1;
assign fifo_awrequest_empty = 1'b1;

//wrequest:
assign fifo_wrequest_out = '0;
assign fifo_wrequest_full = 1'b1;
assign fifo_wrequest_empty = 1'b1;

//arrequest_reserved:
assign fifo_awrequest_reserved_out = '0;
assign fifo_awrequest_reserved_full = 1'b1;
assign fifo_awrequest_reserved_empty = 1'b1;

end
endgenerate
 

/*
typedef enum logic [1:0]{
	OK,
   ERROR,
} fifo_error_t
fifo_error_t fifo_error_in;
always_comb begin
	fifo_write_error_enable = 1'b0;
	fifo_error_in = OK;
	if(cpu_cmd_valid && cpu_cmd_ready) begin
		if(request_out_of_range) begin
			if(FIFO_REQUEST_EXIST && !fifo_error_empty) begin
				fifo_write_error_enable = 1'b1;
				fifo_error_in = ERROR;
			end
		end
	
	end
end

always_comb begin
	fifo_read_error_enable = 1'b0;

end
*/


assign m_axi_rready  = reset_n && (r_state==R_IDLE) && !fifo_rrdata_full;


always_ff @(posedge clock or negedge reset_n) begin
    if (!reset_n) begin

		// CPU command
		cpu_cmd_result_valid<=1'b0;
		cpu_cmd_result<=1'b0;

		// AXI write address (AW)
		m_axi_awvalid <= '0;
		m_axi_awaddr  <= '0;
		m_axi_awlen   <= '0;
		m_axi_awsize  <= '0;
		m_axi_awburst <= '0;
		m_axi_awid    <= '0;
		m_axi_awprot  <= 3'b010;
		num_aw_accepted <= '0;

		// AXI read address (AR)
		m_axi_arvalid <= '0;
		m_axi_araddr  <= '0;
		m_axi_arlen   <= '0;
		m_axi_arsize  <= '0;
		m_axi_arburst <= '0;
		m_axi_arid    <= '0;
		m_axi_arprot  <= 3'b010;
		arrequest_current<='0;

		// AXI write data (W)
		m_axi_wvalid  <= '0;
		m_axi_wdata   <= '0;
		m_axi_wstrb   <= '1;
		m_axi_wlast   <= '0;
		wdata_beat_counter<='0;
		num_w_accepted<='0;

		// AXI write response (B) and read data (R)
		//m_axi_bready  <= 1'b1;
		rdata_beat_counter<='0;
		read_len_not_match<='0;		
		
		//state
		ar_state<=AR_IDLE;
		aw_state<=AW_IDLE;
		r_state<=R_IDLE;
		w_state<=W_IDLE;

		//Read and write lane management
		write_outs_counter<='0;
		read_outs_counter<='0;
		

		//temp variables when reserving ar request
		cpu_cmd_src_addr_temp <= '0;
		src_addr_block_position_temp <= '0;
		end_araddr_block_position_temp <='0;
		end_araddr_temp <= '0;
		ar_bursts_per_cmd<='0;	
		ar_burst_counter <='0;
		num_ar_accepted<='0;	
		num_ar_burst_first_block_temp<='0;
		num_ar_burst_last_block_temp<='0;
		num_ar_span_over_temp<='0;


    end
	 else begin
		
		if(m_axi_rlast && m_axi_rvalid && m_axi_rready) begin //if dma accepts final memory response
			if(cpu_cmd_valid && cpu_cmd_ready) begin
				read_outs_counter <= read_outs_counter + num_ar_burst - 1;
			end
			else begin
				read_outs_counter <= read_outs_counter - 1;
			end
		
			if(m_axi_arvalid && m_axi_arready) begin
			
			end
			else begin
				num_ar_accepted<=num_ar_accepted-1;
			end
		end
		else begin
			if(cpu_cmd_valid && cpu_cmd_ready) begin
				read_outs_counter <= read_outs_counter + num_ar_burst;
			end
			else begin
				
			end
		
			if(m_axi_arvalid && m_axi_arready) begin
				num_ar_accepted<=num_ar_accepted+1;
			end
			else begin
			
			end		
		end
		
		if(r_state == R_WAIT_FIFO_POP_REQUEST) arrequest_current<= fifo_arrequest_reserved_out;
		else begin
			if(m_axi_arvalid && m_axi_arready) begin
				if(m_axi_rvalid && m_axi_rready && m_axi_rlast) begin //if in this if, num_ar_accepted>0
					if(num_ar_accepted==1) arrequest_current<= '{ 
							addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
							burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
					};			
					//else if(num_ar_accepted>1) //this cycle, fifo read enable = 1. 
				end
				else begin
					if(num_ar_accepted==0) arrequest_current<= '{ 
						addr:m_axi_araddr , len:m_axi_arlen , size:m_axi_arsize ,
						burst:m_axi_arburst , id:m_axi_arid , prot:m_axi_arprot 
					};	
					//else if(num_ar_accepted>1) //this cycle, fifo write enable = 1.
				end
			end
			else begin
				if(m_axi_rvalid && m_axi_rready && m_axi_rlast) begin //if in this if, num_ar_accepted>0
					//this cycle, fifo read enable = 1 if num_ar_accepted>=2, else fifo read enable = 0.
				end
				else begin
				
				end			
			
			end
		end
//------------------------------------------------------------			
		case(ar_state)

		AR_IDLE: begin
			if(!FIFO_REQUEST_EXIST) begin
				if(cpu_cmd_valid && cpu_cmd_ready) begin
					m_axi_arvalid<=1'b1;
					m_axi_araddr <= cpu_cmd_src_addr;
					m_axi_arsize<=MAX_SIZE;
					m_axi_arlen<= (cpu_cmd_byte_count+WSTRB_WIDTH-1)/WSTRB_WIDTH - 1;	

				end
				
				else if(m_axi_arvalid && m_axi_arready) begin
					m_axi_arvalid<=1'b0;
				
				end
				
			end

			else if(fifo_arrequest_empty) begin //if no more request in fifo
				if(cpu_cmd_valid && cpu_cmd_ready) begin //if cpu request comes this cycle
					cpu_cmd_src_addr_temp <= cpu_cmd_src_addr;
					src_addr_block_position_temp <= src_addr_block_position;
					end_araddr_block_position_temp<=end_araddr_block_position;
					end_araddr_temp <= end_araddr;
					ar_bursts_per_cmd<=num_ar_burst;	
					num_ar_burst_first_block_temp<=num_ar_burst_first_block;
					num_ar_burst_last_block_temp<=num_ar_burst_last_block;
					num_ar_span_over_temp<=num_ar_span_over;
					if(m_axi_arvalid && !m_axi_arready) begin
							
							//keep the arvalid = 1, the old request data
							//push from the first request into fifo in state reserve request
							ar_state<= AR_RESERVE_REQUEST;
							ar_burst_counter <=0;

					end
					else begin
						//ar_valid = 1 next cycle first request,
						//if num_ar_burst >1, push from the second request into fifo in state reserve request
						ar_state<=AR_IDLE;
						m_axi_arvalid <= 1'b1;
						m_axi_araddr <= cpu_cmd_src_addr;
						m_axi_arsize<=MAX_SIZE;
						m_axi_arlen<= (cpu_cmd_byte_count+WSTRB_WIDTH-1)/WSTRB_WIDTH - 1; 

						if(num_ar_burst_first_block>1) begin
							m_axi_arlen<= MAX_BEATS_PER_BURST - 1; 
							ar_burst_counter <= 1;
							ar_state <= AR_RESERVE_REQUEST;
						end
						else begin //if(num_ar_burst_first_block==1)
							if(num_ar_span_over > 0) begin
								m_axi_arlen<= ((4096*(src_addr_block_position+1) - cpu_cmd_src_addr + WSTRB_WIDTH - 1) /WSTRB_WIDTH) -1;
								ar_burst_counter <= 1;
								num_ar_span_over_counter<= num_ar_span_over_counter + 1;
								ar_state <= AR_RESERVE_REQUEST;							
							end
						end
					end

				end
				else begin //if no cpu request comes this cycle
					if(m_axi_arvalid && m_axi_arready) begin //if there is still 1 pending request
							m_axi_arvalid<=1'b0;
							//ar_valid = 0 next cycle
							//stay in IDLE	
					end
					//else begin
							//do nothing, wait for next cpu request
							////stay in IDLE
					//end
				end
				
			end


			else if(!fifo_arrequest_empty) begin

				if(cpu_cmd_valid && cpu_cmd_ready) begin //if cpu request comes this cycle
					cpu_cmd_src_addr_temp <= cpu_cmd_src_addr;
					src_addr_block_position_temp <= src_addr_block_position;
					end_araddr_block_position_temp<=end_araddr_block_position;
					end_araddr_temp <= end_araddr;
					ar_bursts_per_cmd<=num_ar_burst;	
					num_ar_burst_first_block_temp<=num_ar_burst_first_block;
					num_ar_burst_last_block_temp<=num_ar_burst_last_block;
					num_ar_span_over_temp<=num_ar_span_over;
					ar_burst_counter <='0;					
					ar_state<= AR_RESERVE_REQUEST;
					//push from the first request into fifo
					if(m_axi_arvalid && !m_axi_arready) begin //if there is a pending request
							//keep the arvalid = 1, the old request data
							
					end
					else begin
						//go to pop_data_state to get the pop data
						m_axi_arvalid<=1'b0;
						ar_state<= AR_WAIT_FIFO_POP;
						ar_next_state<=AR_RESERVE_REQUEST;		
					end
				end
				else begin //if no cpu request comes this cycle
					if(m_axi_arvalid && !m_axi_arready) begin //if there is still 1 pending request
							//DO NOTHING
							//keep the arvalid = 1, the old request data 
							//stay in IDLE
					end
					else begin 
						//go to pop_data_state to get the pop data
						m_axi_arvalid<=1'b0;
						ar_state<=AR_WAIT_FIFO_POP;
						ar_next_state<=AR_IDLE;
					end

				end
				
			end
		end
			
		AR_RESERVE_REQUEST: begin

			ar_burst_counter<=ar_burst_counter+1;
			if(fifo_arrequest_empty) begin
				if(m_axi_arvalid&&!m_axi_arready) begin
						//hold arvalid, do nothing
				end
				else begin
					m_axi_arvalid<=1'b1;
					m_axi_arsize<=MAX_SIZE;
					
					if(num_ar_span_over_temp > 0) begin //if it spans across at least 1 4kb block
						if(num_ar_span_over_counter == 0) begin //if it is the first block
							m_axi_araddr <= cpu_cmd_src_addr_temp + MAX_BYTES_PER_BURST*ar_burst_counter;
							if(ar_burst_counter < num_ar_burst_first_block_temp - 1)
								m_axi_arlen<= MAX_BEATS_PER_BURST - 1;
							else if(ar_burst_counter == num_ar_burst_first_block_temp - 1) begin
								m_axi_arlen<= ((4096*(src_addr_block_position_temp+1) - cpu_cmd_src_addr + WSTRB_WIDTH - 1) /WSTRB_WIDTH) -1;
								num_ar_span_over_counter<=num_ar_span_over_counter+1;
							end
						end
						else if(num_ar_span_over_counter == num_ar_span_over_temp) begin //if it is the last block
							m_axi_araddr <= 4096*(end_araddr_block_position_temp) + MAX_BYTES_PER_BURST*ar_burst_small_block_counter;
							ar_burst_small_block_counter<=ar_burst_small_block_counter+1;
							if(ar_burst_counter < num_ar_burst_last_block_temp - 1)
								m_axi_arlen<= MAX_BEATS_PER_BURST - 1;
							else if(ar_burst_counter == num_ar_burst_last_block_temp - 1) begin
								//m_axi_arlen<= ((4096*(src_addr_block_position_temp+1) - cpu_cmd_src_addr + WSTRB_WIDTH - 1) /WSTRB_WIDTH) -1;
								num_ar_span_over_counter<='0;
								ar_burst_small_block_counter<='0;
							end
						end
						else begin //if it is the in between block
							m_axi_araddr <= 4096*(src_addr_block_position_temp+num_ar_span_over_counter) + MAX_BYTES_PER_BURST*ar_burst_small_block_counter;
							m_axi_arlen<= MAX_BEATS_PER_BURST - 1;
							ar_burst_small_block_counter<=ar_burst_small_block_counter+1;
							if(ar_burst_small_block_counter == MAX_BURST_PER_4KB - 1) begin
								num_ar_span_over_counter<=num_ar_span_over_counter+1;
								ar_burst_small_block_counter<='0;
							end
						end
					end
					else begin
					
					end

					
					if(ar_burst_counter==0)begin
						if(ar_bursts_per_cmd==1)  m_axi_arlen<=(cpu_cmd_byte_count+WSTRB_WIDTH-1)/WSTRB_WIDTH-1;
						else if(ar_bursts_per_cmd>1) m_axi_arlen<= ((((cpu_cmd_src_addr/4096)+1)*4096 - cpu_cmd_src_addr + WSTRB_WIDTH - 1) /WSTRB_WIDTH) -1; 
						m_axi_araddr <=cpu_cmd_src_addr_temp;
					end
					else begin
						m_axi_arlen<= 4096/WSTRB_WIDTH -1'd1;//send whole block
						m_axi_araddr <= 4096 * (src_addr_block_position_temp+ar_burst_counter);
						if(ar_burst_counter==ar_bursts_per_cmd-1) m_axi_arlen<= (end_araddr_temp-(4096 * (src_addr_block_position_temp+ar_burst_counter))+WSTRB_WIDTH-1 )/WSTRB_WIDTH -1;//send last address - closest lower multiple of 4096
					end
					
				end
			end
			else if(!fifo_arrequest_empty) begin
				if(m_axi_arvalid && !m_axi_arready) begin
						//hold arvalid, do nothing
				end	
				else begin
					m_axi_arvalid <= 1'b0;
					ar_state <= AR_WAIT_FIFO_POP;
					ar_next_state<=AR_RESERVE_REQUEST;
				end							
			end
			
			if(ar_burst_counter==ar_bursts_per_cmd-1) begin
					ar_state<=AR_IDLE;
			end
		end
		
		AR_WAIT_FIFO_POP: begin //in this state m_axi_arvalid=1'b0;
			ar_state<=ar_next_state;			
			m_axi_arvalid<=1'b1;
			m_axi_araddr<=fifo_arrequest_out.addr;
			m_axi_arlen<=fifo_arrequest_out.len;
			m_axi_arsize<=fifo_arrequest_out.size;
			m_axi_arburst<=fifo_arrequest_out.burst;
			m_axi_arid<=fifo_arrequest_out.id;
			m_axi_arprot<=fifo_arrequest_out.prot;		
		end

		
		endcase

//------------------------------------------------------------			
		
		case(r_state)
		R_IDLE: begin
			if(num_ar_accepted>0) begin
				if(m_axi_rvalid && m_axi_rready) begin
					rdata_beat_counter<=rdata_beat_counter+1;
					if(m_axi_rlast) begin
						if(rdata_beat_counter != arrequest_current.len) begin 
							read_len_not_match<=1;
						end//error checking
						else begin 
							rdata_beat_counter<='0;
							if(!fifo_arrequest_reserved_empty)r_state<= R_WAIT_FIFO_POP_REQUEST;
						end
					end
					if(m_axi_wvalid && m_axi_wready) begin
					
					end
				end
			end
		
		
		end
		
		
	
		R_WAIT_FIFO_POP_REQUEST: begin
			r_state<= R_IDLE;		
		end
		
		endcase
		
		//case(aw_state): 

		
		
				
		//endcase

		
		case(w_state) 

		W_IDLE: begin
			if(num_w_accepted>0) begin
				if(!fifo_rrdata_empty) begin
					w_state<=W_WAIT_FIFO_POP_DATA;
				end
				else if(m_axi_rvalid && m_axi_rready) begin
					m_axi_wvalid <=1'b1;
					m_axi_wdata<= m_axi_rdata;
					w_state<=W_HOLD_W_DATA;
					if(wdata_beat_counter == wrequest_current.len) m_axi_wlast <=1'b1;
				end
			end
		end

		W_HOLD_W_DATA: begin
			if(m_axi_wvalid && m_axi_wready) begin
				m_axi_wvalid <=1'b0;
				m_axi_wlast <=1'b0;
				w_state<=W_IDLE;
				wdata_beat_counter<=wdata_beat_counter+1;
				if(m_axi_wlast) begin 
					wdata_beat_counter<='0;
					if(!fifo_wrequest_empty) w_state<=W_WAIT_FIFO_POP_WREQUEST;
				end
				//dont go into the below code when w last , must get wrequest_current first before sending new data. 
				//also when wrequest_empty, just go back to w_idle, aw path will take care of wrequest_current. then change
				//num aw_accepted in w idle to specify the count of w data requests (like the requests of write data),
				//not the ones that will pop when response to branch B.
				else begin
					if(!fifo_rrdata_empty) begin
						w_state<=W_WAIT_FIFO_POP_DATA;
					end
					else if(fifo_rrdata_empty) begin
						if(m_axi_rvalid && m_axi_rready) begin
							m_axi_wvalid <=1'b1;
							m_axi_wdata<= m_axi_rdata;
							w_state<=W_HOLD_W_DATA;
							if(wdata_beat_counter == wrequest_current.len) m_axi_wlast <=1'b1;
						end
					end
				end
			end
		end
		
		W_WAIT_FIFO_POP_DATA: begin
			w_state<=W_HOLD_W_DATA;
			m_axi_wvalid <=1'b1;
			m_axi_wdata<=fifo_rrdata_out;
			if(wdata_beat_counter == wrequest_current.len) m_axi_wlast <=1'b1;
		end
		
		W_WAIT_FIFO_POP_WREQUEST: begin
			w_state<=W_IDLE;
			wrequest_current<=fifo_wrequest_out;
		end
		
		
		endcase
		


	end




end	 


	 
	 
endmodule